// The app's side of sharing into SocialHub (docs/specs/share-extension.md): keeps the share key
// and the extension's chat list current, finishes the shares the extension handed over (chat
// sends through the normal encrypted send and media upload queue; post and event composers
// prefilled), and shows the same sheet in the app for UI tests (`-SHShareFixture <kind>`).
//
// Web counterpart: frontend/src/lib/share-intake.ts and ShareIncomingSheet.tsx.
import Foundation
import SocialHubKit
import CoreGraphics
import UserNotifications
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// The post composer's start from a share: text (with the link) and media.
struct SharedPostDraft {
    var text: String
    var sources: [PostAttachSource]
}

/// The event composer's start from a shared link. Details come from the page, read on this
/// device (EventPageLookup) after the composer opened.
struct SharedEventDraft: Equatable {
    var link: URL
    var title: String?
    var text: String?
}

/// The sheet shown inside the app (UI tests and shares without a destination).
struct InAppShare: Identifiable {
    let id = UUID()
    var share: IncomingShare
    /// Where the share's files are (nil: none).
    var folder: URL?
    var suggestedChat: String?
}

@MainActor
final class ShareDeliveryRunner {
    static let shared = ShareDeliveryRunner()
    static let retryCategory = "socialhub-share-retry"
    static let retryKind = "share_delivery_failed"
    var running = false
    var deferredRetries: Set<UUID> = []
    var refreshingIdentity = false
    /// Somebody is looking, so a question can be answered.
    static var canAsk: Bool {
        #if os(iOS)
        UIApplication.shared.applicationState == .active
        #else
        NSApplication.shared.isActive
        #endif
    }
    #if os(iOS)
    var sessions: [String: URLSession] = [:]
    #endif
}

extension AppModel {
    // MARK: Share key and chats for the extension

    /// Signed in on this device: the extension may offer these chats (none while app lock is on,
    /// so the share sheet never shows chat names the lock hides).
    func refreshShareTargets() {
        guard !ProcessInfo.processInfo.arguments.contains("-SHUITest"), let live = guest.live,
              live.isSignedIn || live.status?.guestOnline == true, let account = live.status?.accountId,
              let inbox = ShareContainer.inbox(creatingKey: true) else { return }
        if appLock.hidesContent {
            try? inbox.writeAccess(nil)
            try? inbox.writeTransferIdentity(nil)
            try? inbox.writeTargets([])
            return
        }
        let targets = shareTargets
        try? inbox.writeTargets(targets)
        try? inbox.writeAccess(ShareAccess(accountID: account, guest: !live.isSignedIn,
                                           publishingAllowed: PlanStore.shared.status?.publishes,
                                           sendsFiles: live.canAttachFiles))
        if !live.isSignedIn {
            try? inbox.writeTransferIdentity(nil)
            return
        }
        let runner = ShareDeliveryRunner.shared
        guard !runner.refreshingIdentity else { return }
        runner.refreshingIdentity = true
        Task {
            defer { runner.refreshingIdentity = false }
            guard let identity = try? await live.shareUploadIdentity(chats: targets.map(\.id)),
                  live.isSignedIn, live.status?.accountId == account, !appLock.hidesContent,
                  ShareContainer.inbox() != nil else { return }
            try? inbox.writeTransferIdentity(identity)
        }
    }

    /// Sign-out and device wipe: the key, the chat list and every unfinished share.
    func clearShares() {
        ShareContainer.inbox()?.clear()
        if let directory = ShareContainer.directory { try? FileManager.default.removeItem(at: directory) }
        ShareKeychain.delete()
    }

    // MARK: Shares from the extension

    func takePendingShares(retry id: UUID? = nil) {
        Task { await deliverPendingShares(retry: id) }
    }

