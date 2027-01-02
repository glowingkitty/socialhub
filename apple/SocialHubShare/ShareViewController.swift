// SocialHub Share Extension (docs/specs/share-extension.md): the system share sheet's "SocialHub"
// entry on iPhone, iPad and Mac. It reads what is shared, shows "Share to SocialHub"
// (ShareSheetView), and queues the finished share in the App Group for the app's shared core.
//
// Web counterpart: the PWA share target (frontend/static/reminder-sw.js, ShareIncomingSheet.tsx).
import SwiftUI
import SocialHubKit
#if os(iOS)
import Intents
import UIKit
typealias PlatformViewController = UIViewController
#else
import AppKit
typealias PlatformViewController = NSViewController
#endif

@MainActor
@Observable
final class ShareExtensionModel {
    var share = IncomingShare()
    var targets: [ShareTarget] = []
    var suggestedChat: String?
    var access: ShareAccess?
    var blocked: String?
    var busy = true
    var status: String?
    var loaded = false
    /// The share's folder in the App Group (files and a recorded voice message).
    var folder: URL?
    let id = UUID()
    var inbox: ShareInbox?
}

struct ShareExtensionRoot: View {
    @Environment(\.colorScheme) private var scheme
    let model: ShareExtensionModel
    let finish: (ShareDestination) -> Void
    let close: () -> Void

    var body: some View {
        Group {
            if model.loaded {
                ShareSheetView(share: model.share, targets: model.targets, suggestedChat: model.suggestedChat,
                               fileFolder: model.folder, fileInbox: model.inbox, guest: model.access?.guest == true, guestSendsFiles: model.access?.sendsFiles == true,
                               compactComposers: true, publishingAllowed: model.access?.publishingAllowed, blocked: model.blocked, busy: model.busy, status: model.status, finish: finish, close: close)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .environment(\.theme, Theme.resolve(palette: DesignTokens.defaultPalette, dark: scheme == .dark))
        .environment(\.reducedMotion, Motion.forcedReduced)
        .font(TextRole.body)
    }
}

@objc(ShareViewController)
final class ShareViewController: PlatformViewController {
    private let model = ShareExtensionModel()

    #if os(iOS)
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        let host = UIHostingController(rootView: root)
        host.view.backgroundColor = .clear
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
        Task { await start() }
    }
    #else
    override func loadView() {
        let host = NSHostingView(rootView: root)
        host.frame = NSRect(x: 0, y: 0, width: 480, height: 620)
        view = host
        preferredContentSize = host.frame.size
        Task { await start() }
    }
    #endif

    private var root: ShareExtensionRoot {
        ShareExtensionRoot(model: model, finish: { [weak self] in self?.finish($0) }, close: { [weak self] in self?.cancel() })
    }

    private func start() async {
        if let code = NotificationKeychain.loadLanguage() { L10n.override(code) }
        defer {
            model.loaded = true
            model.busy = false
        }
        guard let inbox = ShareContainer.inbox() else {
            model.blocked = L10n.ShareIn.signedOut
            return
        }
        model.inbox = inbox
        inbox.purge()
        guard let access = inbox.readAccess() else {
            model.blocked = L10n.ShareIn.signedOut
            return
        }
        model.access = access
        model.targets = inbox.readTargets()
        #if os(iOS)
        // Picked from the share sheet's people row (the app's INSendMessageIntent donations).
        model.suggestedChat = (extensionContext?.intent as? INSendMessageIntent)?.conversationIdentifier
        #endif
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        do {
            let folder = try inbox.prepare(model.id)
            model.share = try await ShareItemLoader.load(items, into: folder, inbox: inbox)
            model.folder = folder
        } catch ShareLoadError.tooLarge(let name) {
            inbox.remove(model.id)
            model.blocked = L10n.ShareIn.tooLarge(name: name)
        } catch {
            inbox.remove(model.id)
            model.blocked = L10n.ShareIn.unsupported
        }
    }

    private func finish(_ destination: ShareDestination) {
        guard let inbox = model.inbox, !model.busy else { return }
        model.busy = true
        Task { await enqueue(destination, inbox: inbox) }
    }

    private func enqueue(_ destination: ShareDestination, inbox: ShareInbox) async {
        var request = ShareRequest(id: model.id, share: model.share, destination: destination, delivery: ShareDeliveryState())
        guard let access = model.access, inbox.readAccess() == access else {
            model.busy = false
            model.status = L10n.ShareIn.signedOut
            return
        }
        let snapshot = inbox.readTransferIdentity()
        let identity = snapshot?["account"].string == access.accountID ? snapshot : nil
        request.delivery?.accountID = access.accountID
        let folder = inbox.folder(request.id)
        let lease: ShareInboxLease
        do {
            guard let claimed = try inbox.lease(request.id) else { throw CoreError("share_already_queued") }
            lease = claimed
            try inbox.write(request)
        } catch {
            model.busy = false
            model.status = L10n.ShareIn.readFailed
            return
        }
        defer {
            lease.release()
            ShareContainer.requestDelivery()
        }
        #if os(iOS)
        ShareContainer.requestDelivery()
        #endif
        var uploads: [JSONValue] = []
        if let identity, case let .chats(ids, _, _) = destination,
           !request.share.files.isEmpty,
           request.share.files.allSatisfy({ $0.kind != .image && $0.kind != .video && $0.byteCount <= ChatFilesLogic.maxBytes }) {
            var staged: [String: [JSONValue]] = [:]
            let deadline = ContinuousClock.now.advanced(by: .seconds(8))
            do {
                for recipient in ids {
                    var prepared: [JSONValue] = []
                    for file in request.share.files {
                        guard ContinuousClock.now < deadline else { throw CoreError("share_staging_time") }
                        let descriptor = try await ShareBackgroundTransfer.prepare(file, for: recipient, identity: identity, in: folder, inbox: inbox)
                        prepared.append(descriptor)
                    }
                    staged[recipient] = prepared
                    uploads += prepared.flatMap { $0["uploads"].array ?? [] }
                }
            } catch {
                // A stale session or offline extension still has a durable share for the app.
            }
            request.delivery?.staged = staged.isEmpty ? nil : staged
        }
        if let identity, !uploads.isEmpty, inbox.readAccess()?.accountID == access.accountID {
            do {
                try inbox.write(request)
                ShareBackgroundTransfer.enqueue(uploads, identity: identity, share: request.id, folder: folder)
            } catch {
                // The original durable request can still be dispatched by the app.
            }
        }
        extensionContext?.completeRequest(returningItems: nil)
    }

    private func cancel() {
        model.inbox?.remove(model.id)
        extensionContext?.cancelRequest(withError: NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError))
    }

}
