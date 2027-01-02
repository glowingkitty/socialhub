// Photos and videos in chats (docs/specs/chat-media.md): sending (prepared on this device with
// the post pipeline, a pending bubble with progress and Retry), the decrypted sizes for bubbles and
// the viewer, and saving or sharing the full file. Sizes are read from this device's media store
// first (ChatMediaStore.swift, docs/specs/media-sync.md), then memory, then the core; what the
// core decrypts is kept in the store. The sender's prepared sizes move into the store after
// sending (they were deleted before, so every relaunch downloaded again until the server's copy
// expired: the grey "Expired" photo of 6 Dec 2026).
//
// Web counterparts: frontend/src/lib/pages/ChatsPage.tsx (sendFiles, upload), frontend/src/lib/
// chat-media.ts (prepareChatMedia, chatMediaUrl, downloadChatMedia, shareChatMedia),
// frontend/src/lib/media-store.ts
import CoreGraphics
import Foundation
import ImageIO
import Observation
import SocialHubKit
import UniformTypeIdentifiers
import os

/// Send failures (error codes only, never content) for Console and sysdiagnose.
private let chatSendLog = Logger(subsystem: "dev.socialhub.app", category: "chat-send")

/// Small sizes decrypted in this launch (memory; the store keeps them across launches), view-once
/// and timed media that expired, and the media sync states per item (`chat/message/index`).
@MainActor
@Observable
final class ChatMediaCache {
    static let shared = ChatMediaCache()
    private(set) var data: [String: Data] = [:]
    @ObservationIgnored private var recentParts: [String] = []

    func store(_ bytes: Data, key: String) {
        let budget = 24 * 1024 * 1024
        guard bytes.count <= budget else { return }
        data[key] = bytes
        recentParts.removeAll { $0 == key || data[$0] == nil }
        recentParts.append(key)
        var used = data.values.reduce(0) { $0 + $1.count }
        while used > budget || recentParts.count > 128 {
            used -= data.removeValue(forKey: recentParts.removeFirst())?.count ?? 0
        }
    }
    var expired: Set<String> = []
    var failed: Set<String> = []
    /// Not on this device and the server copy is gone: "Not available on this device".
    var unavailable: Set<String> = []
    /// Asked the account's other devices: "Requested · waiting for your other device".
    var requested: Set<String> = []
    /// Unknown senders' items the person chose to download ("Tap to download").
    var tapped: Set<String> = []
    /// Bumped per item when it arrived, was requested or was deleted here: its views reload.
    var revisions: [String: Int] = [:]

