// A newly signed-in or paired device (Marco's Apple Watch, 6 Dec 2026: "your device is still
// being added" on an account with many chats) reads every chat at once but can send in one only
// after a device already in it added it to the chat's encrypted group. The core's `chats_enrol`
// joins every chat it was added to and keeps a free key package per chat it still waits for, so
// the next maintenance pass of the iPhone (or the other person) adds it everywhere; a text sent
// meanwhile waits here and goes out by itself once this device was added.
//
// Server test: crates/socialhub-server/tests/device_enrolment.rs.
import Foundation

/// A text sent while this device was still being added to the chat.
struct QueuedSend: Equatable, Sendable {
    var id: String
    var text: String
    var replyTo: String?
    var linkPreview: ChatLinkPreview?
    var mentions: [ChatMention] = []
    var shared: SharedItem? = nil
    var place: ChatPlace? = nil
    var createdAt: String
}

extension QueuedSend {
    /// Sent with this id when it is the bubble's (a UUID; LiveSending.swift).
    var messageId: String? { id.hasPrefix("queued-") ? nil : id }
}

extension LiveSession {
    /// Chats with a text waiting for this device to be added.
    public var waitingToSend: Set<String> { Set(queuedSends.keys) }

    /// Notice while a text waits (not an error: it is sent by itself).
    public static var enrolmentWaitNotice: String { L10n.Misc.enrolmentWait }

    func queueSend(_ text: String, in chatId: String, replyTo: String?, linkPreview: ChatLinkPreview?,
                   mentions: [ChatMention] = [], shared: SharedItem? = nil, place: ChatPlace? = nil, id: String? = nil) {
        queuedSends[chatId, default: []].append(QueuedSend(id: id ?? Self.newMessageId(), text: text, replyTo: replyTo,
                                                           linkPreview: linkPreview, mentions: mentions, shared: shared, place: place,
                                                           createdAt: ChatActions.iso(Date())))
        if let index = chats.firstIndex(where: { $0.id == chatId }) {
            if chats[index].enrolling != true { chats[index].enrolling = true }
            chats[index].messages.append(contentsOf: queuedMessages(chatId).suffix(1))
        }
        notice = Self.enrolmentWaitNotice
        // Check again soon instead of at the next regular pass.
        lastEnrolPass = .distantPast
        onChange?()
    }

    /// The waiting texts as own messages at the end of the chat.
    func queuedMessages(_ chatId: String) -> [LiveMessage] {
        (queuedSends[chatId] ?? []).map { queued -> LiveMessage in
            var message = LiveMessage(id: queued.id, authorId: "me", sender: username, text: queued.text, createdAt: queued.createdAt, attachment: nil)
            message.upload = MessageUpload(phase: .sending)
            if queued.shared != nil || queued.place != nil {
                var details = ChatMessageDetails()
                details.shared = queued.shared
                details.place = queued.place
                message.details = details
            }
            return message
        }
    }

    /// Joins the chats this device was added to, marks the ones it still waits for
    /// (`LiveChat.enrolling`, groups also `group.pending`) and sends what waited. About every
    /// 20 s from the chat list refresh; a device in every chat makes no request.
    func enrolPending(_ ids: [String]) async {
        guard isSignedIn || status?.guestOnline == true, !enrolRunning,
              Date().timeIntervalSince(lastEnrolPass) >= 20 else { return }
        enrolRunning = true
        defer { enrolRunning = false }
        lastEnrolPass = Date()
        guard let result = try? await call("chats_enrol", ["ids": .array(ids.map(JSONValue.string))]) else { return }
        let pending = Set(result["pending"].array?.compactMap(\.text) ?? [])
        var changed = false
        for index in chats.indices where ids.contains(chats[index].id) {
            let waiting: Bool? = pending.contains(chats[index].id) ? true : nil
            if chats[index].enrolling != waiting { chats[index].enrolling = waiting; changed = true }
            if chats[index].group != nil, chats[index].group?.pending != waiting {
                chats[index].group?.pending = waiting
                changed = true
            }
        }
        if changed { onChange?() }
        for chatId in queuedSends.keys where !pending.contains(chatId) {
            await sendQueued(in: chatId)
        }
    }

    /// Sends the texts that waited, in order; one that fails again stays for the next pass.
    func sendQueued(in chatId: String) async {
        while let next = queuedSends[chatId]?.first {
            var args: JSONValue = ["id": .string(chatId), "text": .string(next.text),
                                   "reply_to": next.replyTo.map(JSONValue.string) ?? .null,
                                   "link_preview": next.linkPreview?.wire ?? .null,
                                   "message_id": next.messageId.map(JSONValue.string) ?? .null]
            if !next.mentions.isEmpty, case .object(var object) = args {
                object["mentions"] = .array(next.mentions.map(\.wire))
                args = .object(object)
            }
            if let shared = next.shared { args["shared"] = shared.wire }
            if let place = next.place { args["place"] = place.wire }
            do { try await dispatchSend(next.id, args) } catch {
                if queuedSends[chatId]?.contains(where: { $0.id == next.id }) == true { return }
                continue
            }
            queuedSends[chatId]?.removeAll { $0.id == next.id }
            if queuedSends[chatId]?.isEmpty == true { queuedSends[chatId] = nil }
        }
        if let index = chats.firstIndex(where: { $0.id == chatId }) { chats[index].waitingSince = nil }
        if phase == .signedIn { reminders[chatId] = nil }
        if notice == Self.enrolmentWaitNotice { notice = nil }
        try? await readChat(chatId)
        onChange?()
    }

    /// Devices were just added: check every chat again in about a minute (not 10), so a new
    /// device that published more key packages meanwhile is added to the rest soon.
    func recheckChatsSoon(_ ids: [String]) {
        let soon = Date().addingTimeInterval(-540)
        for id in ids { chatMaintenance[id] = min(chatMaintenance[id] ?? soon, soon) }
    }

    /// After approving a new device (a watch, a phone): it joins and publishes its key packages
    /// within seconds, so this device checks every chat a few times right away instead of at the
    /// next 10-minute pass.
    func maintainAfterPairing() {
        Task { [weak self] in
            for delay in [10, 30, 60, 120, 300] {
                try? await Task.sleep(for: .seconds(delay))
                guard let self else { return }
                self.chatMaintenance = [:]
                _ = try? await self.refreshChats()
            }
        }
    }
}