    /// The app is the single writer for MLS state. Background launches and ordinary foreground
    /// resumes use the same queue, and only the explicit retry action restarts a failed share.
    func deliverPendingShares(retry id: UUID? = nil) async {
        let runner = ShareDeliveryRunner.shared
        if runner.running {
            if let id { runner.deferredRetries.insert(id) }
            return
        }
        guard let inbox = ShareContainer.inbox() else { return }
        runner.running = true
        defer {
            runner.running = false
            if !runner.deferredRetries.isEmpty {
                Task {
                    while let retryID = runner.deferredRetries.popFirst() {
                        await deliverPendingShares(retry: retryID)
                    }
                }
            }
        }
        let expired = inbox.purge()
        if !expired.isEmpty { notify(L10n.ShareIn.expired) }
        guard !inbox.pending().isEmpty, let live = guest.live else { return }
        await live.start()
        guard live.isSignedIn || live.status?.guestOnline == true else { return }
        for pending in inbox.pending() {
            if Task.isCancelled { break }
            if let id, id != pending.id { continue }
            guard let lease = try? inbox.lease(pending.id) else {
                #if os(iOS)
                ShareContainer.requestDelivery()
                #endif
                continue
            }
            defer { lease.release() }
            guard var request = inbox.read(pending.id) else { continue }
            if request.delivery?.needsRetry == true, id == nil { continue }
            if let account = request.delivery?.accountID, account != live.status?.accountId {
                inbox.remove(request.id)
                withdrawShareNotice(request.id)
                continue
            }
            let folder = inbox.folder(request.id)
            if request.delivery == nil {
                // Older extensions handed off unfinished post/event composers.
                let files = loadSharedFiles(request.share, folder: folder, voice: request.destination.voice)
                inbox.remove(request.id)
                withdrawShareNotice(request.id)
                await finishShare(request.share, destination: request.destination, files: files)
                continue
            }
            do {
                try await deliverShare(&request, inbox: inbox, live: live)
                inbox.remove(request.id)
                withdrawShareNotice(request.id)
            } catch is FileNotSent {
                inbox.remove(request.id)
                withdrawShareNotice(request.id)
            } catch is CancellationError {
                ShareContainer.requestDelivery()
                break
            } catch {
                guard (live.isSignedIn || live.status?.guestOnline == true), inbox.read(request.id) != nil else { break }
                request.delivery?.needsRetry = true
                try? inbox.write(request)
                await notifyShareFailure(request.id)
            }
        }
    }

    private func notifyShareFailure(_ id: UUID) async {
        let content = UNMutableNotificationContent()
        content.title = L10n.ShareIn.title
        content.body = L10n.ShareIn.deliveryFailed
        content.categoryIdentifier = ShareDeliveryRunner.retryCategory
        content.userInfo = ["kind": ShareDeliveryRunner.retryKind, "message_id": id.uuidString.lowercased()]
        try? await UNUserNotificationCenter.current().add(
            UNNotificationRequest(identifier: "share-\(id.uuidString.lowercased())", content: content, trigger: nil)
        )
    }

    private func deliverShare(_ request: inout ShareRequest, inbox: ShareInbox, live: LiveSession) async throws {
        switch request.destination {
        case let .chat(id, message, _):
            try await deliverToChats(&request, inbox: inbox, live: live, ids: [id], message: message)
        case let .chats(ids, message, _):
            try await deliverToChats(&request, inbox: inbox, live: live, ids: ids, message: message)
        case let .publishPost(text, audience):
            guard live.isSignedIn else { throw CoreError.accountRequired }
            let files = loadSharedFiles(request.share, folder: inbox.folder(request.id))
            defer { removeSharedCopies(files) }
            let sources = postSources(files)
            guard sources.count == request.share.files.count else { throw CocoaError(.fileReadUnknown) }
            try await publishSharedPost(text, audience: audience, sources: sources)
        case let .publishEvent(body, audience):
            guard live.isSignedIn else { throw CoreError.accountRequired }
            let outcome = try await saveEvent(body, audience: audience, invitees: [], media: [], id: nil) { _ in }
            if outcome.blocked { throw CoreError("event_share_blocked") }
        case .post, .event:
            throw CocoaError(.coderInvalidValue)
        }
    }

