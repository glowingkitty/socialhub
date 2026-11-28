// Chat reminders. Setting one schedules a local notification (UNUserNotificationCenter; the
// system asks for permission the first time) so it arrives while the app is closed. While the
// app is open, a one-second check fires due reminders as an in-app toast with "Open" (iOS
// keeps app notifications out of the foreground unless the app shows them itself), and the
// pending system notification for it is withdrawn.
//
// Web counterparts: frontend/src/lib/chat-reminders.ts (startChatReminders,
// askNotificationPermission), frontend/src/lib/pages/ChatsPage.tsx (setReminder)
import Foundation
import UserNotifications
import SocialHubKit

@MainActor
final class ChatReminders {
    static let shared = ChatReminders()

    private var loop: Task<Void, Never>?
    private weak var model: AppModel?
    /// UI tests never trigger the system permission alert or schedule real notifications.
    private let enabled = !ProcessInfo.processInfo.arguments.contains("-SHUITest")
    private var asked = false

    /// Starts the in-app check once (fires wherever you are in the app, like the web).
    func start(_ model: AppModel) {
        self.model = model
        guard loop == nil else { return }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                self?.fireDue()
            }
        }
    }

    private func fireDue() {
        guard let model else { return }
        let now = Date()
        // Read first: mutating `state` every second would re-render and save for nothing.
        guard !ChatActions.dueReminders(model.state.conversations, now: now).isEmpty else { return }
        let due = model.state.takeDueReminders(now: now)
        for chat in due {
            withdraw(chat.id)
            model.notify("Reminder: \(chat.title)", action: ToastAction(title: "Open") { [weak model] in
                guard let model else { return }
                if model.section != .chats { model.select(.chats) }
                model.openChat(chat.id)
            })
        }
    }

    private static func identifier(_ chatId: String) -> String { "chat-reminder-\(chatId)" }

    /// Schedules (or replaces) the system notification for a chat's reminder; nil cancels it.
    func schedule(_ chat: Conversation, at date: Date?) {
        withdraw(chat.id)
        guard enabled, let date, date > Date() else { return }
        let center = UNUserNotificationCenter.current()
        let identifier = Self.identifier(chat.id)
        let content = UNMutableNotificationContent()
        content.title = "Reminder: \(chat.title)"
        content.body = chat.messages.last?.text ?? "Time to follow up."
        content.sound = .default
        content.threadIdentifier = identifier
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        let askFirst = !asked
        asked = true
        Task {
            if askFirst {
                // Permission is asked once, when the first reminder is set (web askNotificationPermission).
                _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
            }
            try? await center.add(request)
        }
    }

    /// "Delete account": every pending and delivered reminder (they show message text).
    func withdrawAll() {
        guard enabled else { return }
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }

    /// Removes a chat's pending and delivered reminder notification.
    func withdraw(_ chatId: String) {
        guard enabled else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [Self.identifier(chatId)])
        center.removeDeliveredNotifications(withIdentifiers: [Self.identifier(chatId)])
    }
}
