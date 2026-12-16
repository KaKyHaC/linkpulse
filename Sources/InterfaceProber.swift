import Foundation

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
}

public final class InterfaceProber {
    private var cachedCloudflareSpeedIP: [String: (ip: String, expiresAt: Date)] = [:]
    private let fallbackCloudflareIP = "162.159.140.220"

    public init() {}

    public func probeHealth(interface: String) async -> HealthProbeResult {
        async let pingTask = ShellRunner.run(
            executable: "/sbin/ping",
            arguments: ["-b", interface, "-c", "4", "-i", "0.25", "-W", "1200", "1.1.1.1"],
            timeout: 6.5
        )
        async let curlTask = ShellRunner.run(
            executable: "/usr/bin/curl",
            arguments: [
                "--interface", interface,
                "-4",
                "-s",
                "-o", "/dev/null",
                "--max-time", "6",
                "-w", "%{http_code} %{time_starttransfer}",
                "https://1.1.1.1/cdn-cgi/trace"
            ],
            timeout: 7.5
        )

        let (pingRes, curlRes) = await (pingTask, curlTask)
        let pingStats = Self.parsePingOutput(pingRes.stdout)
        let curlStats = Self.parseCurlTrace(curlRes.stdout)

        return HealthProbeResult(
            interfaceName: interface,
            ping: pingStats,
            httpOK: curlStats.httpOK,
            ttfbMs: curlStats.ttfbMs
        )
    }

    public func probeSpeed(interface: String) async -> SpeedProbeResult {
        let resolvedIP = await resolveSpeedHostViaDoH(interface: interface)

        let res = await ShellRunner.run(
            executable: "/usr/bin/curl",
            arguments: [
                "--interface", interface,
                "-4",
                "-s",
                "-o", "/dev/null",
                "--max-time", "8",
                "--resolve", "speed.cloudflare.com:443:\(resolvedIP)",
                "-w", "%{http_code} %{size_download} %{speed_download} %{time_total}",
                "https://speed.cloudflare.com/__down?bytes=524288"
            ],
            timeout: 9.5
        )

        // Note: curl exit code 28 (timeout) may still have valid partial bytes & speed_download in stdout
        let parsed = Self.parseCurlSpeed(res.stdout)
        return SpeedProbeResult(
            interfaceName: interface,
            speedMbps: parsed.speedMbps,
            bytesDownloaded: parsed.bytes
        )
    }

    private func resolveSpeedHostViaDoH(interface: String) async -> String {
        if let cached = cachedCloudflareSpeedIP[interface], cached.expiresAt > Date() {
            return cached.ip
        }

        let res = await ShellRunner.run(
            executable: "/usr/bin/curl",
            arguments: [
                "--interface", interface,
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

    public static func parsePingOutput(_ output: String) -> PingStats {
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
                    if let loss = Double(lossStr) {
                        lossPct = loss
                    }
                }
            } else if line.hasPrefix("round-trip min/avg/max/stddev =") {
                // Example: "round-trip min/avg/max/stddev = 28.551/57.895/241.717/61.756 ms"
                let rhs = line.replacingOccurrences(of: "round-trip min/avg/max/stddev =", with: "")
                    .replacingOccurrences(of: "ms", with: "")
                    .trimmingCharacters(in: .whitespaces)
                let nums = rhs.split(separator: "/").compactMap { Double($0) }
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

    public static func parseCurlTrace(_ output: String) -> (httpOK: Bool, ttfbMs: Double?) {
        let parts = output.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        guard parts.count >= 2,
              let code = Int(parts[0]),
              let ttfbSec = Double(parts[1].replacingOccurrences(of: ",", with: ".")) else {
            return (false, nil)
        }
        let ok = (200...399).contains(code)
        return (ok, ok ? ttfbSec * 1000.0 : nil)
    }

    public static func parseCurlSpeed(_ output: String) -> (httpOK: Bool, bytes: Double, speedMbps: Double?) {
        let parts = output.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        guard parts.count >= 4,
              let code = Int(parts[0]),
              let bytes = Double(parts[1]),
              let bytesPerSec = Double(parts[2].replacingOccurrences(of: ",", with: ".")) else {
            return (false, 0, nil)
        }
        let ok = (200...299).contains(code) && bytes > 0 && bytesPerSec > 0
        let mbps = ok ? (bytesPerSec * 8.0) / 1_000_000.0 : nil
        return (ok, bytes, mbps)
    }

    public static func computeHealthScore(
        avgPingMs: Double?,
        jitterMs: Double?,
        packetLossPct: Double,
        httpOK: Bool,
        speedMbps: Double?
    ) -> Int {
        if !httpOK && packetLossPct >= 99.9 {
            return 0
        }
        if !httpOK && avgPingMs == nil {
            return 0
        }

        var baseScore: Double
        if let speed = speedMbps {
            // Logarithmic curve: 0.25 Mbps -> ~20, 1 Mbps -> ~45, 5 Mbps -> ~74, 20+ Mbps -> ~95
            let clamped = max(0.05, min(speed, 100.0))
            baseScore = 45.0 + 38.0 * log10(clamped)
            baseScore = max(12.0, min(98.0, baseScore))
        } else if httpOK {
            baseScore = 62.0
        } else {
            baseScore = 35.0
        }

        let lossPenalty = packetLossPct * 2.5
        let pingPenalty: Double = {
            guard let ping = avgPingMs else { return 25.0 }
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
        return Int(max(0, min(100, raw.rounded())))
    }

    public static func classifyStatus(score: Int, httpOK: Bool, packetLossPct: Double, avgPingMs: Double? = 0) -> ChannelStatus {
        if (!httpOK && packetLossPct >= 99.9) || (!httpOK && avgPingMs == nil) || score == 0 {
            return .offline
        }
        if !httpOK || packetLossPct >= 10.0 || score < 45 {
            return .degraded
        }
        return .healthy
    }
}
