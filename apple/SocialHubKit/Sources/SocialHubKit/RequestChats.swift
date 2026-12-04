// Message requests in the regular chat UI (docs/specs/message-requests.md, owner correction
// 4 Dec 2026). Messaging someone you haven't met opens a normal chat with them in Chats; the
// first message you send there is the request (sealed to them end to end by the core, as
// before). Until they accept, that chat holds just your request with "Request sent · waiting for
// …" in the header and in place of the composer. Once they accept, the real chat (which starts
// with the request) replaces it. The recipient sees only the card in People until they accept.
//
// The chat is `request:<person id>`: built on this device from the requests you sent
// (`LiveSession.messageOutgoing`, the demo's sent requests), never sent to the server as a chat id.
//
// Web counterparts: frontend/src/lib/request-chats.ts, frontend/src/lib/types.ts
// (`Conversation.request`), frontend/src/lib/components/RequestComposer.tsx (copy)
import Foundation

/// A request chat's state (web `Conversation.request`): `draft` until the first message is sent,
/// then `pending` (waiting for them) until they accept.
public struct ChatRequest: Codable, Hashable, Sendable {
    public enum State: String, Codable, Hashable, Sendable { case draft, pending }
    public var personId: String
    public var state: State
    public init(personId: String, state: State) { self.personId = personId; self.state = state }
}

public enum RequestChats {
    public static let prefix = "request:"

    public static func isRequestChat(_ id: String) -> Bool { id.hasPrefix(prefix) }
    public static func isRequestChat(_ chat: Conversation?) -> Bool { chat.map { isRequestChat($0.id) } ?? false }
    public static func chatId(for personId: String) -> String { prefix + personId }

    /// The same account behind `acct:<id>`, `public-preview:<id>` or a fixture id.
    static func samePerson(_ a: String, _ b: String) -> Bool {
        PublicDirectory.accountId(a) == PublicDirectory.accountId(b)
    }

    /// The sent request as your bubble, marked "Message request".
    public static func message(_ request: MessageRequest) -> Message {
        var message = Message(id: "request-message:\(request.id)", authorId: "me", text: request.text ?? "",
                              time: "Sent", sentAt: ISO8601DateFormatter().date(from: request.createdAt))
        var details = ChatMessageDetails()
        details.messageRequest = true
        message.details = details
        return message
    }

    /// The chat for writing to this person (web `requestChatFor`): the accepted request's real
    /// chat, the waiting request's chat, or a new empty one (left out of the list until you send).
    @discardableResult
    public static func open(personId: String, name: String, outgoing: [MessageRequest],
                            in conversations: inout [Conversation]) -> String {
        let sent = outgoing.first { samePerson($0.personId, personId) }
        if let sent, sent.state == "accepted", let chat = sent.chatId { return chat }
        let id = chatId(for: personId)
        if !conversations.contains(where: { $0.id == id }) {
            var chat = Conversation(id: id, personIds: [personId], title: name, unread: 0,
                                    messages: sent.map { [message($0)] } ?? [])
            chat.request = ChatRequest(personId: personId, state: sent == nil ? .draft : .pending)
            conversations.insert(chat, at: 0)
        }
        return id
    }

    /// Keeps the request chats in step with the requests you sent (web `syncRequestChats`): a
    /// waiting (or silently declined) request shows as waiting; an accepted one hands over to its
    /// real chat once that is on this device. Returns the hand-overs (request chat id → real chat
    /// id), so an open request chat can switch to the real one.
    @discardableResult
    public static func sync(outgoing: [MessageRequest], names: (String) -> String? = { _ in nil },
                            conversations: inout [Conversation]) -> [String: String] {
        var chats = conversations
        var handovers: [String: String] = [:]
        for request in outgoing {
            let index = chats.firstIndex { chat in chat.request.map { samePerson($0.personId, request.personId) } ?? false }
            if request.state == "accepted" {
                guard let index else { continue }
                if let real = request.chatId {
                    // Wait for the real chat, so an open request chat never points at nothing.
                    guard chats.contains(where: { $0.id == real }) else { continue }
                    handovers[chats[index].id] = real
                }
                chats.remove(at: index)
                continue
            }
            if let index, chats[index].request?.state == .pending, !chats[index].messages.isEmpty { continue }
            let personId = index.map { chats[$0].request?.personId ?? request.personId } ?? request.personId
            var next = Conversation(id: chatId(for: personId), personIds: [personId],
                                    title: names(personId) ?? request.name, unread: 0, messages: [message(request)])
            next.request = ChatRequest(personId: personId, state: .pending)
            if let index {
                next.pinned = chats[index].pinned
                next.archived = chats[index].archived
                next.mutedUntil = chats[index].mutedUntil
                chats[index] = next
            } else {
                chats.insert(next, at: 0)
            }
        }
        // A draft stays a draft; waiting chats whose request is gone (account deleted) leave.
        chats.removeAll { chat in
            guard let request = chat.request, request.state == .pending else { return false }
            return !outgoing.contains { samePerson($0.personId, request.personId) }
        }
        if chats != conversations { conversations = chats }
        return handovers
    }

    /// The chat list (web ChatsPage): an unsent request chat stays out until its first message goes.
    public static func listed(_ conversations: [Conversation], openId: String? = nil) -> [Conversation] {
        conversations.filter { $0.request?.state != .draft || $0.id == openId }
    }
}

extension MessageRequestCopy {
    /// Above the composer of an unsent request chat (web RequestComposer).
    public static func requestHint(_ name: String) -> String {
        "\(ProfileInfo.firstName(name)) hasn’t met you yet: your first message goes as a request (text only, up to \(MessageRequestText.maxChars) characters)."
    }
    /// The chat header's line while the request waits.
    public static func requestStatus(_ name: String) -> String { "Request sent · waiting for \(ProfileInfo.firstName(name))" }
    /// In place of the composer while the request waits.
    public static func requestWaiting(_ name: String) -> String { "\(requestStatus(name)). You can write more once they accept." }
    /// The locked attach button of a request chat.
    public static let textOnly = "Message requests are text only"
}
