// Catch-up nudges on the notification centre (docs/specs/catch-up-nudges.md): the local requests,
// the action category and the queue file shared by the app and the notification extension (the
// app group). The extension cancels and re-books from the queue when a message push for a booked
// person's chat arrives while the app is closed; the app writes the queue whenever it plans.
//
// Web counterpart: none (the web shows in-app suggestions; frontend/src/lib/catch-up.ts)
#if canImport(CryptoKit)
import CryptoKit
#endif
import Foundation
#if canImport(UserNotifications)
import UserNotifications

extension CatchUp {
    public static func request(_ planned: Planned, calendar: Calendar = .current) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = planned.title
        content.body = planned.body
        QuietNotifications.apply(content) // lockdown (Lockdown.swift): "New message" only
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
/// closed); writes are atomic. It holds planned notification texts (names) and chat, person and
/// contact ids, so it is never kept in plaintext (AGENTS.md "Private data at rest";
/// docs/legal/data-inventory.md), and its folder is excluded from backups:
/// - shared with the notification extension (iOS App Group `CatchUp/`): `catchup-queue.sealed`,
///   AES-GCM under a key derived (HKDF, `socialhub-catch-up-queue-v1`) from the widget key both
///   share in the Keychain group (WidgetKeychain.swift; `sharedKey`);
/// - app only (macOS, or iOS before the widget key exists): `catchup-queue.json.sealed` through
///   the app's sealer (PrivateFiles, purpose `catch-up`).
/// A plaintext `catchup-queue.json` of an older build is read once, sealed and shredded.
public struct CatchUpQueueStore: Sendable {
    public static let purpose = "catch-up"
    /// The plaintext queue of older builds (and the app-only store's name).
    public let url: URL
    public let container: String?
    #if canImport(CryptoKit)
    private let key: SymmetricKey?
    #endif

    /// App only, sealed by the app's sealer.
    public init(directory: URL, container: String? = nil) {
        url = directory.appendingPathComponent("catchup-queue.json")
        self.container = container
        #if canImport(CryptoKit)
        key = nil
        #endif
    }

    #if canImport(CryptoKit)
    /// Shared with the notification extension: sealed under a key derived from `sharedKey`.
    public init(directory: URL, sharedKey: Data) {
        url = directory.appendingPathComponent("catchup-queue.json")
        container = nil
        key = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: sharedKey),
                                    info: Data("socialhub-catch-up-queue-v1".utf8), outputByteCount: 32)
    }

    var sharedURL: URL { url.deletingLastPathComponent().appendingPathComponent("catchup-queue.sealed") }
    #endif

    #if os(iOS) && canImport(CryptoKit)
    /// The key the app and the extension share (the app sets `{ WidgetKeychain.ensure() }`, the
    /// extension `{ WidgetKeychain.load() }`); without it there is no shared queue.
    nonisolated(unsafe) public static var sharedKey: (@Sendable () -> Data?)?

    /// In the app group, next to the notification caches.
    public static var shared: CatchUpQueueStore? {
        guard let base = NotificationAvatarCache.sharedDirectory?.deletingLastPathComponent(),
              let key = sharedKey?() else { return nil }
        return CatchUpQueueStore(directory: base.appendingPathComponent("CatchUp", isDirectory: true), sharedKey: key)
    }
    #endif

    private static let context = Data("socialhub-catch-up-queue:1".utf8)

    private func plain() -> Data? {
        #if canImport(CryptoKit)
        if let key {
            if let sealed = try? Data(contentsOf: sharedURL) {
                guard let box = try? AES.GCM.SealedBox(combined: sealed),
                      let plain = try? AES.GCM.open(box, using: key, authenticating: Self.context) else {
                    try? FileManager.default.removeItem(at: sharedURL)
                    return nil
                }
                return plain
            }
            guard let old = try? Data(contentsOf: url) else { return nil }
            try? write(old)
            return old
        }
        #endif
        return PrivateFiles.read(url, purpose: Self.purpose, container: container)
    }

    private func write(_ data: Data) throws {
        let folder = url.deletingLastPathComponent()
        #if canImport(CryptoKit)
        if let key {
            guard let sealed = try AES.GCM.seal(data, using: key, authenticating: Self.context).combined else { return }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            DeviceFiles.excludeFromBackup(folder)
            #if os(iOS)
            try sealed.write(to: sharedURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            #else
            try sealed.write(to: sharedURL, options: .atomic)
            #endif
            if FileManager.default.fileExists(atPath: url.path) { PrivateFiles.shred(url) }
            return
        }
        #endif
        try PrivateFiles.write(data, to: url, purpose: Self.purpose, container: container)
    }

    public func load() -> CatchUp.Queue {
        guard let data = plain() else { return CatchUp.Queue() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return (try? decoder.decode(CatchUp.Queue.self, from: data)) ?? CatchUp.Queue()
    }

    public func save(_ queue: CatchUp.Queue) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        guard let data = try? encoder.encode(queue) else { return }
        try? write(data)
    }

    /// Removes the queue in every form (sign-out wipe).
    public func clear() {
        PrivateFiles.remove(url)
        #if canImport(CryptoKit)
        try? FileManager.default.removeItem(at: sharedURL)
        #endif
    }
}