    private func deliverToChats(_ request: inout ShareRequest, inbox: ShareInbox, live: LiveSession, ids: [String], message: String?) async throws {
        let share = request.share
        let parts = share.chatParts(message: message, hasFiles: !share.files.isEmpty)
        let shareID = request.id
        let folder = inbox.folder(shareID)
        let voiceName = request.destination.voice
        let mediaFiles = chatMediaDrafts
        let staged = request.delivery?.staged ?? [:]
        let preview: ChatLinkPreview?
        if let link = parts.link { preview = await LinkCardBuilder.card(for: link, shared: share.sharedLinkPreview) }
        else { preview = nil }
        var seen = Set<String>()
        var firstFailure: Error?
        var agreed = false
        for id in ids where seen.insert(id).inserted {
            do {
                if !live.isSignedIn {
                    guard live.status?.guestOnline == true else { throw CoreError.accountRequired }
                    if !share.files.isEmpty || voiceName != nil {
                        await live.refreshPlanLimits()
                        guard live.canAttachFiles else { throw CoreError.accountRequired }
                    }
                }
                try Task.checkCancellation()
                if !parts.text.isEmpty || !share.files.isEmpty {
                    try await deliverSharePart("content", to: id, request: &request, inbox: inbox) { messageId in
                        if share.files.isEmpty {
                            try await live.send(parts.text, in: id, messageId: messageId)
                            return
                        }
                        if let prepared = staged[id], prepared.count == share.files.count {
                            do {
                                let sent = try await live.sendStagedShare(id, text: parts.text, files: prepared, directory: folder, messageId: messageId)
                                if !sent.isEmpty {
                                    for (index, file) in share.files.enumerated() {
                                        if inbox.url(of: file, in: shareID) != nil,
                                           let bytes = inbox.fileData(file.path, in: folder) {
                                            await storeMediaPart(bytes, chat: id, message: sent, index: index,
                                                                 part: .full, kind: .file, at: Date(), thumbnail: false)
                                        }
                                    }
                                }
                                return
                            } catch where CoreErrors.code(error) == "media_not_found" {
                                // A server-side transfer may expire before an explicit retry. The
                                // original is still in the queue, so use the same message id.
                            }
                        }
                        let files = loadSharedFiles(share, folder: folder)
                        defer { removeSharedCopies(files) }
                        guard files.count == share.files.count else { throw CocoaError(.fileReadUnknown) }
                        var visual: [(PreparedPostMedia, blur: String?, filename: String?)] = []
                        var documents: [ChatFileUpload] = []
                        defer { visual.forEach { mediaFiles.remove($0.0.id) } }
                        for file in files {
                            if file.file.kind == .image, let bytes = file.data {
                                let item = try await prepareSharedMedia(.photo(bytes), files: mediaFiles)
                                let name = ChatMediaLogic.sendName(file.file.name, kind: .image, fileExtension: item.fileExtension)
                                visual.append((item, nil, name))
                            } else if let url = file.videoURL {
                                let item = try await prepareSharedMedia(.videoFile(url), files: mediaFiles)
                                let name = ChatMediaLogic.sendName(file.file.name, kind: .video, fileExtension: item.fileExtension)
                                visual.append((item, nil, name))
                            } else if let data = file.data {
                                let upload = ChatFileUpload(kind: .file, data: data, filename: ChatFilesLogic.cleanName(file.file.name),
                                                            mime: file.file.mimeType)
                                try ChatFilesLogic.check(upload)
                                documents.append(await DocumentAttachment.prepare(upload))
                            } else { throw CocoaError(.fileReadUnknown) }
                        }
                        // Nobody sees a question in the background: the notice brings them back to it.
                        if let limit = planLimits.fileBytes, !ShareDeliveryRunner.canAsk,
                           visual.contains(where: { $0.0.fileBytes > limit }) || documents.contains(where: { $0.data.count > limit }) {
                            throw CoreError("file_too_large")
                        }
                        visual = try await fitToPlan(visual, attachments: documents, files: mediaFiles, agreed: agreed)
                        agreed = true
                        let sent = try await live.sendMedia(id, text: parts.text, items: visual, files: mediaFiles,
                                                            attachments: documents, messageId: messageId) { _, _ in }
                        if !sent.isEmpty {
                            await keepSentMedia(id, message: sent, items: visual.map(\.0), attachments: documents, keep: true)
                        }
                    }
                }
                if let link = parts.link {
                    try await deliverSharePart("link", to: id, request: &request, inbox: inbox) { messageId in
                        try await live.send(link.absoluteString, in: id, linkPreview: preview, messageId: messageId)
                    }
                }
                if let voiceName {
                    try await deliverSharePart("voice", to: id, request: &request, inbox: inbox) { messageId in
                        guard let upload = loadSharedFiles(IncomingShare(), folder: folder, voice: voiceName).first?.voice else {
                            throw CocoaError(.fileReadUnknown)
                        }
                        _ = try await live.sendMedia(id, text: "", items: [], files: mediaFiles,
                                                     attachments: [upload], messageId: messageId) { _, _ in }
                    }
                }
                donateContactInteraction(chatId: id)
                donateGroupInteraction(chatId: id)
            } catch is CancellationError {
                throw CancellationError()
            } catch let error as FileNotSent {
                throw error
            } catch {
                if firstFailure == nil { firstFailure = error }
            }
        }
        if let firstFailure { throw firstFailure }
    }