    func bump(_ item: String) { revisions[item, default: 0] += 1 }
    /// Signed out or deleted: nothing of the account's media stays in memory.
    func forgetAll() {
        ChatThumbnails.shared.clear()
        recentParts = []
        data = [:]; expired = []; failed = []; unavailable = []; requested = []; tapped = []
        revisions = revisions.mapValues { $0 + 1 }
        for task in uploadTasks.values { task.cancel() }
        uploadTasks = [:]
        sending = [:]
    }
    /// Every needed size is in the store now (downloaded, refilled, or the demo's answer).
    func arrive(_ item: String) {
        unavailable.remove(item)
        requested.remove(item)
        failed = failed.filter { !$0.hasPrefix(item + "/") }
        bump(item)
    }
    /// Deleted on this device (Storage & data).
    func removed(_ item: String) {
        ChatThumbnails.shared.clear()
        data = data.filter { !$0.key.hasPrefix(item + "/") }
        unavailable.insert(item)
        bump(item)
    }
    /// Prepared items of the sender's own messages still sending (Retry), by pending message id.
    var sending: [String: (chatId: String, text: String, items: [(PreparedPostMedia, blur: String?, filename: String?)],
                           attachments: [ChatFileUpload], localAttachments: [ChatMedia], expiry: ChatMediaPolicy?, replyTo: String?, submitted: Bool)] = [:]
    var uploadTasks: [String: Task<Void, Never>] = [:]
    func forget(_ chat: String, _ message: String) {
        let prefix = "\(chat)/\(message)/"
        ChatThumbnails.shared.clear()
        data = data.filter { !$0.key.hasPrefix(prefix) }
        expired = expired.filter { !$0.hasPrefix(prefix) }
        failed = failed.filter { !$0.hasPrefix(prefix) }
    }
    /// Drops the decrypted sizes of messages no longer in their chat (cleared for everyone on
    /// another device, expired, deleted; web `pruneChatMedia`).
    func prune(_ conversations: [Conversation]) {
        guard !data.isEmpty || !expired.isEmpty else { return }
        let kept = Set(conversations.flatMap { chat in chat.messages.map { "\(chat.id)/\($0.id)" } })
        // Chats still sending keep everything: their new message may not be listed yet.
        let busy = Set(sending.values.map(\.chatId))
        let stale = { (key: String) in
            let parts = key.split(separator: "/")
            return !busy.contains(String(parts.first ?? "")) && !kept.contains(parts.prefix(2).joined(separator: "/"))
        }
        if data.keys.contains(where: stale) { ChatThumbnails.shared.clear(); data = data.filter { !stale($0.key) } }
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
    /// Guests send files only where the plans allow it.
    var filesLocked: Bool { guest.active && guest.live?.canAttachFiles != true }

    /// Prepares one chosen photo or video right away, with progress 0…1 (the composer's tiles).
    func prepareChatItem(_ source: PostAttachSource, progress: @escaping @MainActor @Sendable (Double) -> Void) async throws -> PreparedChatItem {
        let files = chatMediaDrafts
        let id = UUID().uuidString
        let prepared = try await Task.detached {
            try await PostComposerModel.process(source, id: id, files: files) { share in Task { @MainActor in progress(share) } }
        }.value
        let blur = (try? files.data(prepared, .thumb)).flatMap(ChatMediaImaging.blur)
        let name = ChatMediaLogic.sendName(source.filename, kind: prepared.kind == .video ? .video : .image, fileExtension: prepared.fileExtension)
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
        state.conversations[c].messages.removeAll { $0.id == messageId && $0.isUnsent }
    }

    /// Photos and videos as one message: a bubble at once, prepared on this device, then (accounts)
    /// uploaded with progress, or (the demo) kept on this device.
    func sendChatMedia(_ text: String, sources: [PostAttachSource], prepared ready: [PreparedChatItem]? = nil,
                       attachments: [ChatFileUpload] = [], expiry: ChatMediaPolicy? = nil, replyTo: String? = nil, in chatId: String) {
        guard let c = state.conversations.firstIndex(where: { $0.id == chatId }), !sources.isEmpty || !attachments.isEmpty else { return }
        if filesLocked {
            guest.signupForChatFiles()
            return
        }
        let now = Date()
        let pendingId = LiveSession.newMessageId()
        let files = chatMediaDrafts
        // Prepared in the composer already: the real shapes and thumbnails at once (no jump).
        let early = ready?.count == sources.count ? ready : nil
        // Voice messages and files: this device's copy plays and opens at once.
        let attached = attachments.map { item -> ChatMedia in
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("sending-\(UUID().uuidString)-\(ChatFilesLogic.cleanName(item.filename))")
            try? PrivateTemporaryFiles.write(item.data, to: url)
            var entry = ChatMedia(kind: item.kind == .audio ? .audio : .file, width: 1, height: 1, duration: item.duration,
                                  filename: item.filename, mime: item.mime, local: ["full": url.path])
            entry.waveform = item.waveform
            if item.pausesRemoved { entry.pausesRemoved = true }
            entry.size = item.data.count
            entry.pages = item.pages
            entry.summary = item.summary
            if let thumbnail = item.thumbnail {
                let thumbURL = url.appendingPathExtension("preview.jpg")
                if (try? PrivateTemporaryFiles.write(thumbnail, to: thumbURL)) != nil {
                    entry.local?["thumb"] = thumbURL.path
                    entry.thumbnail = true
                }
            }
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
        animateOutgoingMessage(pendingId)
        state.conversations[c].messages.append(pending)
        Task { @MainActor in
            defer {
                if ChatMediaCache.shared.sending[pendingId] == nil {
                    removeTemporaryAttachments(attached)
                }
            }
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
                    let name = ChatMediaLogic.sendName(source.filename, kind: prepared.kind == .video ? .video : .image, fileExtension: prepared.fileExtension)
                    items.append((prepared, blur, name))
                }
                items = try await fitToPlan(items, attachments: outgoing, files: files)
            } catch {
                for item in items { files.remove(item.0.id) }
                guard conversation(chatId)?.messages.contains(where: { $0.id == pendingId }) == true else { return }
                removeMessage(chatId, pendingId)
                if error is FileNotSent {
                    // Not sent after all: what they wrote with it comes back.
                    if !text.isEmpty, (chatDrafts[chatId] ?? "").isEmpty { chatDrafts[chatId] = text }
                    return
                }
                notify((error as? LocalizedError)?.errorDescription ?? L10n.Chats.mediaPrepareError)
                return
            }
            guard conversation(chatId)?.messages.contains(where: { $0.id == pendingId }) == true else {
                for item in items { files.remove(item.0.id) }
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
            ChatMediaCache.shared.sending[pendingId] = (chatId, text, items, outgoing, attached, expiry, replyTo, false)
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
        let cache = ChatMediaCache.shared
        guard cache.uploadTasks[pendingId] == nil, let live = live ?? guest.live,
              cache.sending[pendingId] != nil else { return }
        let task = Task { @MainActor in await deliverChatMedia(pendingId, live: live) }
        cache.uploadTasks[pendingId] = task
        await task.value
        cache.uploadTasks[pendingId] = nil
    }

    private func deliverChatMedia(_ pendingId: String, live: LiveSession) async {
        guard let job = ChatMediaCache.shared.sending[pendingId] else { return }
        patchMessage(job.chatId, pendingId) { $0.upload = MessageUpload(phase: .uploading) }
        do {
            let id = try await live.sendMedia(job.chatId, text: job.text, items: job.items, files: chatMediaDrafts,
                                              attachments: job.attachments, expiry: job.expiry, replyTo: job.replyTo,
                                              messageId: pendingId, onSubmit: {
                ChatMediaCache.shared.sending[pendingId]?.submitted = true
            }) { [weak self] done, total in
                self?.patchMessage(job.chatId, pendingId) {
                    $0.upload = MessageUpload(phase: total > 0 && done >= total ? .sending : .uploading, done: done, total: total)
                }
            }
            try Task.checkCancellation()
            // The sender keeps its original (docs/specs/media-sync.md): the prepared sizes and the
            // voice/file bytes move into this device's media store under the real message id,
            // then they are acknowledged. View-once and timed media are never kept.
            await keepSentMedia(job.chatId, message: id, items: job.items.map(\.0), attachments: job.attachments,
                                keep: job.expiry == nil)
            removeTemporaryAttachments(job.localAttachments)
            ChatMediaCache.shared.sending[pendingId] = nil
            removeMessage(job.chatId, pendingId)
            mirrorLive()
        } catch {
            guard !Task.isCancelled else { return }
            // Keep the reason (shown under "Not sent · Retry") and log it for device diagnostics.
            let raw = (error as? CoreError)?.raw ?? String(describing: error)
            chatSendLog.error("chat media send failed: \(raw, privacy: .public)") // i18n-ignore: OSLog diagnostic
            patchMessage(job.chatId, pendingId) { $0.upload = MessageUpload(phase: .failed, error: raw) }
            notify(CoreErrors.message(error, fallback: L10n.Chats.sendError))
        }
    }

    private func removeTemporaryAttachments(_ media: [ChatMedia]) {
        for item in media where item.kind == .audio || item.kind == .file {
            for file in item.local?.values ?? [:].values { try? FileManager.default.removeItem(atPath: file) }
        }
    }

    func cancelPendingMessage(_ message: Message, in chatId: String) async throws {
        let cache = ChatMediaCache.shared
        cache.uploadTasks[message.id]?.cancel()
        let job = cache.sending.removeValue(forKey: message.id)
        removeTemporaryAttachments(job?.localAttachments ?? message.media ?? [])
        removeMessage(chatId, message.id)
        if let job {
            let ids = job.items.map { $0.0.id }
            guest.live?.discardChatDrafts(ids, in: chatId, submitted: job.submitted)
            for id in ids { chatMediaDrafts.remove(id) }
        }
        if let live = guest.live, try await live.cancelSend(message.id, in: chatId) == false {
            try await live.messageAction(.hide([message.id]), in: chatId)
        }
        mirrorLive()
    }

    /// One size of a chat photo, video, voice message or file: this device's pending file or the
    /// demo folder, the media store, memory, or the core (decrypted, then kept in the store).
    /// Throws `tap_to_download` for an unknown sender's media nobody tapped yet, and the core's
    /// error (`410`/`404`: not available any more) when the server copy is gone.
    func chatMediaData(_ chat: Conversation, _ message: Message, index: Int, part: ChatMediaLogic.Part) async throws -> Data {
        if let expiry = message.details?.expiry, message.upload == nil {
            guard expiry.status == .opened, !expiry.expired(at: Date()) else { throw CoreError("410: expired") }
        }
        guard let item = message.media?[safe: index] else { throw CoreError("404: media_not_found") }
        let itemKey = MediaSyncLogic.itemKey(chat: chat.id, message: message.id, index: index)
        // View-once and timed media are never kept; everything else is.
        let keeps = message.details?.expiry == nil && message.upload == nil
        let store = mediaStore
        let stored = keeps ? store.parts(chat.id, message.id, index) : []
        // Unknown senders: nothing is fetched or decoded without a tap (docs/specs/media-sync.md §1).
        if keeps, stored.isEmpty, message.authorId != "me", !mediaKnown(chat), !ChatMediaCache.shared.tapped.contains(itemKey) {
            throw CoreError("tap_to_download")
        }
        if let url = ChatMediaLogic.localURL(item, part, storedIn: chatMediaFolder) {
            return try await Task.detached { try Data(contentsOf: url) }.value
        }
        let key = ChatMediaCache.key(chat.id, message.id, index, part)
        if let data = ChatMediaCache.shared.data[key] { return data }
        if keeps, !stored.isEmpty {
            let kind = item.kind
            if let data = await Task.detached(priority: .userInitiated, operation: {
                store.read(chat.id, message.id, index, part, kind: kind)
            }).value {
                if part != .full { ChatMediaCache.shared.store(data, key: key) }
                return data
            }
        }
        // Deleted on this device: not fetched again until "Request from your other device".
        if keeps, store.isRemoved(itemKey) { throw CoreError("404: removed_on_this_device") }
        // The fixture demo: only its media sync fixtures have a stand-in server.
        guard guest.live != nil || MediaSyncDemo.isDemoMessage(message.id) else { throw CoreError("404: media_not_found") }
        do {
            let data: Data
            if let live = guest.live {
                data = try await live.chatMedia(chat.id, message: message.id, index: index, part: part)
            } else {
                data = try await demoMediaFetch(chat.id, message.id, index, part)
            }
            if keeps {
                if part != .full { ChatMediaCache.shared.store(data, key: key) }
                await storeMediaPart(data, chat: chat.id, message: message.id, index: index, part: part,
                                     kind: item.kind, at: message.sentAt ?? Date(), thumbnail: item.thumbnail == true)
            }
            ChatMediaCache.shared.failed.remove(key)
            return data
        } catch {
            if !keeps, ChatMediaLogic.isExpired(error) {
                ChatMediaCache.shared.expired.insert(key)
            } else if keeps, MediaSyncLogic.isGone(error) {
                ChatMediaCache.shared.unavailable.insert(itemKey)
            } else {
                ChatMediaCache.shared.failed.insert(key)
            }
            throw error
        }
    }

    /// The sender's prepared sizes and attachments into the store (or, for view-once and timed
    /// media, deleted as before), then acknowledged.
    func keepSentMedia(_ chatId: String, message id: String, items: [PreparedPostMedia],
                               attachments: [ChatFileUpload], keep: Bool) async {
        let files = chatMediaDrafts
        let store = mediaStore
        let now = Date()
        let kept = await Task.detached(priority: .utility) { () -> [Int] in
            var complete: [Int] = []
            for (index, prepared) in items.enumerated() {
                defer { files.remove(prepared.id) }
                guard keep else { continue }
                let kind: ChatMedia.Kind = prepared.kind == .video ? .video : .image
                // Copies of the thumb (a missing feed or poster) before the thumb itself moves.
                var pieces: [(ChatMediaLogic.Part, PreparedPart)] = [(.feed, files.exists(prepared, .feed) ? .feed : .thumb)]
                if kind == .video { pieces.append((.poster, prepared.hasPoster ? .poster : .thumb)) }
                pieces += [(.thumb, .thumb), (.full, .full)]
                var ok = true
                for (part, piece) in pieces {
                    do {
                        // Sealed into the chat media; the prepared files go with the draft (`defer` above).
                        // The thumb also stands in for a missing feed or poster.
                        try store.write(try files.data(prepared, piece), chat: chatId, message: id, index: index,
                                        part: part, kind: kind, at: now)
                    } catch {
                        ok = false
                    }
                }
                if ok { complete.append(index) }
            }
            guard keep else { return complete }
            for (offset, item) in attachments.enumerated() {
                let index = items.count + offset
                let kind: ChatMedia.Kind = item.kind == .audio ? .audio : .file
                do {
                    if let thumbnail = item.thumbnail {
                        try store.write(thumbnail, chat: chatId, message: id, index: index, part: .thumb, kind: kind, at: now)
                    }
                    try store.write(item.data, chat: chatId, message: id, index: index, part: .full, kind: kind, at: now)
                    complete.append(index)
                } catch {
                    continue
                }
            }
            return complete
        }.value
        guard !kept.isEmpty else { return }
        mediaSync.storeRevision += 1
        guard let live = guest.live, live.isSignedIn else { return }
        Task { @MainActor [weak self] in
            guard await store.saveDurably() else { return }
            for index in kept {
                // The message must be in the local history first (it is, once the send finished).
                if (try? await live.mediaAck(chat: chatId, message: id, index: index)) != nil {
                    self?.mediaStore.markAcked(MediaSyncLogic.itemKey(chat: chatId, message: id, index: index))
                }
            }
        }
    }

    /// The full file in a temporary folder with its sensible name (the share sheet: Save Image /
    /// Save Video to Photos, Save to Files, AirDrop …).
    func chatMediaExport(_ chat: Conversation, _ message: Message, index: Int) async throws -> URL {
        guard message.details?.expiry == nil else { throw CoreError("media_export_unavailable") }
        let data = try await chatMediaData(chat, message, index: index, part: .full)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ChatMediaExport-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(ChatMediaLogic.filename(message, index: index))
        try PrivateTemporaryFiles.write(data, to: url)
        return url
    }

    /// Removes a `chatMediaExport` copy (its folder) once the view that offered it goes; anything
    /// left is swept at launch and sign-out (PrivateTemporaryFiles).
    nonisolated static func removeChatMediaExport(_ url: URL?) {
        guard let url, url.deletingLastPathComponent().lastPathComponent.hasPrefix("ChatMediaExport-") else { return }
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }
}
