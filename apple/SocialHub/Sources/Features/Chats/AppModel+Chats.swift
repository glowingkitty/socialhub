// Chats actions: open (and read) a conversation, send text or a sticker, start a new chat.
// State changes go through `state`, which the app model persists.
//
// Web counterparts: frontend/src/lib/pages/ChatsPage.tsx (select, send, choose),
// frontend/src/lib/demo.ts (startChat)
import SwiftUI
import SocialHubKit

extension AppModel {
    func conversation(_ id: String) -> Conversation? {
        state.conversations.first { $0.id == id }
    }

    /// The first other person of a conversation (avatar, "View profile").
    func chatPartner(_ conversation: Conversation) -> Person? {
        conversation.personIds.first.flatMap { person($0) }
    }

    /// Opens a conversation as a detail page. With a page already open (context pane on wide
    /// screens) the pane switches to this chat instead of stacking pages.
    func openChat(_ id: String) {
        markChatRead(id)
        if topRoute != nil, section == .chats {
            show(.chat(id))
        } else {
            push(.chat(id))
        }
    }

    func markChatRead(_ id: String) {
        guard conversation(id)?.unread ?? 0 > 0 else { return }
        state.markRead(id)
    }

    func sendChatMessage(_ text: String, in conversationId: String) {
        let message = ChatMessages.make(text: text)
        state.sendMessage(message, to: conversationId)
    }

    /// A sticker is its own message; its text ("Sticker: …") is what previews show.
    func sendSticker(_ sticker: MessageSticker, in conversationId: String) {
        let message = ChatMessages.make(text: ChatMessages.stickerText(sticker), sticker: sticker)
        state.sendMessage(message, to: conversationId)
    }

    /// "Say hello to someone": the existing one-to-one chat or a new empty one, opened.
    func startChat(with personId: String) {
        guard let person = person(personId) else { return }
        let id = state.startChat(with: person)
        openChat(id)
    }
}
