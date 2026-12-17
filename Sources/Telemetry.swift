import Foundation
import SQLite3
import CryptoKit

struct PlotHistory {
    var probes: [ProbeSample] = []
    var speeds: [ChartPoint] = []
    var leadingProbe: ProbeSample? = nil
    var leadingSpeed: ChartPoint? = nil
}

extension NetworkChannel {
    var isAnonymousWiFi: Bool {
        kind == .wifi && (ssid?.isEmpty != false || ssid == "<redacted>")
    }

    var historyID: String {
        // Private IP and gateway addresses are routinely reused across unrelated Wi-Fi networks.
        let source = isAnonymousWiFi ? "wifi-session:" + connectionID.uuidString : policyKey
        return SHA256.hash(data: Data(source.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

final class TelemetryStore {
    private let queue = DispatchQueue(label: "LinkPulse.history", qos: .utility)
    private let url: URL
    private var db: OpaquePointer?
    private var failed = false
    private var lastCleanup = Date.distantPast

    init(directory: URL) {
        url = directory.appendingPathComponent("history.sqlite")
    }

    deinit { sqlite3_close(db) }

    private func open() -> Bool {
        guard !failed else { return false }
        if db != nil { return true }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        } catch { return disable() }
        guard sqlite3_open(url.path, &db) == SQLITE_OK,
              execute("""
              PRAGMA journal_mode=WAL;
              PRAGMA synchronous=NORMAL;
              CREATE TABLE IF NOT EXISTS samples(link TEXT, stamp REAL, payload BLOB, speed REAL);
              CREATE INDEX IF NOT EXISTS series ON samples(link,stamp);
              """) else { return disable() }
        return true
    }

    @discardableResult private func disable() -> Bool {
        failed = true
        sqlite3_close(db)
        db = nil
        Diagnostics.shared.log("history unavailable")
        return false
    }

    private func execute(_ sql: String) -> Bool {
        sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK
    }

    func append(_ rows: [(String, Date, ProbeSample?, Double?)]) {
        queue.async {
            guard self.open(), self.execute("BEGIN IMMEDIATE") else { return }
            var statement: OpaquePointer?
            var ok = false
            defer {
                sqlite3_finalize(statement)
                if !ok || !self.execute("COMMIT") {
                    _ = self.execute("ROLLBACK")
                    self.disable()
                }
            }
            guard sqlite3_prepare_v2(self.db, "INSERT INTO samples VALUES(?,?,?,?)", -1, &statement, nil) == SQLITE_OK else { return }
            let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            for (key, date, probe, speed) in rows {
                sqlite3_reset(statement)
                sqlite3_clear_bindings(statement)
                sqlite3_bind_text(statement, 1, key, -1, copy)
                sqlite3_bind_double(statement, 2, date.timeIntervalSince1970)
                if let probe = probe {
                    guard let data = try? JSONEncoder().encode(probe) else { continue }
                    _ = data.withUnsafeBytes { sqlite3_bind_blob(statement, 3, $0.baseAddress, Int32(data.count), copy) }
                } else if let speed = Metric.valid(speed) {
                    sqlite3_bind_double(statement, 4, speed)
                } else { continue }
                guard sqlite3_step(statement) == SQLITE_DONE else { return }
            }
            if Date().timeIntervalSince(self.lastCleanup) > 300 {
                guard self.execute("DELETE FROM samples WHERE stamp < strftime('%s','now') - 86400") else { return }
                self.lastCleanup = Date()
            }
            ok = true
        }
    }

    func read(_ key: String, since: Date) async -> PlotHistory {
        await withCheckedContinuation { continuation in
            queue.async {
                var history = PlotHistory()
                var statement: OpaquePointer?
                defer {
                    sqlite3_finalize(statement)
                    continuation.resume(returning: history)
                }
                guard self.open(), sqlite3_prepare_v2(self.db,
                    "SELECT stamp,payload,speed FROM samples WHERE link=? AND stamp BETWEEN ? AND ? ORDER BY stamp",
                    -1, &statement, nil) == SQLITE_OK else { return }
                let nowEpoch = Date().timeIntervalSince1970
                let floor24h = nowEpoch - 86400
                let queryStart = max(since.timeIntervalSince1970, floor24h)
                let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
                sqlite3_bind_text(statement, 1, key, -1, copy)
                sqlite3_bind_double(statement, 2, queryStart)
                sqlite3_bind_double(statement, 3, nowEpoch)
                let decoder = JSONDecoder()
                while sqlite3_step(statement) == SQLITE_ROW {
                    let date = Date(timeIntervalSince1970: sqlite3_column_double(statement, 0))
                    if let bytes = sqlite3_column_blob(statement, 1) {
                        let size = Int(sqlite3_column_bytes(statement, 1))
                        guard size <= 4096, let sample = try? decoder.decode(ProbeSample.self, from: Data(bytes: bytes, count: size)),
                              sample.timestamp == date || abs(sample.timestamp.timeIntervalSince(date)) < 0.001 else { continue }
                        history.probes.append(sample)
                    } else if let value = Metric.valid(sqlite3_column_double(statement, 2)), value > 0 {
                        history.speeds.append(ChartPoint(timestamp: date, value: value))
                    }
                }
                if queryStart > floor24h {
                    var leadProbeStmt: OpaquePointer?
                    defer { sqlite3_finalize(leadProbeStmt) }
                    if sqlite3_prepare_v2(self.db,
                        "SELECT stamp,payload FROM samples WHERE link=? AND payload IS NOT NULL AND stamp >= ? AND stamp < ? ORDER BY stamp DESC LIMIT 1",
                        -1, &leadProbeStmt, nil) == SQLITE_OK {
                        sqlite3_bind_text(leadProbeStmt, 1, key, -1, copy)
                        sqlite3_bind_double(leadProbeStmt, 2, floor24h)
                        sqlite3_bind_double(leadProbeStmt, 3, queryStart)
                        if sqlite3_step(leadProbeStmt) == SQLITE_ROW, let bytes = sqlite3_column_blob(leadProbeStmt, 1) {
                            let date = Date(timeIntervalSince1970: sqlite3_column_double(leadProbeStmt, 0))
                            let size = Int(sqlite3_column_bytes(leadProbeStmt, 1))
                            if size <= 4096,
                               let sample = try? decoder.decode(ProbeSample.self, from: Data(bytes: bytes, count: size)),
                               sample.timestamp == date || abs(sample.timestamp.timeIntervalSince(date)) < 0.001 {
                                history.leadingProbe = sample
                            }
                        }
                    }

                    var leadSpeedStmt: OpaquePointer?
                    defer { sqlite3_finalize(leadSpeedStmt) }
                    if sqlite3_prepare_v2(self.db,
                        "SELECT stamp,speed FROM samples WHERE link=? AND speed IS NOT NULL AND stamp >= ? AND stamp < ? ORDER BY stamp DESC LIMIT 1",
                        -1, &leadSpeedStmt, nil) == SQLITE_OK {
                        sqlite3_bind_text(leadSpeedStmt, 1, key, -1, copy)
                        sqlite3_bind_double(leadSpeedStmt, 2, floor24h)
                        sqlite3_bind_double(leadSpeedStmt, 3, queryStart)
                        if sqlite3_step(leadSpeedStmt) == SQLITE_ROW,
                           let value = Metric.valid(sqlite3_column_double(leadSpeedStmt, 1)), value > 0 {
                            let date = Date(timeIntervalSince1970: sqlite3_column_double(leadSpeedStmt, 0))
                            history.leadingSpeed = ChartPoint(timestamp: date, value: value)
                        }
                    }
                }
            }
        }
    }

    func clear() {
        queue.async {
            sqlite3_close(self.db)
            self.db = nil
            self.failed = false
            for suffix in ["", "-wal", "-shm"] {
                let path = self.url.path + suffix
                if FileManager.default.fileExists(atPath: path) {
                    do { try FileManager.default.removeItem(atPath: path) }
                    catch { self.disable() }
                }
            }
        }
    }
}
