import AppKit
import SwiftUI

@main
struct ScreenshotRenderer {
    @MainActor
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)

        guard CommandLine.arguments.count >= 2 else {
            fputs("Usage: render_screenshots <output_dir>\n", stderr)
            exit(1)
        }
        let outDir = CommandLine.arguments[1]
        try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

        let now = Date()
        let scoreValues = [88, 90, 91, 89, 85, 78, 65, 52, 58, 72, 84, 89, 92, 93, 91, 90, 92, 94, 93, 95, 94, 92, 93, 94]
        let pingValues: [Double] = [18, 17, 16, 19, 24, 38, 62, 85, 71, 42, 22, 18, 16, 15, 17, 18, 16, 15, 16, 15, 16, 17, 16, 16]

        let wifiHistory: [ProbeSample] = (0..<scoreValues.count).map { idx in
            ProbeSample(
                timestamp: now.addingTimeInterval(TimeInterval((idx - scoreValues.count) * 5)),
                avgPingMs: pingValues[idx],
                jitterMs: 2.4,
                packetLossPct: 0.0,
                httpOK: true,
                ttfbMs: 85,
                speedMbps: 48.2,
                score: scoreValues[idx]
            )
        }

        var wifiChannel = NetworkChannel(
            interfaceName: "en0",
            serviceName: "Wi-Fi",
            ipAddress: "192.168.1.42",
            gateway: "192.168.1.1",
            ssid: "Home_WiFi",
            kind: .wifi,
            customName: "Home Wi-Fi",
            isActive: true,
            isHomeWiFi: true,
            status: .healthy,
            score: 94,
            avgPingMs: 16,
            jitterMs: 2.1,
            packetLossPct: 0,
            httpOK: true,
            ttfbMs: 82,
            speedMbps: 48.2,
            lastSpeedTestAt: now,
            lastProbeAt: now,
            history: wifiHistory
        )

        let iphoneChannel = NetworkChannel(
            interfaceName: "en5",
            serviceName: "iPhone USB",
            ipAddress: "172.20.10.4",
            gateway: "172.20.10.1",
            ssid: nil,
            kind: .iphoneUSB,
            customName: nil,
            isActive: false,
            isHomeWiFi: false,
            status: .healthy,
            score: 83,
            avgPingMs: 42,
            jitterMs: 6.0,
            packetLossPct: 0,
            httpOK: true,
            ttfbMs: 140,
            speedMbps: 11.4,
            lastSpeedTestAt: now,
            lastProbeAt: now,
            history: []
        )

        let androidChannel = NetworkChannel(
            interfaceName: "feth0",
            serviceName: nil,
            ipAddress: "192.168.42.129",
            gateway: "192.168.42.1",
            ssid: nil,
            kind: .androidUSB,
            customName: "Android USB",
            isActive: false,
            isHomeWiFi: false,
            status: .healthy,
            score: 74,
            avgPingMs: 54,
            jitterMs: 8.5,
            packetLossPct: 0,
            httpOK: true,
            ttfbMs: 175,
            speedMbps: 6.8,
            lastSpeedTestAt: now,
            lastProbeAt: now,
            history: []
        )

        let demoEvents = [
            SwitchEvent(
                timestamp: now.addingTimeInterval(-180),
                fromName: "iPhone USB",
                toName: "Home Wi-Fi",
                reason: "Home Wi-Fi recovered"
            ),
            SwitchEvent(
                timestamp: now.addingTimeInterval(-2400),
                fromName: "Home Wi-Fi",
                toName: "iPhone USB",
                reason: "Connection lost"
            )
        ]

        let demoSettings = AppSettings(
            language: .en,
            homeWiFiSSID: "Home_WiFi",
            speedtestIntervalSec: 120,
            speedtestSizeKB: 512,
            pingIntervalSec: 5,
            pingPacketCount: 4,
            pingTargetHost: "1.1.1.1",
            adaptiveBackupProbing: true,
            compactMenuBar: false,
            emergencyLossThresholdPct: 20.0,
            smartUpgradeScoreDelta: 20,
            antiFlapCooldownSec: 45.0,
            customNamesByKey: [:],
            manualHomeInterfaces: []
        )

        wifiChannel.speedHistory = [ChartPoint(timestamp: now, value: 48.2)]
        let engine = FailoverEngine(
            demoChannels: [wifiChannel, iphoneChannel, androidChannel],
            demoEvents: demoEvents,
            mode: .auto,
            isAuthorized: true,
            settings: demoSettings
        )

        renderTab(.dashboard, engine: engine, to: "\(outDir)/dashboard.png")
        renderTab(.settings, engine: engine, to: "\(outDir)/settings.png")
        renderTab(.guide, engine: engine, to: "\(outDir)/guide.png")
        if CommandLine.arguments.contains("--stress") {
            var uk = demoSettings
            uk.language = .uk
            let alternate = FailoverEngine(demoChannels: [wifiChannel, iphoneChannel, androidChannel],
                                            demoEvents: demoEvents, settings: uk)
            renderTab(.dashboard, engine: alternate, to: "\(outDir)/dashboard-uk.png")
            renderTab(.settings, engine: alternate, to: "\(outDir)/settings-uk.png")
            let plot = NSHostingView(rootView: ChannelPlot(engine: engine, ch: wifiChannel, metric: .constant(.speed)))
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 360, height: 200),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = plot
            for i in 0..<1000 {
                autoreleasepool {
                    let jitter = [Double.nan, .infinity, -.infinity, 1e300, 0.25][i % 5]
                    wifiChannel.history.append(ProbeSample(timestamp: Date(), avgPingMs: 12, jitterMs: jitter,
                        packetLossPct: 0, httpOK: true, ttfbMs: 100, speedMbps: nil, score: 80))
                    wifiChannel.history = Array(wifiChannel.history.suffix(100))
                    plot.rootView = ChannelPlot(engine: i % 4 < 2 ? engine : alternate, ch: wifiChannel,
                        metric: .constant(i % 2 == 0 ? .speed : .jitter))
                    plot.layoutSubtreeIfNeeded()
                    window.display()
                    if i % 100 == 0 { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
                }
            }
            window.close()
            print("Rendered 1000 alternating Speed/Jitter states")
        }
        print("Rendered screenshots to \(outDir)")
    }

    @MainActor
    static func renderTab(_ tab: PopoverTab, engine: FailoverEngine, to path: String) {
        let size = NSSize(width: 404, height: 610)
        let root = ZStack {
            RoundedRectangle(cornerRadius: 14)
                .fill(Color(red: 0.115, green: 0.125, blue: 0.145))
            PopoverView(engine: engine, initialTab: tab, onQuitAndRestore: {})
        }
        .frame(width: size.width, height: size.height)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color.white.opacity(0.14), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .preferredColorScheme(.dark)
        .environment(\.displayScale, 2)

        let hosting = NSHostingView(rootView: root)
        hosting.frame = NSRect(origin: .zero, size: size)
        hosting.appearance = NSAppearance(named: .darkAqua)

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .darkAqua)
        window.backgroundColor = .clear
        window.isOpaque = false
        window.contentView = hosting
        window.display()

        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        hosting.layoutSubtreeIfNeeded()

        let pixelW = Int(size.width * 2)
        let pixelH = Int(size.height * 2)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelW,
            pixelsHigh: pixelH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            fputs("Failed to create bitmap rep for \(path)\n", stderr)
            return
        }
        rep.size = size
        hosting.cacheDisplay(in: hosting.bounds, to: rep)

        guard let png = rep.representation(using: .png, properties: [:]) else {
            fputs("Failed to encode PNG for \(path)\n", stderr)
            return
        }
        do {
            try png.write(to: URL(fileURLWithPath: path))
            print("Saved \(path)")
        } catch {
            fputs("Write failed for \(path): \(error)\n", stderr)
        }
        window.close()
    }
}
