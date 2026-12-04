// Request chats (RequestChats.swift; web frontend/src/lib/request-chats.ts,
// tests/components/message-request-cards.spec.ts "a message request is written in a chat").
import XCTest
@testable import SocialHubKit

final class RequestChatsTests: XCTestCase {
    private func request(_ state: String = "pending", chat: String? = nil, text: String = "Hi! Fancy a coffee?") -> MessageRequest {
        MessageRequest(id: "mr1", state: state, chatId: chat, createdAt: "2026-12-04T09:00:00Z", text: text,
                       person: .init(id: "jonas", username: "jonas_r", name: "Jonas Richter"), personId: "acct:jonas")
    }

    private func real(_ id: String) -> Conversation {
        Conversation(id: id, personIds: ["acct:jonas"], title: "Jonas Richter", unread: 0, messages: [])
    }

    func testOpeningMakesAnEmptyDraftThatStaysOutOfTheListUntilOpen() {
        var chats: [Conversation] = [real("c-other")]
        let id = RequestChats.open(personId: "acct:jonas", name: "Jonas Richter", outgoing: [], in: &chats)
        XCTAssertEqual(id, "request:acct:jonas")
        XCTAssertTrue(RequestChats.isRequestChat(id))
        XCTAssertEqual(chats.first?.request, ChatRequest(personId: "acct:jonas", state: .draft))
        XCTAssertEqual(chats.first?.messages, [])
        XCTAssertEqual(RequestChats.listed(chats).map(\.id), ["c-other"])
        XCTAssertEqual(RequestChats.listed(chats, openId: id).map(\.id), [id, "c-other"])
        // Opening again reuses it.
        RequestChats.open(personId: "acct:jonas", name: "Jonas Richter", outgoing: [], in: &chats)
        XCTAssertEqual(chats.count, 2)
    }

    func testSendingTurnsTheDraftIntoAWaitingChatWithTheRequestBubble() {
        var chats: [Conversation] = []
        RequestChats.open(personId: "acct:jonas", name: "Jonas Richter", outgoing: [], in: &chats)
        RequestChats.sync(outgoing: [request()], conversations: &chats)
        XCTAssertEqual(chats.count, 1)
        let chat = chats[0]
        XCTAssertEqual(chat.request?.state, .pending)
        XCTAssertEqual(chat.messages.map(\.text), ["Hi! Fancy a coffee?"])
        XCTAssertEqual(chat.messages.first?.authorId, "me")
        XCTAssertEqual(chat.messages.first?.details?.messageRequest, true)
        XCTAssertEqual(RequestChats.listed(chats).map(\.id), ["request:acct:jonas"], "a waiting chat is listed")
        XCTAssertTrue(ChatMessages.recipients(chats).isEmpty, "never a share or forward target")
    }

    func testOpeningAfterSendingShowsTheWaitingChatAndAnAcceptedOneOpensTheRealChat() {
        var chats: [Conversation] = []
        XCTAssertEqual(RequestChats.open(personId: "acct:jonas", name: "Jonas", outgoing: [request()], in: &chats), "request:acct:jonas")
        XCTAssertEqual(chats.first?.request?.state, .pending)
        var none: [Conversation] = []
        XCTAssertEqual(RequestChats.open(personId: "acct:jonas", name: "Jonas", outgoing: [request("accepted", chat: "c1")], in: &none), "c1")
        XCTAssertTrue(none.isEmpty)
    }

    func testAcceptedHandsOverOnceTheRealChatIsHere() {
        var chats: [Conversation] = []
        RequestChats.sync(outgoing: [request()], conversations: &chats)
        // The real chat has not arrived yet: keep the request chat.
        XCTAssertEqual(RequestChats.sync(outgoing: [request("accepted", chat: "c1")], conversations: &chats), [:])
        XCTAssertEqual(chats.map(\.id), ["request:acct:jonas"])
        chats.append(real("c1"))
        XCTAssertEqual(RequestChats.sync(outgoing: [request("accepted", chat: "c1")], conversations: &chats),
                       ["request:acct:jonas": "c1"])
        XCTAssertEqual(chats.map(\.id), ["c1"])
    }

    func testAGoneRequestRemovesTheWaitingChatButKeepsADraft() {
        var chats: [Conversation] = []
        RequestChats.sync(outgoing: [request()], conversations: &chats)
        RequestChats.open(personId: "acct:mika", name: "Mika", outgoing: [], in: &chats)
        RequestChats.sync(outgoing: [], conversations: &chats)
        XCTAssertEqual(chats.map(\.id), ["request:acct:mika"])
    }

    func testTheLiveMirrorKeepsRequestChats() throws {
        var state = DemoState(fixtures: try SocialHubKitTests.fixtures())
        state.conversations = []
        RequestChats.open(personId: "acct:jonas", name: "Jonas", outgoing: [request()], in: &state.conversations)
        LiveMirror.apply(people: [], chats: [], openChatId: nil, to: &state)
        XCTAssertEqual(state.conversations.map(\.id), ["request:acct:jonas"])
    }

    func testCopy() {
        XCTAssertEqual(MessageRequestCopy.requestHint("Jonas Richter"),
                       "Jonas hasn’t met you yet: your first message goes as a request (text only, up to 500 characters).")
        XCTAssertEqual(MessageRequestCopy.requestStatus("Jonas Richter"), "Request sent · waiting for Jonas")
        XCTAssertEqual(MessageRequestCopy.requestWaiting("Jonas Richter"),
                       "Request sent · waiting for Jonas. You can write more once they accept.")
        XCTAssertEqual(MessageRequestCopy.textOnly, "Message requests are text only")
    }
}
