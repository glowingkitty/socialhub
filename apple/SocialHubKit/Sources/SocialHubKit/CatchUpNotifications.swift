// Catch-up nudges on the notification centre (docs/specs/catch-up-nudges.md): the local requests,
// the action category and the queue file shared by the app and the notification extension (the
// app group). The extension cancels and re-books from the queue when a message push for a booked
// person's chat arrives while the app is closed; the app writes the queue whenever it plans.
//
// Web counterpart: none (the web shows in-app suggestions; frontend/src/lib/catch-up.ts)
import Foundation
#if canImport(UserNotifications)
import UserNotifications

extension CatchUp {
    public static func request(_ planned: Planned, calendar: Calendar = .current) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = planned.title
        content.body = planned.body
        content.sound = .default
        content.categoryIdentifier = categoryId
        content.threadIdentifier = planned.id
        var info: [String: Any] = ["catchup": planned.slot.rawValue, "key": planned.key]
        if let chat = planned.chatId { info["chat"] = chat }
        if let person = planned.personId { info["person"] = person }
        if let contact = planned.contactId { info["contact"] = contact }
        content.userInfo = info
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: planned.date)
        return UNNotificationRequest(identifier: planned.id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
    }

    public static var category: UNNotificationCategory {
        UNNotificationCategory(
            identifier: categoryId,
            actions: [
                UNNotificationAction(identifier: Action.message.rawValue, title: Action.message.title, options: [.foreground]),
                UNNotificationAction(identifier: Action.inTouch.rawValue, title: Action.inTouch.title, options: []),
                UNNotificationAction(identifier: Action.notNow.rawValue, title: Action.notNow.title, options: []),
            ],
            intentIdentifiers: [], options: [])
    }
}
#endif

/// The queue file. One writer at a time in practice (the app, or the extension while the app is
/// closed); writes are atomic.
public struct CatchUpQueueStore: Sendable {
    public let url: URL
    public init(directory: URL) { url = directory.appendingPathComponent("catchup-queue.json") }

    #if os(iOS) && canImport(CryptoKit)
    /// In the app group, next to the notification caches.
    public static var shared: CatchUpQueueStore? {
        guard let base = NotificationAvatarCache.sharedDirectory?.deletingLastPathComponent() else { return nil }
        return CatchUpQueueStore(directory: base.appendingPathComponent("CatchUp", isDirectory: true))
    }
    #endif

    public func load() -> CatchUp.Queue {
        guard let data = try? Data(contentsOf: url) else { return CatchUp.Queue() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return (try? decoder.decode(CatchUp.Queue.self, from: data)) ?? CatchUp.Queue()
    }

    public func save(_ queue: CatchUp.Queue) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        guard let data = try? encoder.encode(queue) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try? data.write(to: url, options: .atomic)
        #endif
    }
}
