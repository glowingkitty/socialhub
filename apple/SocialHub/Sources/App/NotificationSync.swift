// Keeps Notification Center and the app icon badge in step with what was read: the chat on screen
// has no delivered notifications, and the badge is the number of unread messages.
// Web counterpart: frontend/src/lib/notification-cleanup.ts (the web app has no badge).
import Foundation
import SocialHubKit
import UserNotifications

@MainActor
final class NotificationSync {
    static let shared = NotificationSync()

    private weak var model: AppModel?
    /// Chats answered from a notification, to clear without being on screen.
    private var answered: Set<String> = []
    private var worker: Task<Void, Never>?
    private var again = false

    /// Call after anything that may change what is read: new messages, a chat opening, the app
    /// becoming active or unlocking.
    func run(_ model: AppModel) {
        self.model = model
        schedule()
    }

    /// A quick reply or thumbs-up reads its chat, also on a background launch.
    func read(_ chat: String) {
        answered.insert(chat)
        model?.markChatRead(chat)
        schedule()
    }

    /// Signed out: nothing of that account stays behind.
    func reset() {
        worker?.cancel()
        worker = nil
        again = false
        answered = []
        let center = UNUserNotificationCenter.current()
        center.removeAllDeliveredNotifications()
        center.setBadgeCount(0, withCompletionHandler: nil)
    }

    private func schedule() {
        guard worker == nil else {
            again = true
            return
        }
        worker = Task {
            repeat {
                again = false
                await apply()
            } while again && !Task.isCancelled
            if !Task.isCancelled { worker = nil }
        }
    }

    private func apply() async {
        let center = UNUserNotificationCenter.current()
        let delivered = await center.deliveredNotifications().map {
            DeliveredNotice(id: $0.request.identifier, thread: $0.request.content.threadIdentifier,
                            userInfo: $0.request.content.userInfo)
        }
        guard !Task.isCancelled else { return }
        let live = model?.guest.live
        var read = answered
        answered = []
        if let model, let live, live.isAppActive, !model.appLock.locked, let open = live.openChatId {
            read.insert(open)
        }
        let ids = Set(read.flatMap { NotificationCleanup.identifiers(for: $0, in: delivered) })
        if !ids.isEmpty { center.removeDeliveredNotifications(withIdentifiers: Array(ids)) }
        // Until the account's chats are loaded, only the notifications say what is unread.
        var unread: [String: Int] = [:]
        if let model, let live, live.isSignedIn, live.chatsSynced {
            for chat in model.state.conversations where chat.archived != true && chat.request == nil {
                unread[chat.id] = chat.unread
            }
        }
        let badge = NotificationCleanup.badge(unread: unread, delivered: delivered.filter { !ids.contains($0.id) }, read: read)
        try? await center.setBadgeCount(badge)
    }
}
