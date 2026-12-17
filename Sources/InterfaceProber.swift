import Foundation
import Network

public struct PingStats: Equatable {
    public let transmitted: Int
    public let received: Int
    public let packetLossPct: Double
    public let minMs: Double?
    public let avgMs: Double?
    public let maxMs: Double?
    public let jitterMs: Double?
}

public struct HealthProbeResult: Equatable {
    public let interfaceName: String
    public let ping: PingStats
    public let httpOK: Bool
    public let ttfbMs: Double?
}

public struct SpeedProbeResult: Equatable {
    public let interfaceName: String
    public let speedMbps: Double?
    public let bytesDownloaded: Double
    var failure: SpeedFailure? = nil
}

protocol ChannelProbing: Sendable {
    func probeHealth(interface: String, targetHost: String, packetCount: Int) async -> HealthProbeResult
    func probeSpeed(interface: String, sizeKB: Int) async -> SpeedProbeResult
}

public actor InterfaceProber: ChannelProbing {
    private var cachedCloudflareSpeedIP: [String: (ip: String, expiresAt: Date)] = [:]
    private let fallbackCloudflareIP = "162.159.140.220"

    public init() {}

    public func probeHealth(
        interface: String,
        targetHost: String = "1.1.1.1",
        packetCount: Int = 4
    ) async -> HealthProbeResult {
        let safeHost = Self.sanitizedPingHost(targetHost)
        let safeCount = max(2, min(10, packetCount))
        let pingTimeout = Double(safeCount) * 0.25 + 2.0

        async let pingTask = ShellRunner.run(
            executable: "/sbin/ping",
            arguments: ["-n", "-b", interface, "-c", "\(safeCount)", "-i", "0.25", "-W", "1200", safeHost],
            timeout: pingTimeout
        )
        async let web = checkHTTPS(interface)
        let (pingRes, curlStats) = await (pingTask, web)
        let pingStats = Self.parsePingOutput(pingRes.stdout)
        return HealthProbeResult(
            interfaceName: interface,
            ping: pingStats,
            httpOK: curlStats.httpOK,
            ttfbMs: curlStats.ttfbMs
        )
    }

    private lazy var paths: NWPathMonitor = {
        let monitor = NWPathMonitor()
        monitor.start(queue: DispatchQueue(label: "LinkPulse.paths", qos: .utility))
        return monitor
    }()

    private func checkHTTPS(_ interface: String) async -> (httpOK: Bool, ttfbMs: Double?) {
        if let device = paths.currentPath.availableInterfaces.first(where: { $0.name == interface }) {
            let request = BoundHTTPS(device)
            if let ms = await request.measure() { return (true, ms) }
        } else {
            // Some USB bridges are not advertised by NWPathMonitor.
            let result = await ShellRunner.run(executable: "/usr/bin/curl", arguments: [
                "-q", "--interface", interface, "-4", "-s", "-o", "/dev/null", "--max-time", "2",
                "-w", "%{http_code} %{time_starttransfer}", "https://1.1.1.1/cdn-cgi/trace"
            ], timeout: 3)
            let trace = Self.parseCurlTrace(result.stdout)
            if trace.httpOK { return trace }
        }
        guard !Task.isCancelled else { return (false, nil) }
        let fallback = await ShellRunner.run(executable: "/usr/bin/curl", arguments: [
            "-q", "--interface", interface, "-4", "-s", "-o", "/dev/null",
            "--resolve", "dns.google:443:8.8.8.8", "--max-time", "2",
            "-w", "%{http_code} %{time_starttransfer}", "https://dns.google/resolve?name=example.com&type=A"
        ], timeout: 3)
        return Self.parseCurlTrace(fallback.stdout)
    }

    public func probeSpeed(interface: String, sizeKB: Int = 512) async -> SpeedProbeResult {
        let resolvedIP = await resolveSpeedHostViaDoH(interface: interface)
        let safeKB = max(64, min(4096, sizeKB))
        let bytes = safeKB * 1024
        let curlMaxTime = safeKB >= 1024 ? 12 : 8

        let res = await ShellRunner.run(
            executable: "/usr/bin/curl",
            arguments: [
                "-q", "--interface", interface,
                "-4",
                "-s",
                "-o", "/dev/null",
                "--max-time", "\(curlMaxTime)",
                "--resolve", "speed.cloudflare.com:443:\(resolvedIP)",
                "-w", "%{http_code} %{size_download} %{speed_download} %{time_total}",
                "https://speed.cloudflare.com/__down?bytes=\(bytes)"
            ],
            timeout: Double(curlMaxTime) + 1.5
        )

        // Count partial downloads against the budget even if the measurement failed.
        let parsed = Self.parseCurlSpeed(res.stdout)
        let code = res.stdout.split(whereSeparator: { $0.isWhitespace }).first.flatMap { Int($0) } ?? 0
        let failure: SpeedFailure?
        if res.timedOut || res.exitCode == 28 { failure = .timeout }
        else if res.exitCode != 0 { failure = .transport(res.exitCode) }
        else if (300...599).contains(code) { failure = .http(code) }
        else { failure = parsed.speedMbps == nil ? .invalid : nil }
        return SpeedProbeResult(interfaceName: interface, speedMbps: failure == nil ? parsed.speedMbps : nil,
                                bytesDownloaded: parsed.bytes, failure: failure)
    }

    nonisolated private static func sanitizedPingHost(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 64 else { return "1.1.1.1" }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-")
        guard trimmed.rangeOfCharacter(from: allowed.inverted) == nil else { return "1.1.1.1" }
        return trimmed
    }

    private func resolveSpeedHostViaDoH(interface: String) async -> String {
        if let cached = cachedCloudflareSpeedIP[interface], cached.expiresAt > Date() {
            return cached.ip
        }

        let res = await ShellRunner.run(
            executable: "/usr/bin/curl",
            arguments: [
                "-q", "--interface", interface,
                "-4",
                "-s",
                "--max-time", "3",
                "-H", "Accept: application/dns-json",
                "https://1.1.1.1/dns-query?name=speed.cloudflare.com&type=A"
            ],
            timeout: 4.0
        )

        if res.exitCode == 0, let data = res.stdout.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let answers = json["Answer"] as? [[String: Any]] {
            for ans in answers {
                if let type = ans["type"] as? Int, type == 1,
                   let ip = ans["data"] as? String, !ip.isEmpty {
                    cachedCloudflareSpeedIP[interface] = (ip, Date().addingTimeInterval(600))
                    return ip
                }
            }
        }

        return fallbackCloudflareIP
    }

    // MARK: - Pure Parsers & Scoring (Unit-Testable)

    nonisolated public static func parsePingOutput(_ output: String) -> PingStats {
        var transmitted = 0
        var received = 0
        var lossPct = 100.0
        var minMs: Double?
        var avgMs: Double?
        var maxMs: Double?
        var jitterMs: Double?

        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.contains("packets transmitted") {
                // Example: "4 packets transmitted, 4 packets received, 0.0% packet loss"
                let parts = line.components(separatedBy: ",")
                if parts.count >= 3 {
                    if let tx = Int(parts[0].components(separatedBy: CharacterSet.decimalDigits.inverted).joined()) {
                        transmitted = tx
                    }
                    if let rx = Int(parts[1].components(separatedBy: CharacterSet.decimalDigits.inverted).joined()) {
                        received = rx
                    }
                    let lossStr = parts[2]
                        .replacingOccurrences(of: "packet loss", with: "")
                        .replacingOccurrences(of: "%", with: "")
                        .trimmingCharacters(in: .whitespaces)
                    if let loss = Metric.valid(Double(lossStr), max: 100) {
                        lossPct = loss
                    }
                }
            } else if line.hasPrefix("round-trip min/avg/max/stddev =") {
                // Example: "round-trip min/avg/max/stddev = 28.551/57.895/241.717/61.756 ms"
                let rhs = line.replacingOccurrences(of: "round-trip min/avg/max/stddev =", with: "")
                    .replacingOccurrences(of: "ms", with: "")
                    .trimmingCharacters(in: .whitespaces)
                let nums = rhs.split(separator: "/", omittingEmptySubsequences: false).map { Metric.valid(Double($0)) }
                if nums.count != 4 || nums.contains(where: { $0 == nil }) { Diagnostics.shared.log("invalid ping metric") }
                if nums.count == 4 {
                    minMs = nums[0]
                    avgMs = nums[1]
                    maxMs = nums[2]
                    jitterMs = nums[3]
                }
            }
        }

        return PingStats(
            transmitted: transmitted,
            received: received,
            packetLossPct: lossPct,
            minMs: minMs,
            avgMs: avgMs,
            maxMs: maxMs,
            jitterMs: jitterMs
        )
    }

    nonisolated public static func parseCurlTrace(_ output: String) -> (httpOK: Bool, ttfbMs: Double?) {
        let parts = output.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        guard parts.count >= 2,
              let code = Int(parts[0]),
              let ttfbSec = Double(parts[1].replacingOccurrences(of: ",", with: ".")) else {
            return (false, nil)
        }
        let ok = (200...299).contains(code)
        return (ok, ok ? Metric.valid(ttfbSec * 1000.0) : nil)
    }

    nonisolated public static func parseCurlSpeed(_ output: String) -> (httpOK: Bool, bytes: Double, speedMbps: Double?) {
        let parts = output.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        guard parts.count >= 4,
              let code = Int(parts[0]),
              let bytes = Metric.valid(Double(parts[1]), max: 100_000_000),
              let bytesPerSec = Double(parts[2].replacingOccurrences(of: ",", with: ".")) else {
            return (false, 0, nil)
        }
        let ok = (200...299).contains(code) && bytes > 0 && bytesPerSec > 0
        let mbps = ok ? Metric.valid((bytesPerSec * 8.0) / 1_000_000.0) : nil
        return (ok, bytes, mbps)
    }

    nonisolated public static func computeHealthScore(
        avgPingMs: Double?,
        jitterMs: Double?,
        packetLossPct: Double,
        httpOK: Bool,
        speedMbps: Double?,
        ttfbMs: Double? = nil
    ) -> Int {
        breakdown(avgPingMs: avgPingMs, jitterMs: jitterMs, packetLossPct: packetLossPct,
                  httpOK: httpOK, speedMbps: speedMbps, ttfbMs: ttfbMs).score
    }

    struct Breakdown {
        let score: Int
        let base, loss, delay, jitter, https: Double
    }

    nonisolated static func breakdown(
        avgPingMs: Double?,
        jitterMs: Double?,
        packetLossPct: Double,
        httpOK: Bool,
        speedMbps: Double?,
        ttfbMs: Double? = nil
    ) -> Breakdown {
        let avgPingMs = Metric.valid(avgPingMs)
        let jitterMs = Metric.valid(jitterMs)
        let ttfbMs = Metric.valid(ttfbMs)
        let packetLossPct = Metric.valid(packetLossPct, max: 100) ?? 100
        if !httpOK && (packetLossPct >= 99.9 || avgPingMs == nil) {
            return Breakdown(score: 0, base: 0, loss: 0, delay: 0, jitter: 0, https: 0)
        }

        var baseScore: Double
        if let speed = Metric.valid(speedMbps), speed > 0 {
            // Logarithmic curve: 0.25 Mbps -> ~20, 1 Mbps -> ~45, 5 Mbps -> ~74, 20+ Mbps -> ~95
            let clamped = max(0.05, min(speed, 100.0))
            baseScore = 45.0 + 38.0 * log10(clamped)
            baseScore = max(12.0, min(98.0, baseScore))
        } else if httpOK {
            // A provisional estimate is capped below high-throughput measured links.
            baseScore = 80 - min(20, (ttfbMs ?? 300) / 40)
        } else {
            baseScore = 35.0
        }

        let noICMP = httpOK && avgPingMs == nil && packetLossPct >= 99.9
        let lossPenalty = noICMP ? 0 : packetLossPct * 2.5
        let pingPenalty: Double = {
            guard let ping = avgPingMs else { return min(20, (ttfbMs ?? 300) / 30) }
            if ping <= 60 { return 0.0 }
            return min(25.0, (ping - 60.0) / 12.0)
        }()
        let jitterPenalty: Double = {
            guard let jitter = jitterMs else { return 0.0 }
            if jitter <= 20 { return 0.0 }
            return min(15.0, (jitter - 20.0) / 8.0)
        }()
        let httpPenalty = httpOK ? 0.0 : 25.0

        var raw = baseScore - lossPenalty - pingPenalty - jitterPenalty - httpPenalty
        if !httpOK && avgPingMs != nil && packetLossPct < 50.0 {
            raw = max(10.0, raw)
        }
        let score = Metric.rounded(max(httpOK ? 1 : 0, min(100, raw.rounded())))
        return Breakdown(score: score, base: baseScore, loss: lossPenalty,
                         delay: pingPenalty, jitter: jitterPenalty, https: httpPenalty)
    }

    nonisolated public static func classifyStatus(score: Int, httpOK: Bool, packetLossPct: Double, avgPingMs: Double? = 0) -> ChannelStatus {
        if (!httpOK && packetLossPct >= 99.9) || (!httpOK && avgPingMs == nil) {
            return .offline
        }
        if !httpOK || (avgPingMs != nil && packetLossPct >= 10.0) || score < 45 {
            return .degraded
        }
        return .healthy
    }
}

