// Photos and videos in chats (docs/specs/chat-media.md): sending (prepared on this device with
// the post pipeline, a pending bubble with progress and Retry), the decrypted sizes for bubbles and
// the viewer (cached in memory; expired media reported), and saving or sharing the full file.
//
// Web counterparts: frontend/src/lib/pages/ChatsPage.tsx (sendFiles, upload), frontend/src/lib/
// chat-media.ts (prepareChatMedia, chatMediaUrl, downloadChatMedia, shareChatMedia)
import CoreGraphics
import Foundation
import ImageIO
import Observation
import SocialHubKit
import UniformTypeIdentifiers
import os

/// Send failures (error codes only, never content) for Console and sysdiagnose.
private let chatSendLog = Logger(subsystem: "dev.socialhub.app", category: "chat-send")

/// The sizes decrypted so far (memory only) and media that expired on the server.
@MainActor
@Observable
final class ChatMediaCache {
    static let shared = ChatMediaCache()
    var data: [String: Data] = [:]
    var expired: Set<String> = []
    var failed: Set<String> = []
    /// Prepared items of the sender's own messages still sending (Retry), by pending message id.
    var sending: [String: (chatId: String, text: String, items: [(PreparedPostMedia, blur: String?, filename: String?)],
                           attachments: [ChatFileUpload], expiry: ChatMediaPolicy?, replyTo: String?)] = [:]
    func forget(_ chat: String, _ message: String) {
        let prefix = "\(chat)/\(message)/"
        data = data.filter { !$0.key.hasPrefix(prefix) }
        expired = expired.filter { !$0.hasPrefix(prefix) }
        failed = failed.filter { !$0.hasPrefix(prefix) }
    }
    /// Drops the decrypted sizes of messages no longer in their chat (cleared for everyone on
    /// another device, expired, deleted; web `pruneChatMedia`).
    func prune(_ conversations: [Conversation]) {
        let kept = Set(conversations.flatMap { chat in chat.messages.map { "\(chat.id)/\($0.id)" } })
        // Chats still sending keep everything: their new message may not be listed yet.
        let busy = Set(sending.values.map(\.chatId))
        let stale = { (key: String) in
            let parts = key.split(separator: "/")
            return !busy.contains(String(parts.first ?? "")) && !kept.contains(parts.prefix(2).joined(separator: "/"))
        }
        if data.keys.contains(where: stale) { data = data.filter { !stale($0.key) } }
        if expired.contains(where: stale) { expired = expired.filter { !stale($0) } }
    }
    static func key(_ chat: String, _ message: String, _ index: Int, _ part: ChatMediaLogic.Part) -> String {
        "\(chat)/\(message)/\(index)/\(part.rawValue)"
    }
}

enum ChatMediaImaging {
    /// A ≈20 px JPEG of the thumb as a data URL: the bubble's blurred placeholder (≈1 KB).
    static func blur(_ thumb: Data) -> String? {
        guard let source = CGImageSourceCreateWithData(thumb as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 20,
              ] as CFDictionary) else { return nil }
        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.6] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return "data:image/jpeg;base64," + (out as Data).base64EncodedString()
    }

    /// The bytes of a `data:` URL (the blurred preview).
    static func data(_ dataURL: String?) -> Data? {
        guard let dataURL, let comma = dataURL.firstIndex(of: ",") else { return nil }
        return Data(base64Encoded: String(dataURL[dataURL.index(after: comma)...]))
    }
}

/// A photo or video prepared in the composer as soon as it is chosen (web `prepareMedia`).
struct PreparedChatItem: @unchecked Sendable {
    var prepared: PreparedPostMedia
    var blur: String?
    var filename: String?
    /// The square tile's picture (the thumb size).
    var thumb: URL
}

