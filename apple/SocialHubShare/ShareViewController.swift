// SocialHub Share Extension (docs/specs/share-extension.md): the system share sheet's "SocialHub"
// entry on iPhone, iPad and Mac. It reads what is shared, shows "Share to SocialHub"
// (ShareSheetView), and hands the choice to the app through the App Group (ShareInbox, sealed with
// the share key), then opens the app, which encrypts and sends it, or opens the post or event
// composer prefilled. The extension never talks to the server.
//
// Web counterpart: the PWA share target (frontend/static/reminder-sw.js, ShareIncomingSheet.tsx).
import SwiftUI
import SocialHubKit
#if os(iOS)
import Intents
import UIKit
import UserNotifications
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
                               voiceFolder: model.folder, blocked: model.blocked, busy: model.busy, status: model.status, finish: finish, close: close)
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
        model.targets = inbox.readTargets()
        #if os(iOS)
        // Picked from the share sheet's people row (the app's INSendMessageIntent donations).
        model.suggestedChat = (extensionContext?.intent as? INSendMessageIntent)?.conversationIdentifier
        #endif
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        do {
            let folder = try inbox.prepare(model.id)
            model.share = try await ShareItemLoader.load(items, into: folder)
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
        let request = ShareRequest(id: model.id, share: model.share, destination: destination)
        do {
            try inbox.write(request)
        } catch {
            model.busy = false
            model.status = L10n.ShareIn.readFailed
            return
        }
        model.status = L10n.ShareIn.opening
        let opened = openApp(request.appURL)
        #if os(iOS)
        if !opened { remindToFinish(request) }
        #endif
        Task {
            try? await Task.sleep(for: .milliseconds(opened ? 300 : 900))
            extensionContext?.completeRequest(returningItems: nil)
        }
    }

    private func cancel() {
        model.inbox?.remove(model.id)
        extensionContext?.cancelRequest(withError: NSError(domain: NSCocoaErrorDomain, code: NSUserCancelledError))
    }

    /// Opens `socialhub://share/<id>`. iOS has no public API for this in a share extension: the
    /// app's UIApplication is found on the responder chain (as share extensions commonly do); when
    /// that fails, a local notification lets the person finish, and the app also takes pending
    /// shares whenever it becomes active.
    private func openApp(_ url: URL) -> Bool {
        #if os(iOS)
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        var responder: UIResponder? = self
        while let current = responder {
            if current is UIApplication, current.responds(to: selector) {
                typealias Open = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, AnyObject?) -> Void
                let open = unsafeBitCast(current.method(for: selector), to: Open.self)
                open(current, selector, url as NSURL, NSDictionary(), nil)
                return true
            }
            responder = current.next
        }
        return false
        #else
        return NSWorkspace.shared.open(url)
        #endif
    }

    #if os(iOS)
    private func remindToFinish(_ request: ShareRequest) {
        let content = UNMutableNotificationContent()
        content.title = L10n.ShareIn.title
        content.body = L10n.ShareIn.finishInApp
        content.userInfo = ["kind": "share", "share": request.id.uuidString.lowercased()]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "share-\(request.id.uuidString.lowercased())",
                                                                     content: content, trigger: nil))
    }
    #endif
}
