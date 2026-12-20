#if os(macOS)
import Foundation
import UserNotifications

/// Notificação do sistema quando o modo automático termina a análise de uma sessão (só no Mac).
enum SessionNotifier {
    static func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func post(sessionLabel: String, summary: String) {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Coach analysis ready", comment: "System notification title")
        content.subtitle = sessionLabel
        content.body = summary
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }
}
#endif
