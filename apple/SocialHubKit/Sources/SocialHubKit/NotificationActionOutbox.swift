import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// Shared with the extension so communication notifications keep the same system actions.
public enum MessageNotificationActions {
    public static let category = "socialhub-message"
    public static let reply = "socialhub-message-reply"
    public static let thumbsUp = "socialhub-message-thumbs-up"
    public static let deliveryNotice = "notification_action_delivery"
}

public struct NotificationQuickAction: Codable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        case reply, thumbsUp
    }

    public let id: UUID
    public let chat: String
    public let message: String
    public let kind: Kind
    public let text: String?
    public let createdAt: Date
    public var readThrough: Int?
    public var reportedDelay = false

    public init?(payload: NotificationPayload, action: String, input: String?) {
        guard let destination = NotificationChatDestination(payload: payload),
              let message = destination.messageId else { return nil }
        switch action {
        case MessageNotificationActions.reply:
            guard let input = input?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !input.isEmpty else { return nil }
            kind = .reply
            text = input
        case MessageNotificationActions.thumbsUp:
            kind = .thumbsUp
            text = nil
        default:
            return nil
        }
        id = UUID()
        chat = destination.chat
        self.message = message
        createdAt = Date()
    }

    /// The stable ID also deduplicates a send that succeeds just before a suspension.
    var sendRequest: (operation: String, arguments: JSONValue) {
        let id = JSONValue.string(id.uuidString.lowercased())
        if let text {
            return ("chat_send", ["id": .string(chat), "text": .string(text),
                                  "reply_to": .string(message), "message_id": id])
        }
        return ("chat_message_action", ["id": .string(chat), "message_id": id, "action": [
            "kind": "react", "message": .string(message), "emoji": "👍", "active": true,
        ]])
    }
}

#if canImport(CryptoKit)
/// Stores a system response before calling the Rust core. The core owns MLS encryption,
/// its ciphertext outbox and the transport retries. This queue survives the work before MLS
/// has produced a packet, and holds the read receipt only after an acknowledged reply.
public struct NotificationActionOutbox {
    private let directory: URL
    private let key: SymmetricKey

    public init(directory: URL, notificationKey: Data) {
        self.directory = directory
        key = HKDF<SHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: notificationKey),
                                     info: Data("socialhub-notification-action-outbox-v1".utf8),
                                     outputByteCount: 32)
    }

    private func file(_ id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString)
    }

    public func write(_ item: NotificationQuickAction) throws {
        var folder = directory
        if !FileManager.default.fileExists(atPath: folder.path) {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var resources = URLResourceValues()
            resources.isExcludedFromBackup = true
            try folder.setResourceValues(resources)
        }
        let plain = try JSONEncoder().encode(item)
        let box = try AES.GCM.seal(plain, using: key, authenticating: Data(item.id.uuidString.utf8))
        guard let encrypted = box.combined else { throw CocoaError(.fileWriteUnknown) }
        #if os(iOS)
        try encrypted.write(to: file(item.id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try encrypted.write(to: file(item.id), options: .atomic)
        #endif
    }

    public func read(_ id: UUID) -> NotificationQuickAction? {
        guard let data = try? Data(contentsOf: file(id)),
              let box = try? AES.GCM.SealedBox(combined: data),
              let plain = try? AES.GCM.open(box, using: key, authenticating: Data(id.uuidString.utf8)) else { return nil }
        return try? JSONDecoder().decode(NotificationQuickAction.self, from: plain)
    }

    public func pending() -> [NotificationQuickAction] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { UUID(uuidString: $0.lastPathComponent).flatMap(read) }
            .sorted { $0.createdAt < $1.createdAt }
    }

    /// A failed send leaves the original action intact. A failed read receipt leaves the
    /// acknowledged sequence so it can be retried without sending another reply.
    @MainActor
    public func deliver(
        _ action: NotificationQuickAction,
        send: (NotificationQuickAction) async throws -> Int?,
        markRead: (String, Int) async throws -> Void,
        checkAccess: () throws -> Void
    ) async throws {
        var item = action
        if item.readThrough == nil {
            let sequence = try await send(item)
            try checkAccess()
            if item.kind == .reply, sequence == nil { throw CocoaError(.coderInvalidValue) }
            // Answering reads the chat up to the answer (a reaction without a sequence can't).
            if let sequence {
                item.reportedDelay = read(item.id)?.reportedDelay ?? item.reportedDelay
                item.readThrough = sequence
                try write(item)
            }
        }
        if let sequence = item.readThrough {
            try await markRead(item.chat, sequence)
            try checkAccess()
        }
        try FileManager.default.removeItem(at: file(item.id))
    }
}
#endif
