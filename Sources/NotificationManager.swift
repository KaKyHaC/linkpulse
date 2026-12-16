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
        let safeTitle = title.replacingOccurrences(of: "\"", with: "\\\"")
        let safeBody = body.replacingOccurrences(of: "\"", with: "\\\"")
        DispatchQueue.global(qos: .utility).async {
            _ = ShellRunner.runSync(
                executable: "/usr/bin/osascript",
                arguments: ["-e", "display notification \"\(safeBody)\" with title \"\(safeTitle)\""],
                timeout: 3.0
            )
        }
    }
}