extension AppModel {
    /// Prepares one chosen photo or video right away, with progress 0…1 (the composer's tiles).
    func prepareChatItem(_ source: PostAttachSource, progress: @escaping @MainActor @Sendable (Double) -> Void) async throws -> PreparedChatItem {
        let files = chatMediaDrafts
        let id = UUID().uuidString
        let prepared = try await Task.detached {
            try await PostComposerModel.process(source, id: id, files: files) { share in Task { @MainActor in progress(share) } }
        }.value
        let blur = (try? files.data(prepared, .thumb)).flatMap(ChatMediaImaging.blur)
        let name = ChatMediaLogic.sendName(nil, kind: prepared.kind == .video ? .video : .image, fileExtension: prepared.fileExtension)
        return PreparedChatItem(prepared: prepared, blur: blur, filename: name, thumb: files.url(prepared, .thumb))
    }
    /// A tile removed before sending: its prepared files go.
    func discardChatItem(_ item: PreparedChatItem) { chatMediaDrafts.remove(item.prepared.id) }

    /// Where chat photos and videos are prepared, and where the demo keeps sent ones.
    var chatMediaDrafts: PostDraftFiles {
        PostDraftFiles(directory: postDraft.directory.deletingLastPathComponent().appendingPathComponent("ChatMediaDrafts", isDirectory: true))
    }
    var chatMediaFolder: URL {
        postDraft.directory.deletingLastPathComponent().appendingPathComponent("ChatMedia", isDirectory: true)
    }

    private func patchMessage(_ chatId: String, _ messageId: String, _ change: (inout Message) -> Void) {
        guard let c = state.conversations.firstIndex(where: { $0.id == chatId }),
              let m = state.conversations[c].messages.firstIndex(where: { $0.id == messageId }) else { return }
        change(&state.conversations[c].messages[m])
    }
    private func removeMessage(_ chatId: String, _ messageId: String) {
        guard let c = state.conversations.firstIndex(where: { $0.id == chatId }) else { return }
        state.conversations[c].messages.removeAll { $0.id == messageId }
    }

