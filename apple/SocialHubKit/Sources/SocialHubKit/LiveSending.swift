// A sent message is in the chat the moment Send is tapped (Marco, 6 Dec 2026: on iOS it showed up
// only after a long delay). docs/specs/chat-sending.md; web ChatsPage `sendRemote`/`deliver`.
//
// The bubble is inserted before anything is encrypted or uploaded, under a UUID this device picks;
// the core sends the message with exactly that id (`chat_send` `message_id`), so the server's copy
// replaces the bubble in place when the history is read back: no jump, no second bubble. Under the
// bubble: "Sending…", then "Sent"; "Not sent · Retry" when it failed (Retry sends the same message
// again; the core finishes one that reached the server but whose answer was lost).
import Foundation

/// A text or sticker on its way.
struct PendingSend: Equatable, Sendable {
    var chatId: String
    var message: LiveMessage
    var file: (name: String, bytes: Data)?
    var replyTo: String?
    var linkPreview: ChatLinkPreview?
    var sticker: MessageSticker?
    /// Spaces and events named with "@" (docs/specs/chat-mentions.md).
    var mentions: [ChatMention] = []
    /// A reply to a profile picture (docs/specs/profile-picture-history.md).
    var pictureReply: PictureReply? = nil
    /// A shared post, event, space or project (docs/specs/chat-shared-items.md).
    var shared: SharedItem? = nil

    static func == (a: PendingSend, b: PendingSend) -> Bool {
        a.chatId == b.chatId && a.message == b.message && a.file?.name == b.file?.name && a.file?.bytes == b.file?.bytes
            && a.replyTo == b.replyTo && a.linkPreview == b.linkPreview && a.sticker == b.sticker && a.mentions == b.mentions
            && a.pictureReply == b.pictureReply && a.shared == b.shared
    }
}

extension LiveSession {
    /// A new message id: a lowercase UUID v4 (what the server accepts).
    public nonisolated static func newMessageId() -> String { UUID().uuidString.lowercased() }

    /// Own messages on their way in a chat, in the order sent.
    func pendingMessages(_ chatId: String) -> [LiveMessage] {
        pendingSends.filter { $0.chatId == chatId }.map(\.message)
    }

    /// Shows the message at once, then sends it.
    func begin(_ pending: PendingSend) async throws {
        var pending = pending
        pending.message.upload = MessageUpload(phase: .sending)
        pendingSends.append(pending)
        if let index = chats.firstIndex(where: { $0.id == pending.chatId }) {
            chats[index].messages.append(pending.message)
        }
        onChange?()
        try await deliver(pending.message.id)
    }

    /// "Not sent · Retry": the same message (same id) again.
    public func retrySend(_ id: String) async throws {
        try await deliver(id)
    }

    /// Remove platform retries before asking the shared core to drop its durable send.
    @discardableResult
    public func cancelSend(_ id: String, in chatId: String) async throws -> Bool {
        sendTasks[id]?.cancel()
        pendingSends.removeAll { $0.chatId == chatId && $0.message.id == id }
        queuedSends[chatId]?.removeAll { $0.id == id }
        if queuedSends[chatId]?.isEmpty == true { queuedSends[chatId] = nil }
        let result = try await call("chat_cancel_send", ["id": .string(chatId), "message": .string(id)])
        let cancelled = result["cancelled"].bool == true
        if let index = chats.firstIndex(where: { $0.id == chatId }) {
            chats[index].messages.removeAll { $0.id == id && $0.upload != nil }
        }
        onChange?()
        return cancelled
    }

    /// The local state of a message on its way (both the list and the chat's copy).
    func setUpload(_ id: String, _ upload: MessageUpload?) {
        if let at = pendingSends.firstIndex(where: { $0.message.id == id }) { pendingSends[at].message.upload = upload }
        for index in chats.indices {
            if let at = chats[index].messages.firstIndex(where: { $0.id == id }), chats[index].messages[at].upload != nil {
                chats[index].messages[at].upload = upload
            }
        }
        onChange?()
    }

    func dispatchSend(_ id: String, _ args: JSONValue, bytes: Data? = nil) async throws {
        guard sendTasks[id] == nil else { throw CoreError("message_already_sending") }
        let task = Task { _ = try await call("chat_send", args, bytes: bytes) }
        sendTasks[id] = task
        defer { sendTasks[id] = nil }
        try await task.value
    }

    func deliver(_ id: String) async throws {
        guard sendTasks[id] == nil, let pending = pendingSends.first(where: { $0.message.id == id }) else { return }
        let chatId = pending.chatId
        setUpload(id, MessageUpload(phase: .sending))
        var args: JSONValue = ["id": .string(chatId), "text": .string(pending.sticker == nil ? pending.message.text : ""),
                               "reply_to": pending.replyTo.map(JSONValue.string) ?? .null,
                               "link_preview": pending.linkPreview?.wire ?? .null, "message_id": .string(id)]
        if case .object(var object) = args {
            if let file = pending.file { object["filename"] = .string(file.name) }
            if let sticker = pending.sticker { object["sticker"] = ["id": .string(sticker.id), "alt": .string(sticker.alt)] }
            if !pending.mentions.isEmpty { object["mentions"] = .array(pending.mentions.map(\.wire)) }
            if let reply = pending.pictureReply { object["picture_reply"] = reply.wire }
            if let shared = pending.shared, pending.file == nil { object["shared"] = shared.wire }
            if let place = pending.message.details?.place { object["place"] = place.wire }
            args = .object(object)
        }
        do {
            try await dispatchSend(id, args, bytes: pending.file?.bytes)
        } catch let error as CoreError where pending.file == nil && pending.sticker == nil && pending.pictureReply == nil
                    && error.raw.contains("device_enrollment_pending") {
            guard pendingSends.contains(where: { $0.message.id == id }) else { return }
            // Not an error for the person: it goes out (same id) once this device was added.
            pendingSends.removeAll { $0.message.id == id }
            if let index = chats.firstIndex(where: { $0.id == chatId }) { chats[index].messages.removeAll { $0.id == id } }
            queueSend(pending.message.text, in: chatId, replyTo: pending.replyTo, linkPreview: pending.linkPreview,
                      mentions: pending.mentions, shared: pending.shared, place: pending.message.details?.place, id: id)
            return
        } catch {
            guard pendingSends.contains(where: { $0.message.id == id }) else { return }
            setUpload(id, MessageUpload(phase: .failed, error: CoreErrors.message(error, fallback: L10n.Misc.messageSendFailed)))
            throw error
        }
        // Unless a refresh already brought the server's copy.
        if pendingSends.contains(where: { $0.message.id == id }) { setUpload(id, MessageUpload(phase: .sent)) }
        // You replied: the wait ends at once (the server agrees on the next refresh), and the
        // core has ended this chat's manual reminder on every device.
        if let index = chats.firstIndex(where: { $0.id == chatId }) { chats[index].waitingSince = nil }
        if phase == .signedIn { reminders[chatId] = nil }
        try? await readChat(chatId)
        onChange?()
    }
}
