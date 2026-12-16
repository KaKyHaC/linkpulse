import AppKit
import SwiftUI
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var engine: FailoverEngine!
    private var cancellables = Set<AnyCancellable>()

    @MainActor
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        self.engine = FailoverEngine()

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.action = #selector(togglePopover(_:))
            button.target = self
            button.imagePosition = .imageLeft
            button.image = makeStatusDotImage(color: .systemGray)
            button.title = " LinkPulse"
        }
        self.statusItem = item

        let pop = NSPopover()
        pop.behavior = .transient
        pop.contentSize = NSSize(width: 396, height: 590)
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
    }

    @MainActor
    private func updateStatusItemTitle() {
        guard let button = statusItem?.button else { return }
        guard let active = engine.activeChannel else {
            button.image = makeStatusDotImage(color: .systemGray)
            button.title = " LinkPulse"
            return
        }

        let dotColor: NSColor
        switch active.status {
        case .healthy: dotColor = .systemGreen
        case .degraded: dotColor = .systemOrange
        case .offline: dotColor = .systemRed
        case .probing: dotColor = .systemGray
        }
        button.image = makeStatusDotImage(color: dotColor)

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

    private func makeStatusDotImage(color: NSColor) -> NSImage {
        let size = NSSize(width: 11, height: 11)
        let img = NSImage(size: size)
        img.lockFocus()
        color.withAlphaComponent(0.28).setFill()
        NSBezierPath(ovalIn: NSRect(x: 0.5, y: 0.5, width: 10, height: 10)).fill()
        color.setFill()
        NSBezierPath(ovalIn: NSRect(x: 2.0, y: 2.0, width: 7, height: 7)).fill()
        img.unlockFocus()
        img.isTemplate = false
        return img
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
