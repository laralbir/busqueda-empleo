import Foundation
import UserNotifications

public protocol NotificationDelivering: Sendable {
    func deliver(title: String, subtitle: String?, body: String) async
}

public struct MacOSNotificationDeliverer: NotificationDelivering {
    public init() {}

    public func deliver(title: String, subtitle: String?, body: String) async {
        // UNUserNotificationCenter requires a real .app bundle; headless daemon falls back to osascript
        if Bundle.main.bundleURL.pathExtension == "app" {
            let center = UNUserNotificationCenter.current()
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            if granted {
                let content = UNMutableNotificationContent()
                content.title = title
                if let subtitle, !subtitle.isEmpty {
                    content.subtitle = subtitle
                }
                content.body = body
                content.sound = .default
                let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
                try? await center.add(request)
                return
            }
        }

        // Headless fallback via osascript (non-blocking, safe if Notification Center is unavailable)
        let escTitle = appleScriptEscape(title)
        let escSubtitle = appleScriptEscape(subtitle ?? "")
        let escBody = appleScriptEscape(body)
        let script = subtitle != nil
            ? "display notification \"\(escBody)\" with title \"\(escTitle)\" subtitle \"\(escSubtitle)\""
            : "display notification \"\(escBody)\" with title \"\(escTitle)\""
        await Task.detached(priority: .utility) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = ["-e", script]
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            try? proc.run()
            proc.waitUntilExit()
        }.value
    }

    private func appleScriptEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: " ")
    }
}
