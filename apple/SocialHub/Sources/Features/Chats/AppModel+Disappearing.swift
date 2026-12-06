// Disappearing messages for whole chats (owner, 6 Dec 2026; docs/specs/disappearing-messages.md):
// the demo keeps the setting in the chat fixture and stamps new messages; accounts go through the
// shared core (`set_chat_disappearing`, `chat_disappearing`, history `expires_at`). Every chat
// drops messages whose time is up, checked once a second while chats are on screen.
//
// Web counterparts: frontend/src/lib/pages/ChatsPage.tsx (picker `onChoose`, the 1 s tick),
// frontend/src/lib/backend/real.ts (`setDisappearing`, `readDisappearing`)
import SwiftUI
import SocialHubKit

extension AppModel {
    func setDisappearing(_ seconds: Int, in chatId: String) async throws {
        if let live = guest.live {
            try await live.setChatDisappearing(chatId, seconds: seconds)
            mirrorLive()
            return
        }
        try state.setDemoDisappearing(chatId, seconds: seconds)
    }

    /// The 1-second tick: the demo stamps messages sent while a chat's timer is on; every chat
    /// drops messages whose time is up (accounts: the core and the server delete them too).
    func tickDisappearing(now: Date = Date()) {
        if let live = guest.live {
            if live.pruneExpired(now: now) { mirrorLive() }
            return
        }
        var next = state
        if next.tickDisappearing(stamp: true, now: now) { state = next }
    }
}

/// Runs the tick once a second while the view is on screen (web ChatsPage `setInterval`).
struct DisappearingTick: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.task {
            while !Task.isCancelled {
                model.tickDisappearing()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}

extension View {
    func disappearingTick() -> some View { modifier(DisappearingTick()) }
}
