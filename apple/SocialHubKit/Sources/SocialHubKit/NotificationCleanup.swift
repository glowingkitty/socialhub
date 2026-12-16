// Which delivered notifications belong to a chat, and the app icon badge (docs/specs/
// push-notifications.md "Clearing read chats"). Pure, shared by the app and the Notification
// Service Extension. Web counterpart: frontend/src/lib/notification-cleanup.ts.
import Foundation

/// A notification in Notification Center, reduced to the opaque ids used for matching.
public struct DeliveredNotice: Equatable, Sendable {
    public let id: String
    public let kind: String
    public let chat: String?

    public init(id: String, thread: String, userInfo: [AnyHashable: Any]) {
        let payload = NotificationPayload(userInfo: userInfo)
        self.id = id
        kind = payload.kind
        chat = (payload.chat ?? (thread.isEmpty ? nil : thread))?.lowercased()
    }
}

public enum NotificationCleanup {
    /// Pushes about a chat. Local notices (reminders, delivery failures) are left alone.
    static let chatKinds: Set<String> = [NotificationKind.message.rawValue, NotificationKind.missedCall.rawValue,
                                         NotificationKind.call.rawValue, NotificationKind.groupJoinRequest.rawValue]

    /// The notifications to remove once `chat` has been read. Other chats keep theirs.
    public static func identifiers(for chat: String, in delivered: [DeliveredNotice]) -> [String] {
        let chat = chat.lowercased()
        return delivered.filter { chatKinds.contains($0.kind) && $0.chat == chat }.map(\.id)
    }

    /// Unread messages: per chat, the larger of the app's count and the message notifications still
    /// delivered (which also covers pushes that arrived while the app was not running).
    /// Chats in `read` count nothing.
    public static func badge(unread: [String: Int], delivered: [DeliveredNotice], read: Set<String> = []) -> Int {
        var pushed: [String: Int] = [:]
        for notice in delivered where notice.kind == NotificationKind.message.rawValue {
            if let chat = notice.chat { pushed[chat, default: 0] += 1 }
        }
        var counts = Dictionary(unread.map { ($0.key.lowercased(), $0.value) }, uniquingKeysWith: max)
        counts.merge(pushed, uniquingKeysWith: max)
        for chat in read { counts[chat.lowercased()] = nil }
        return counts.values.reduce(0) { $0 + max(0, $1) }
    }

    /// The badge for a message push arriving now, next to those already delivered.
    public static func badge(arriving id: String, delivered: [DeliveredNotice]) -> Int {
        badge(unread: [:], delivered: delivered.filter { $0.id != id }) + 1
    }
}