    private func deliverSharePart(_ part: String, to recipient: String, request: inout ShareRequest, inbox: ShareInbox,
                                  send: (String) async throws -> Void) async throws {
        guard let entry = request.delivery?.prepare(recipient: recipient, part: part), !entry.sent else { return }
        try inbox.write(request)
        try await send(entry.id)
        guard inbox.read(request.id) != nil else { throw CancellationError() }
        request.delivery?.acknowledge(recipient: recipient, part: part)
        try inbox.write(request)
    }

    private func prepareSharedMedia(_ source: PostAttachSource, files: PostDraftFiles) async throws -> PreparedPostMedia {
        let id = UUID().uuidString
        do {
            return try await Task.detached {
                try await PostComposerModel.process(source, id: id, files: files) { _ in }
            }.value
        } catch {
            files.remove(id)
            throw error
        }
    }

    private func postSources(_ files: [LoadedSharedFile]) -> [PostAttachSource] {
        files.compactMap { item in
            switch item.file.kind {
            case .image: item.data.map { .photo($0) }
            case .video: item.videoURL.map { .videoFile($0) }
            default: item.data.map { .document($0, filename: item.file.name) }
            }
        }
    }

    private func publishSharedPost(_ text: String, audience: String, sources: [PostAttachSource]) async throws {
        let files = postDraft.files
        var media: [PreparedPostMedia] = []
        defer { media.forEach { files.remove($0.id) } }
        for source in sources { media.append(try await prepareSharedMedia(source, files: files)) }
        if guest.live == nil {
            _ = try publishPost(text: text, audience: audience, location: nil, media: media)
        } else {
            let outcome = try await publishLivePost(text: text, audience: audience, location: nil, media: media) { _ in }
            if outcome.blocked || outcome.needsPaidAnswer { throw CoreError("post_share_review_required") }
        }
    }

