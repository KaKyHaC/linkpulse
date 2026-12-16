import Foundation
import UserNotifications

public final class NotificationManager {
    private var permissionGranted = false

    public init() {}

    public func requestAuthorizationIfNeeded() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { [weak self] granted, _ in
            self?.permissionGranted = granted
        }
    }

    public static func appleScriptArguments(title: String, body: String) -> [String] {
        [
            "-e", "on run argv",
            "-e", "display notification (item 1 of argv) with title (item 2 of argv)",
            "-e", "end run",
            "--", body, title
        ]
    }

    public func send(title: String, body: String) {
        if Bundle.main.bundleIdentifier != nil && permissionGranted {
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            content.sound = .default
            let request = UNNotificationRequest(
                identifier: UUID().uuidString,
                content: content,
                trigger: nil
            )
            UNUserNotificationCenter.current().add(request)
            return
        }

        // Graceful fallback when running unbundled or before UN authorization
        let args = Self.appleScriptArguments(title: title, body: body)
        DispatchQueue.global(qos: .utility).async {
            _ = ShellRunner.runSync(
                executable: "/usr/bin/osascript",
                arguments: args,
                timeout: 3.0
            )
        }
    }
}