    /// Photos and videos as one message: a bubble at once, prepared on this device, then (accounts)
    /// uploaded with progress, or (the demo) kept on this device.
    func sendChatMedia(_ text: String, sources: [PostAttachSource], prepared ready: [PreparedChatItem]? = nil,
                       attachments: [ChatFileUpload] = [], expiry: ChatMediaPolicy? = nil, replyTo: String? = nil, in chatId: String) {
        guard let c = state.conversations.firstIndex(where: { $0.id == chatId }), !sources.isEmpty || !attachments.isEmpty else { return }
        if guest.isLive, guest.live?.isSignedIn != true {
            notify(CoreErrors.message(CoreError.accountRequired))
            return
        }
        let now = Date()
        let pendingId = "sending-\(UUID().uuidString)"
        let files = chatMediaDrafts
        // Prepared in the composer already: the real shapes and thumbnails at once (no jump).
        let early = ready?.count == sources.count ? ready : nil
        // Voice messages and files: this device's copy plays and opens at once.
        let attached = attachments.map { item -> ChatMedia in
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("sending-\(UUID().uuidString)-\(ChatFilesLogic.cleanName(item.filename))")
            try? item.data.write(to: url)
            var entry = ChatMedia(kind: item.kind == .audio ? .audio : .file, width: 1, height: 1, duration: item.duration,
                                  filename: item.filename, mime: item.mime, local: ["full": url.path])
            entry.waveform = item.waveform
            entry.size = item.data.count
            return entry
        }
        let placeholders = (early.map { $0.map { ChatMediaLogic.item($0.prepared, files: files, blur: $0.blur, filename: $0.filename) } }
            ?? sources.map { ChatMedia(kind: $0.isVideo ? .video : .image, width: 1, height: 1) }) + attached
        var pending = Message(id: pendingId, authorId: "me", text: text, time: ChatMessages.clock(now), sentAt: now,
                              media: placeholders, upload: MessageUpload(phase: early == nil ? .preparing : .uploading))
        var details = ChatMessageDetails()
        details.replyTo = replyTo
        details.expiry = expiry.map { ChatMediaExpiry(policy: $0, status: .sent) }
        details.sequence = Int(now.timeIntervalSince1970 * 1000)
        pending.details = details
        state.conversations[c].messages.append(pending)
        Task { @MainActor in
            // Voice messages: the transcript made on this device since Stop goes inside the same
            // message. Waits at most until 10 s after Stop, never for a model that isn't ready
            // (SenderTranscriptRule; docs/specs/voice-transcription.md "C").
            let outgoing = await TranscriptStore.shared.withSenderTranscripts(attachments)
            var shownItems = attached
            for (offset, item) in outgoing.enumerated() where shownItems.indices.contains(offset) {
                shownItems[offset].transcript = item.transcript
            }
            if outgoing.contains(where: { $0.transcript != nil }) {
                let shown = shownItems
                patchMessage(chatId, pendingId) { message in
                    guard var media = message.media else { return }
                    let start = media.count - shown.count
                    for (offset, item) in shown.enumerated() where media.indices.contains(start + offset) {
                        media[start + offset].transcript = item.transcript
                    }
                    message.media = media
                }
            }
            var items: [(PreparedPostMedia, blur: String?, filename: String?)] = []
            do {
                if let early { items = early.map { ($0.prepared, $0.blur, $0.filename) } }
                for source in early == nil ? sources : [] {
                    let id = UUID().uuidString
                    let prepared = try await Task.detached { try await PostComposerModel.process(source, id: id, files: files) { _ in } }.value
                    let blur = (try? files.data(prepared, .thumb)).flatMap(ChatMediaImaging.blur)
                    let name = ChatMediaLogic.sendName(nil, kind: prepared.kind == .video ? .video : .image, fileExtension: prepared.fileExtension)
                    items.append((prepared, blur, name))
                }
            } catch {
                removeMessage(chatId, pendingId)
                notify((error as? LocalizedError)?.errorDescription ?? "These photos or videos couldn’t be prepared.")
                return
            }
            guard let live = guest.live else {
                // The demo: kept on this device.
                removeMessage(chatId, pendingId)
                _ = try? state.sendDemoMedia(items, attachments: outgoing, files: files, caption: text, to: chatId, folder: chatMediaFolder)
                if let chat = state.conversations.firstIndex(where: { $0.id == chatId }),
                   let index = state.conversations[chat].messages.indices.last {
                    state.conversations[chat].messages[index].details = details
                }
                for item in items { files.remove(item.0.id) }
                return
            }
            let local = items.map { ChatMediaLogic.item($0.0, files: files, blur: $0.blur, filename: $0.filename) } + shownItems
            patchMessage(chatId, pendingId) { $0.media = local; $0.upload = MessageUpload(phase: .uploading) }
            ChatMediaCache.shared.sending[pendingId] = (chatId, text, items, outgoing, expiry, replyTo)
            await uploadChatMedia(pendingId, live: live)
        }
    }

    /// Voice messages, photos and files that failed because this device wasn't in the chat yet
    /// (`device_enrollment_pending`) go out by themselves once it has been added.
    func retryAfterEnrollment(in chatId: String) {
        guard let chat = state.conversations.first(where: { $0.id == chatId }) else { return }
        for message in chat.messages where message.upload?.phase == .failed
            && CoreError(message.upload?.error ?? "").code == "device_enrollment_pending" {
            Task { await uploadChatMedia(message.id) }
        }
    }

