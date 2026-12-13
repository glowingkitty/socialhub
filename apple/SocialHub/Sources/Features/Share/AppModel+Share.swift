// The app's side of sharing into SocialHub (docs/specs/share-extension.md): keeps the share key
// and the extension's chat list current, finishes the shares the extension handed over (chat
// sends through the normal encrypted send and media upload queue; post and event composers
// prefilled), and shows the same sheet in the app for UI tests (`-SHShareFixture <kind>`).
//
// Web counterpart: frontend/src/lib/share-intake.ts and ShareIncomingSheet.tsx.
import Foundation
import SocialHubKit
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

extension AppModel {
    // MARK: Share key and chats for the extension

    /// Signed in on this device: the extension may offer these chats (none while app lock is on,
    /// so the share sheet never shows chat names the lock hides).
    func refreshShareTargets() {
        guard !ProcessInfo.processInfo.arguments.contains("-SHUITest"),
              guest.isLive, guest.live?.isSignedIn == true,
              let inbox = ShareContainer.inbox(creatingKey: true) else { return }
        try? inbox.writeTargets(appLock.settings.enabled ? [] : ShareTarget.from(state.conversations))
    }

    /// Sign-out and device wipe: the key, the chat list and every unfinished share.
    func clearShares() {
        ShareContainer.inbox()?.clear()
        if let directory = ShareContainer.directory { try? FileManager.default.removeItem(at: directory) }
        ShareKeychain.delete()
    }

    // MARK: Shares from the extension

    /// `socialhub://share/<id>` and every return to the app: finishes the waiting shares.
    func takePendingShares() {
        guard let inbox = ShareContainer.inbox() else { return }
        let expired = inbox.purge()
        if !expired.isEmpty { notify(L10n.ShareIn.expired) }
        let pending = inbox.pending()
        guard !pending.isEmpty else { return }
        Task { @MainActor in
            if let live = guest.live {
                await live.start()
                guard live.isSignedIn else {
                    notify(L10n.ShareIn.signedOut)
                    return
                }
            }
            for request in pending {
                guard inbox.read(request.id) != nil else { continue } // taken by an earlier pass
                let files = loadSharedFiles(request.share, folder: inbox.folder(request.id))
                inbox.remove(request.id)
                withdrawShareNotice(request.id)
                await finishShare(request.share, destination: request.destination, files: files)
            }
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
    }

    func loadSharedFiles(_ share: IncomingShare, folder: URL) -> [LoadedSharedFile] {
        share.files.compactMap { file in
            guard !file.path.hasPrefix("/"), !file.path.split(separator: "/").contains("..") else { return nil }
            let url = folder.appendingPathComponent(file.path)
            if file.kind == .video {
                let copy = FileManager.default.temporaryDirectory.appendingPathComponent("share-\(UUID().uuidString)-\(ChatFilesLogic.cleanName(file.name))")
                guard (try? FileManager.default.copyItem(at: url, to: copy)) != nil else { return nil }
                return LoadedSharedFile(file: file, videoURL: copy)
            }
            guard let data = try? Data(contentsOf: url) else { return nil }
            return LoadedSharedFile(file: file, data: data)
        }
    }

    // MARK: Finishing a share

    func finishShare(_ share: IncomingShare, destination: ShareDestination, files: [LoadedSharedFile]) async {
        switch destination {
        case let .chat(id, message):
            await sendShare(share, message: message, files: files, to: id)
        case .post:
            var sources: [PostAttachSource] = []
            for item in files {
                switch item.file.kind {
                case .image: if let data = item.data { sources.append(.photo(data)) }
                case .video: if let url = item.videoURL { sources.append(.videoFile(url)) }
                default: if let data = item.data { sources.append(.document(data, filename: item.file.name)) }
                }
            }
            sharedPostDraft = SharedPostDraft(text: share.composedText, sources: sources)
            if section != .posts { select(.posts) }
            pendingAdd = .posts
        case .event:
            guard let link = share.url else { return }
            sharedEventDraft = SharedEventDraft(link: link, title: share.title, text: share.text)
            if section != .events { select(.events) }
            requestAdd(in: .events)
        }
    }

    private func sendShare(_ share: IncomingShare, message: String?, files: [LoadedSharedFile], to chatId: String) async {
        guard let chat = state.conversations.first(where: { $0.id == chatId }) else {
            notify(L10n.Common.errorGeneric)
            return
        }
        let text = [message?.trimmingCharacters(in: .whitespacesAndNewlines), share.composedText]
            .compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: "\n\n")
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
        select(.chats)
        openChat(chatId)
        if sources.isEmpty && attachments.isEmpty {
            guard !text.isEmpty else { return }
            sendChatMessage(text, in: chatId)
        } else {
            // Photos and videos go first, at most the chat's limit per message; files after them.
            let limit = ChatMediaLogic.maxItems
            sendChatMedia(text, sources: Array(sources.prefix(limit)),
                          attachments: Array(attachments.prefix(max(0, limit - min(sources.count, limit)))), in: chatId)
            donateContactInteraction(chatId: chatId)
            donateGroupInteraction(chatId: chatId)
        }
        notify(L10n.ShareIn.sentTo(name: chat.title))
    }

    // MARK: In-app sheet

    /// The sheet's chats: every chat this device can send to, in the list's order.
    var shareTargets: [ShareTarget] { ShareTarget.from(state.conversations) }

    func completeInAppShare(_ destination: ShareDestination) {
        guard let current = inAppShare else { return }
        inAppShare = nil
        let files = current.folder.map { loadSharedFiles(current.share, folder: $0) } ?? []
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
