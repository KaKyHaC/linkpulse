import Foundation

final class Diagnostics {
    static let shared = Diagnostics()
    static let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
        .first?.appendingPathComponent("LinkPulse") ?? FileManager.default.temporaryDirectory.appendingPathComponent("LinkPulse")
    private let queue = DispatchQueue(label: "LinkPulse.diagnostics", qos: .utility)
    private let folder: URL
    private var enabled = false
    private var incident = ""
    private var previousEvent = ""
    private var previousTime = Date.distantPast
    private let limit = 1_000_000

    init(directory: URL = Diagnostics.directory) { folder = directory }
    private var marker: URL { folder.appendingPathComponent("session") }
    private func file(_ index: Int) -> URL { folder.appendingPathComponent("events-\(index).log") }

    func start(_ notify: @escaping (Bool) -> Void) {
        queue.async {
            let fm = FileManager.default
            try? fm.createDirectory(at: self.folder, withIntermediateDirectories: true)
            let previous = try? String(contentsOf: self.marker, encoding: .utf8)
            let pid = ProcessInfo.processInfo.processIdentifier
            try? String(pid).write(to: self.marker, atomically: true, encoding: .utf8)
            self.enabled = true
            self.write("start")
            guard let old = previous.flatMap({ Int32($0) }), old > 0 else { return }
            let reports = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DiagnosticReports")
            let names = (try? fm.contentsOfDirectory(atPath: reports.path)) ?? []
            for name in names.filter({ $0.hasPrefix("LinkPulse-") && $0.hasSuffix(".ips") }).sorted().suffix(10).reversed() {
                guard let data = try? Data(contentsOf: reports.appendingPathComponent(name), options: .mappedIfSafe),
                      let summary = Self.summary(data, pid: old) else { continue }
                self.incident = summary
                break
            }
            let confirmed = !self.incident.isEmpty
            if !confirmed { self.incident = "Unexpected exit (unconfirmed)" }
            DispatchQueue.main.async { notify(confirmed) }
        }
    }

    static func summary(_ data: Data, pid: Int32) -> String? {
        guard data.count <= 8_000_000, let line = data.firstIndex(of: 10),
              let report = try? JSONSerialization.jsonObject(with: Data(data.dropFirst(line + 1))) as? [String: Any],
              report["pid"] as? Int == Int(pid), report["procName"] as? String == "LinkPulse",
              let exception = report["exception"] as? [String: Any],
              let kind = exception["type"] as? String, kind.range(of: "^EXC_[A-Z_0-9]{1,40}$", options: .regularExpression) != nil else { return nil }
        var result = kind
        if let index = report["faultingThread"] as? Int, let threads = report["threads"] as? [[String: Any]],
           threads.indices.contains(index), let frames = threads[index]["frames"] as? [[String: Any]] {
            for frame in frames.prefix(10) where frame["imageIndex"] as? Int == 0 {
                guard let offset = frame["imageOffset"] as? Int else { continue }
                let symbol = (frame["symbol"] as? String ?? "").prefix(120)
                let safe = symbol.allSatisfy { $0.isLetter || $0.isNumber || " ._():#<>".contains($0) }
                result += "\nLinkPulse + \(offset) \(safe ? String(symbol) : "")"
            }
        }
        return result
    }

    // Callers pass fixed event names and numeric status codes only.
    func log(_ event: String) { queue.async { if self.enabled { self.write(event) } } }

    private func write(_ event: String) {
        let now = Date()
        if previousEvent == event && now.timeIntervalSince(previousTime) < 60 { return }
        previousEvent = event
        previousTime = now
        let data = Data("\(ISO8601DateFormatter().string(from: now)) \(event.prefix(200))\n".utf8)
        let fm = FileManager.default
        do {
            if let size = try? file(0).resourceValues(forKeys: [.fileSizeKey]).fileSize, size + data.count > limit {
                try? fm.removeItem(at: file(2))
                if fm.fileExists(atPath: file(1).path) { try fm.moveItem(at: file(1), to: file(2)) }
                try fm.moveItem(at: file(0), to: file(1))
            }
            if !fm.fileExists(atPath: file(0).path) { try data.write(to: file(0)); return }
            let handle = try FileHandle(forWritingTo: file(0))
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: data)
        } catch { return }
    }

    func stop() {
        queue.sync {
            guard enabled else { return }
            write("stop")
            enabled = false
            try? FileManager.default.removeItem(at: marker)
        }
    }

    func clear() {
        queue.async {
            for i in 0...2 { try? FileManager.default.removeItem(at: self.file(i)) }
            self.incident = ""
        }
    }

    func report(full: Bool = false) async -> String {
        await withCheckedContinuation { continuation in
            queue.async {
                let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
                #if arch(arm64)
                let arch = "arm64"
                #else
                let arch = "x86_64"
                #endif
                let logs = (0...2).reversed().compactMap { try? String(contentsOf: self.file($0), encoding: .utf8) }.joined()
                let header = "LinkPulse \(version) · \(arch) · \(ProcessInfo.processInfo.operatingSystemVersionString)\n\(self.incident)\n"
                continuation.resume(returning: header + (full ? logs : logs.split(separator: "\n").suffix(60).joined(separator: "\n")))
            }
        }
    }
}