    /// Upload (or resume) a pending media message and send it; Retry calls this again.
    func uploadChatMedia(_ pendingId: String, live: LiveSession? = nil) async {
        guard let live = live ?? guest.live, let job = ChatMediaCache.shared.sending[pendingId] else { return }
        patchMessage(job.chatId, pendingId) { $0.upload = MessageUpload(phase: .uploading) }
        do {
            let id = try await live.sendMedia(job.chatId, text: job.text, items: job.items, files: chatMediaDrafts,
                                              attachments: job.attachments, expiry: job.expiry, replyTo: job.replyTo) { [weak self] done, total in
                self?.patchMessage(job.chatId, pendingId) {
                    $0.upload = MessageUpload(phase: total > 0 && done >= total ? .sending : .uploading, done: done, total: total)
                }
            }
            // Keep showing this device's copies for the sent message (no second decrypt).
            for (index, item) in job.items.enumerated() {
                for part in job.expiry == nil ? [ChatMediaLogic.Part.thumb, .feed, .poster] : [] {
                    let piece: PreparedPart = part == .thumb ? .thumb : part == .full ? .full : part == .poster && item.0.hasPoster ? .poster : .feed
                    let file = chatMediaDrafts.exists(item.0, piece) ? piece : .thumb
                    if let data = try? chatMediaDrafts.data(item.0, file) {
                        ChatMediaCache.shared.data[ChatMediaCache.key(job.chatId, id, index, part)] = data
                    }
                }
                chatMediaDrafts.remove(item.0.id)
            }
            // Voice messages and files: keep this device's bytes for the sent message.
            for (offset, item) in job.attachments.enumerated() {
                ChatMediaCache.shared.data[ChatMediaCache.key(job.chatId, id, job.items.count + offset, .full)] = item.data
            }
            ChatMediaCache.shared.sending[pendingId] = nil
            removeMessage(job.chatId, pendingId)
            mirrorLive()
        } catch {
            // Keep the reason (shown under "Not sent · Retry") and log it for device diagnostics.
            let raw = (error as? CoreError)?.raw ?? String(describing: error)
            chatSendLog.error("chat media send failed: \(raw, privacy: .public)")
            patchMessage(job.chatId, pendingId) { $0.upload = MessageUpload(phase: .failed, error: raw) }
            notify(CoreErrors.message(error, fallback: "The message couldn’t be sent. Try again."))
        }
    }

    /// One size of a chat photo or video: this device's file, the demo folder, or the core
    /// (decrypted, cached in memory). Throws when expired (`410`).
    func chatMediaData(_ chat: Conversation, _ message: Message, index: Int, part: ChatMediaLogic.Part) async throws -> Data {
        if let expiry = message.details?.expiry, message.upload == nil {
            guard expiry.status == .opened, !expiry.expired(at: Date()) else { throw CoreError("410: expired") }
        }
        guard let item = message.media?[safe: index] else { throw CoreError("404: media_not_found") }
        if let url = ChatMediaLogic.localURL(item, part, storedIn: chatMediaFolder) {
            return try await Task.detached { try Data(contentsOf: url) }.value
        }
        let key = ChatMediaCache.key(chat.id, message.id, index, part)
        if let data = ChatMediaCache.shared.data[key] { return data }
        guard let live = guest.live else { throw CoreError("404: media_not_found") }
        do {
            let data = try await live.chatMedia(chat.id, message: message.id, index: index, part: part)
            if message.details?.expiry == nil { ChatMediaCache.shared.data[key] = data }
            ChatMediaCache.shared.failed.remove(key)
            return data
        } catch {
            if ChatMediaLogic.isExpired(error) { ChatMediaCache.shared.expired.insert(key) } else { ChatMediaCache.shared.failed.insert(key) }
            throw error
        }
    }

    /// The full file in a temporary folder with its sensible name (the share sheet: Save Image /
    /// Save Video to Photos, Save to Files, AirDrop …).
    func chatMediaExport(_ chat: Conversation, _ message: Message, index: Int) async throws -> URL {
        guard message.details?.expiry == nil else { throw CoreError("media_export_unavailable") }
        let data: Data
        if let live = guest.live, message.upload == nil {
            data = try await live.chatMedia(chat.id, message: message.id, index: index, part: .full)
        } else {
            data = try await chatMediaData(chat, message, index: index, part: .full)
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ChatMediaExport-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(ChatMediaLogic.filename(message, index: index))
        try data.write(to: url)
        return url
    }
}