// Each request owns a serial queue. Timeout, cancellation and callbacks all
// finish on that queue so a late TLS callback cannot resume a second time.
private final class BoundHTTPS: @unchecked Sendable {
    private let queue = DispatchQueue(label: "LinkPulse.https", qos: .utility)
    private let connection: NWConnection
    private var pending: CheckedContinuation<Double?, Never>?
    private var cancelled = false
    private var started = DispatchTime.now()
    private var prefix = Data()

    init(_ device: NWInterface) {
        let parameters = NWParameters.tls
        parameters.requiredInterface = device
        connection = NWConnection(host: "1.1.1.1", port: 443, using: parameters)
    }

    func measure() async -> Double? {
        await withTaskCancellationHandler(operation: {
            await withCheckedContinuation { continuation in
                queue.async {
                    self.pending = continuation
                    guard !self.cancelled else { self.finish(false); return }
                    self.started = .now()
                    self.connection.stateUpdateHandler = { state in
                        switch state {
                        case .ready:
                            let request = "GET /cdn-cgi/trace HTTP/1.1\r\nHost: 1.1.1.1\r\nConnection: close\r\n\r\n"
                            self.connection.send(content: Data(request.utf8), completion: .contentProcessed { error in
                                if error != nil { self.finish(false) } else { self.readStatus() }
                            })
                        case .failed, .cancelled: self.finish(false)
                        default: break
                        }
                    }
                    self.connection.start(queue: self.queue)
                    self.queue.asyncAfter(deadline: .now() + 2) { [weak self] in self?.finish(false) }
                }
            }
        }, onCancel: {
            self.queue.async {
                self.cancelled = true
                self.finish(false)
            }
        })
    }

    private func readStatus() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 512) { data, _, done, error in
            if let bytes = data { self.prefix.append(bytes) }
            if let end = self.prefix.firstIndex(of: 10) {
                let line = String(decoding: self.prefix[..<end], as: UTF8.self)
                self.finish(line.hasPrefix("HTTP/1.1 200 ") || line.hasPrefix("HTTP/1.0 200 "))
            } else if error != nil || done || self.prefix.count >= 512 {
                self.finish(false)
            } else {
                self.readStatus()
            }
        }
    }

    private func finish(_ ok: Bool) {
        guard let continuation = pending else { return }
        pending = nil
        connection.stateUpdateHandler = nil
        connection.cancel()
        let elapsed = DispatchTime.now().uptimeNanoseconds - started.uptimeNanoseconds
        continuation.resume(returning: ok ? Double(elapsed) / 1_000_000 : nil)
    }
}
