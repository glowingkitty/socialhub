// Optional pairing and call handoff. Watch data and messages use the watch's own connection.
#if os(iOS)
import Foundation
import UIKit
import WatchConnectivity
import SocialHubKit

@MainActor
final class WatchCompanion: NSObject, WCSessionDelegate {
    static let shared = WatchCompanion()
    private weak var model: AppModel?
    private var languageObserver: NSObjectProtocol?

    func start(_ model: AppModel) {
        guard WCSession.isSupported() else { return }
        self.model = model
        WCSession.default.delegate = self
        WCSession.default.activate()
        // The watch follows this app's language choice (docs/i18n.md); sent again when it changes.
        if languageObserver == nil {
            languageObserver = NotificationCenter.default.addObserver(forName: L10n.didChange, object: nil, queue: .main) { _ in
                Task { @MainActor in WatchCompanion.shared.sendLanguage() }
            }
        }
    }

    /// The app's language choice as application context ("" for the system language: the
    /// watch then follows its own); the watch applies it with `L10n.override`.
    func sendLanguage() {
        let session = WCSession.default
        guard session.activationState == .activated, session.isPaired, session.isWatchAppInstalled else { return }
        try? session.updateApplicationContext(["language": L10n.preference ?? ""])
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        guard activationState == .activated else { return }
        Task { @MainActor in self.sendLanguage() }
    }
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    nonisolated func session(_ session: WCSession, didReceiveMessageData data: Data, replyHandler: @escaping (Data) -> Void) {
        let command = try? JSONDecoder().decode(WatchCommand.self, from: data)
        Task { @MainActor in
            if case .history(let id, let account) = command {
                replyHandler(self.history(id, account: account))
                return
            }
            let note = self.handle(command)
            replyHandler(Data(note.utf8))
        }
    }

    /// The watch reads a chat's earlier messages from this phone (docs/specs/chat-history.md):
    /// JSON `[WatchChatMessage]`, empty when signed out or the chat isn't here.
    private func history(_ id: String, account: String) -> Data {
        guard let live = model?.guest.live, live.isSignedIn else { return Data("[]".utf8) }
        let messages = WatchPhoneHistory.messages(live.chat(id), phoneAccount: live.status?.accountId, watchAccount: account)
        return (try? JSONEncoder().encode(messages)) ?? Data("[]".utf8)
    }

    private func handle(_ command: WatchCommand?) -> String {
        guard let model, let live = model.guest.live, live.isSignedIn else {
            return L10n.Watch.phoneSignIn
        }
        switch command {
        case .pair(let code):
            model.deviceApprovalCode = code
            return L10n.Watch.phoneConfirmCodes
        case .callOnPhone(let id):
            guard UIApplication.shared.applicationState == .active else {
                return L10n.Watch.phoneOpenToCall
            }
            guard let chat = live.chat(id), chat.group == nil else { return L10n.Watch.phoneOpenChatToCall }
            model.openCallChat(id)
            model.startCall(id, media: .audio)
            return L10n.Watch.phoneContinueCall
        case .history:
            return ""
        case nil:
            return L10n.Watch.phoneUpdate
        }
    }
}
#endif