    private func withdrawShareNotice(_ id: UUID) {
        let identifier = "share-\(id.uuidString.lowercased())"
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier])
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [identifier])
    }

    /// A share's files in memory (photos, documents) or in the app's temporary folder (videos),
    /// read before the shared folder is deleted.
    struct LoadedSharedFile {
        var file: IncomingShareFile
        var data: Data?
        var videoURL: URL?
        /// A voice message recorded in the sheet (sent as a voice message, not as a file).
        var voice: ChatFileUpload?
    }

    /// Files the extension sealed with the share key are opened here (ShareInbox.fileData); the
    /// in-app sheet's UI test fixtures and a share an older build queued are plain.
    func loadSharedFiles(_ share: IncomingShare, folder: URL, voice: String? = nil) -> [LoadedSharedFile] {
        let inbox = ShareContainer.inbox()
        var loaded = loadSharedFileItems(share, folder: folder, inbox: inbox)
        if let voice, !voice.contains("/"), !voice.contains(".."),
           let upload = try? ShareInbox.withReadableFile(inbox, path: voice, in: folder, { try VoiceRecorder.prepare($0, fallback: 0) }) {
            loaded.append(LoadedSharedFile(file: IncomingShareFile(name: voice, kind: .file, mimeType: "audio/mp4",
                                                                   byteCount: upload.data.count, path: voice), voice: upload))
        }
        return loaded
    }

    private func loadSharedFileItems(_ share: IncomingShare, folder: URL, inbox: ShareInbox?) -> [LoadedSharedFile] {
        share.files.compactMap { file in
            guard !file.path.hasPrefix("/"), !file.path.split(separator: "/").contains("..") else { return nil }
            if file.kind == .video {
                // A decrypted copy with complete file protection (`share-` temporary files are
                // removed after sending and swept at launch: PrivateTemporaryFiles).
                let copy = FileManager.default.temporaryDirectory.appendingPathComponent("share-\(UUID().uuidString)-\(ChatFilesLogic.cleanName(file.name))")
                if let inbox {
                    guard (try? inbox.openFile(file.path, in: folder, to: copy)) != nil else { return nil }
                } else {
                    guard (try? FileManager.default.copyItem(at: folder.appendingPathComponent(file.path), to: copy)) != nil else { return nil }
                }
                return LoadedSharedFile(file: file, videoURL: copy)
            }
            guard let data = ShareInbox.fileData(inbox, path: file.path, in: folder) else { return nil }
            return LoadedSharedFile(file: file, data: data)
        }
    }

    /// Removes the decrypted video copies once their send or post is done.
    private func removeSharedCopies(_ files: [LoadedSharedFile]) {
        for url in files.compactMap(\.videoURL) { try? FileManager.default.removeItem(at: url) }
    }

    // MARK: Finishing a share

    func finishShare(_ share: IncomingShare, destination: ShareDestination, files: [LoadedSharedFile]) async {
        switch destination {
        case let .chat(id, message, _):
            await sendShare(share, message: message, files: files.filter { $0.voice == nil },
                            voice: files.lazy.compactMap(\.voice).first, to: id)
        case let .chats(ids, message, _):
            var sent = Set<String>()
            for id in ids where sent.insert(id).inserted {
                await sendShare(share, message: message, files: files.filter { $0.voice == nil },
                                voice: files.lazy.compactMap(\.voice).first, to: id)
            }
        case .post:
            sharedPostDraft = SharedPostDraft(text: share.composedText, sources: postSources(files))
            if section != .posts { select(.posts) }
            pendingAdd = .posts
        case .event:
            guard share.allowsEvent, let link = share.url else { return }
            sharedEventDraft = SharedEventDraft(link: link, title: share.title, text: share.text)
            if section != .events { select(.events) }
            requestAdd(in: .events)
        case let .publishPost(text, audience):
            do { try await publishSharedPost(text, audience: audience, sources: postSources(files)) }
            catch { notify(CoreErrors.message(error)) }
            removeSharedCopies(files)
        case let .publishEvent(body, audience):
            do {
                let outcome = try await saveEvent(body, audience: audience, invitees: [], media: [], id: nil) { _ in }
                if outcome.blocked { notify(ItemCopy.blocked(outcome.reason, project: false)) }
                else { notify(ItemCopy.saved(status: outcome.status, editing: false, project: false)) }
            } catch { notify(ItemCopy.error(error)) }
        }
    }

    private func sendShare(_ share: IncomingShare, message: String?, files: [LoadedSharedFile], voice: ChatFileUpload?,
                           to chatId: String) async {
        if let live = guest.live, !live.isSignedIn { await live.refreshPlanLimits() }
        if filesLocked, !files.isEmpty || voice != nil {
            notify(L10n.Chats.attachLockedGuest)
            return
        }
        guard let chat = state.conversations.first(where: { $0.id == chatId }) else {
            notify(L10n.Common.errorGeneric)
            return
        }
        var sources: [PostAttachSource] = []
        var attachments: [ChatFileUpload] = []
        for item in files {
            switch item.file.kind {
            case .image:
                if let data = item.data { sources.append(.photo(data)) }
            case .video:
                if let url = item.videoURL { sources.append(.videoFile(url)) }
            default:
                guard let data = item.data else { continue }
                guard data.count <= ChatFilesLogic.maxBytes else {
                    notify(L10n.ShareIn.tooLarge(name: item.file.name))
                    continue
                }
                let upload = ChatFileUpload(kind: .file, data: data, filename: ChatFilesLogic.cleanName(item.file.name),
                                            mime: item.file.mimeType)
                attachments.append(await DocumentAttachment.prepare(upload))
            }
        }
        let parts = share.chatParts(message: message, hasFiles: !share.files.isEmpty)
        // Built on this device before anything is sent: the sharing app's title and picture, then
        // the page as this device reads it (LinkPresentation, then the core's reader).
        var preview: ChatLinkPreview?
        if let link = parts.link { preview = await LinkCardBuilder.card(for: link, shared: share.sharedLinkPreview) }
        select(.chats)
        openChat(chatId)
        if sources.isEmpty && attachments.isEmpty {
            if !parts.text.isEmpty { sendChatMessage(parts.text, in: chatId) }
        } else {
            // Photos and videos go first, at most the chat's limit per message; files after them.
            let limit = ChatMediaLogic.maxItems
            sendChatMedia(parts.text, sources: Array(sources.prefix(limit)),
                          attachments: Array(attachments.prefix(max(0, limit - min(sources.count, limit)))), in: chatId)
            donateContactInteraction(chatId: chatId)
            donateGroupInteraction(chatId: chatId)
        }
        if let link = parts.link { sendChatMessage(link.absoluteString, in: chatId, linkPreview: preview) }
        if let voice { sendChatMedia("", sources: [], attachments: [voice], in: chatId) }
        notify(L10n.ShareIn.sentTo(name: chat.title))
    }

    // MARK: In-app sheet

    /// The sheet's chats: every chat this device can send to, most recent message first, with the
    /// picture this device already shows for it (a small JPEG; sealed with the share key in the
    /// App Group for the extension, which has no account database).
    var shareTargets: [ShareTarget] {
        let chats = Dictionary(state.conversations.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return ShareTarget.from(state.conversations).enumerated().map { index, target in
            var target = target
            if index < Self.shareTargetPictures, target.kind != .channel, let chat = chats[target.id] {
                target.avatar = widgetChatPicture(chat)
            }
            return target
        }
    }

    /// Pictures for the most recent chats (older ones still show their generated avatar).
    private static let shareTargetPictures = 300

    func completeInAppShare(_ destination: ShareDestination) {
        guard let current = inAppShare else { return }
        inAppShare = nil
        let files = current.folder.map { loadSharedFiles(current.share, folder: $0, voice: destination.voice) } ?? []
        Task { await finishShare(current.share, destination: destination, files: files) }
    }

    /// UI tests: `-SHShareFixture link|event|photo|text|file` opens the sheet with a synthetic share.
    func openShareFixtureIfRequested() {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-SHShareFixture"), index + 1 < arguments.count else { return }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("share-fixture-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var raw: [RawSharedItem] = []
        var title: String?
        switch arguments[index + 1] {
        case "event":
            raw = [.url(URL(string: "https://lu.ma/socialhub-sample-meetup")!)] // i18n-ignore: fixture link
            title = "Sample meetup" // i18n-ignore: fixture title
        case "photo":
            if let data = ShareFixtures.photo(), (try? data.write(to: folder.appendingPathComponent("0-sample.png"))) != nil {
                raw = [.file(name: "sample.png", typeIdentifiers: ["public.png"], byteCount: data.count, path: "0-sample.png"),
                       .text("Shared photo")] // i18n-ignore: fixture text
            }
        case "text":
            raw = [.text("A thought worth sharing")] // i18n-ignore: fixture text
        case "pdf":
            let name = "Workshop plan.pdf" // i18n-ignore: synthetic share fixture
            let path = "0-Workshop plan.pdf" // i18n-ignore: synthetic share fixture
            let url = folder.appendingPathComponent(path)
            var bounds = CGRect(x: 0, y: 0, width: 360, height: 480)
            if let context = CGContext(url as CFURL, mediaBox: &bounds, nil) {
                for width in [260.0, 170.0] {
                    context.beginPDFPage(nil)
                    context.setFillColor(red: 0.14, green: 0.30, blue: 0.54, alpha: 1)
                    context.fill(CGRect(x: 32, y: 330, width: width, height: 60))
                    context.endPDFPage()
                }
                context.closePDF()
                let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                raw = [.url(URL(string: "https://example.org/workshop.pdf")!),
                       .file(name: name, typeIdentifiers: ["com.adobe.pdf"], byteCount: bytes, path: path)]
            }
        case "file":
            let data = Data("Sample notes".utf8) // i18n-ignore: fixture file
            if (try? data.write(to: folder.appendingPathComponent("0-notes.txt"))) != nil {
                raw = [.file(name: "notes.txt", typeIdentifiers: ["public.plain-text"], byteCount: data.count, path: "0-notes.txt")]
            }
        default:
            raw = [.url(URL(string: "https://example.org/article")!)] // i18n-ignore: fixture link
            title = "An article worth reading" // i18n-ignore: fixture title
        }
        inAppShare = InAppShare(share: ShareIntake.parse(raw, title: title), folder: folder)
    }
}

enum ShareFixtures {
    /// A small generated picture (no external media).
    static func photo() -> Data? {
        #if canImport(UIKit)
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 320, height: 240))
        return renderer.pngData { context in
            UIColor(red: 0.85, green: 0.45, blue: 0.3, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 320, height: 240))
            UIColor.white.setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 110, y: 70, width: 100, height: 100))
        }
        #else
        let image = NSImage(size: NSSize(width: 320, height: 240), flipped: false) { rect in
            NSColor(red: 0.85, green: 0.45, blue: 0.3, alpha: 1).setFill()
            rect.fill()
            NSColor.white.setFill()
            NSBezierPath(ovalIn: NSRect(x: 110, y: 70, width: 100, height: 100)).fill()
            return true
        }
        guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) else { return nil }
        return bitmap.representation(using: .png, properties: [:])
        #endif
    }
}
