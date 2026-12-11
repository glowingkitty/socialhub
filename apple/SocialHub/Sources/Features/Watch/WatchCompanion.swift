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

    func start(_ model: AppModel) {
        guard WCSession.isSupported() else { return }
        self.model = model
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {}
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
            return "Sign in to SocialHub on your iPhone."
        }
        switch command {
        case .pair(let code):
            model.deviceApprovalCode = code
            return "Open SocialHub on your iPhone and confirm both codes match."
        case .callOnPhone(let id):
            guard UIApplication.shared.applicationState == .active else {
                return "Open SocialHub on your iPhone to start the voice call."
            }
            guard let chat = live.chat(id), chat.group == nil else { return "Open this chat on your iPhone to call." }
            model.openCallChat(id)
            model.startCall(id, media: .audio)
            return "Continue the voice call on your iPhone."
        case .history:
            return ""
        case nil:
            return "Update SocialHub on your iPhone."
        }
    }
}
#endif
