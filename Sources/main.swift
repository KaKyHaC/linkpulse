import AppKit
import SwiftUI
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var engine: FailoverEngine!
    private var cancellables = Set<AnyCancellable>()
    private var pulseTimer: Timer?
    private var pulsePhase: CGFloat = 0.0

    @MainActor
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        self.engine = FailoverEngine()

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.action = #selector(togglePopover(_:))
            button.target = self
            button.imagePosition = .imageLeft
            button.image = makeStatusDotImage(color: .systemGray, pulsePhase: nil)
            button.title = " LinkPulse"
        }
        self.statusItem = item

        let pop = NSPopover()
        pop.behavior = .transient
        pop.contentSize = NSSize(width: 404, height: 610)
        pop.contentViewController = NSHostingController(
            rootView: PopoverView(
                engine: engine,
                onQuitAndRestore: { [weak self] in
                    self?.quitAndRestore()
                }
            )
        )
        self.popover = pop

        bindStatusItem()
        engine.start()
    }

    @MainActor
    func applicationWillTerminate(_ notification: Notification) {
        pulseTimer?.invalidate()
        pulseTimer = nil
        engine?.shutdownAndRestore()
    }

    @MainActor
    @objc private func togglePopover(_ sender: AnyObject?) {
        guard let pop = popover, let button = statusItem?.button else { return }
        if pop.isShown {
            pop.performClose(sender)
        } else {
            pop.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    @MainActor
    private func quitAndRestore() {
        popover?.performClose(nil)
        pulseTimer?.invalidate()
        pulseTimer = nil
        engine.shutdownAndRestore()
        NSApp.terminate(nil)
    }

    @MainActor
    private func bindStatusItem() {
        Publishers.CombineLatest3(engine.$channels, engine.$mode, engine.$settings)
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _, _ in
                self?.updateStatusItemTitle()
            }
            .store(in: &cancellables)

        engine.$isProbing
            .receive(on: RunLoop.main)
            .sink { [weak self] probing in
                self?.updatePulseAnimation(active: probing)
            }
            .store(in: &cancellables)
    }

    @MainActor
    private func updatePulseAnimation(active: Bool) {
        if active {
            if pulseTimer == nil {
                pulsePhase = 0.0
                pulseTimer = Timer.scheduledTimer(withTimeInterval: 0.065, repeats: true) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        guard let self = self else { return }
                        self.pulsePhase = (self.pulsePhase + 0.08).truncatingRemainder(dividingBy: 1.0)
                        self.updateStatusItemTitle()
                    }
                }
            }
        } else {
            pulseTimer?.invalidate()
            pulseTimer = nil
            pulsePhase = 0.0
            updateStatusItemTitle()
        }
    }

    @MainActor
    private func updateStatusItemTitle() {
        guard let button = statusItem?.button else { return }
        guard let active = engine.activeChannel else {
            button.image = makeStatusDotImage(
                color: .systemGray,
                pulsePhase: engine.isProbing ? pulsePhase : nil
            )
            button.title = " LinkPulse"
            return
        }

        let dotColor = HealthColor.nsColor(score: active.score, status: active.status)
        button.image = makeStatusDotImage(
            color: dotColor,
            pulsePhase: engine.isProbing ? pulsePhase : nil
        )

        let lockSuffix = (engine.mode == .locked) ? " 🔒" : (engine.mode == .paused ? " ⏸" : "")
        let metricStr: String = {
            if let sp = active.speedMbps {
                if sp < 1.0 { return String(format: " %.1fM", sp) }
                return String(format: " %.0fM", sp)
            }
            if let ping = active.avgPingMs {
                return " \(Int(ping.rounded()))ms"
            }
            return " —"
        }()

        let text: String
        if engine.settings.compactMenuBar {
            text = "\(metricStr)\(lockSuffix)"
        } else {
            text = " \(active.menuBarShortName)\(metricStr)\(lockSuffix)"
        }

        let font = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .medium)
        button.attributedTitle = NSAttributedString(string: text, attributes: [.font: font])
    }

    private func makeStatusDotImage(color: NSColor, pulsePhase: CGFloat?) -> NSImage {
        let size = NSSize(width: 13, height: 13)
        let img = NSImage(size: size)
        img.lockFocus()
        let center = NSPoint(x: 6.5, y: 6.5)

        if let phase = pulsePhase {
            let minR: CGFloat = 3.2
            let maxR: CGFloat = 6.0
            let r = minR + (maxR - minR) * phase
            let alpha = (1.0 - phase) * 0.78
            color.withAlphaComponent(alpha).setStroke()
            let ring = NSBezierPath(ovalIn: NSRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
            ring.lineWidth = 1.4
            ring.stroke()
        } else {
            color.withAlphaComponent(0.24).setFill()
            NSBezierPath(ovalIn: NSRect(x: 1.5, y: 1.5, width: 10, height: 10)).fill()
        }

        color.setFill()
        NSBezierPath(ovalIn: NSRect(x: 3.0, y: 3.0, width: 7, height: 7)).fill()
        img.unlockFocus()
        img.isTemplate = false
        return img
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
