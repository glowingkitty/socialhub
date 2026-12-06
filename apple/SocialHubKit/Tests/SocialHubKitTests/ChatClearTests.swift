import XCTest
@testable import SocialHubKit

/// "Clear chat" for everyone (docs/specs/chat-clear.md; web chat-info.spec.ts and
/// tests/real/chat-clear.spec.ts).
@MainActor
final class ChatClearTests: XCTestCase {
    func testLiveClearGoesThroughTheCoreForEveryoneAndLeavesTheLine() async throws {
        let bridge = FakeBridge()
        let store = LocalProfileStore(defaults: UserDefaults(suiteName: "ChatClearTests-\(UUID().uuidString)")!)
        store.accept(name: "ari")
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let session = LiveSession(client: client, profileStore: store, autoPoll: false, sleep: { _ in })
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        bridge.chatList = [["id": "c1", "sequence": 1]]
        bridge.chatInfo["c1"] = ["members": [["id": "me1", "username": "ari"], ["id": "p2", "username": "mika_42"]]]
        try await session.refreshChats()
        bridge.messages["c1"] = [["id": "m1", "sender": "mika_42", "sender_id": "p2", "text": "Lunch?", "sequence": 1,
                                  "created_at": "2026-12-06T17:00:00Z"]]
        try await session.messageAction(.clear(1), in: "c1")
        XCTAssertEqual(bridge.args(of: "chat_clear")?["id"], "c1")
        XCTAssertNil(bridge.args(of: "chat_message_action"), "not the old clear-for-me control")
        let messages = try XCTUnwrap(session.chat("c1")?.messages)
        XCTAssertFalse(messages.contains { $0.text == "Lunch?" })
        XCTAssertEqual(messages.last?.system?.type, .cleared)
    }

    func testTheClearLineNamesWhoClearedIt() {
        let event = GroupEvent(type: .cleared, through: 4)
        XCTAssertEqual(GroupChats.systemText(event, authorId: "me") { _ in "Marco" }, "You cleared the chat")
        XCTAssertEqual(GroupChats.systemText(event, authorId: "p2") { _ in "Marco" }, "Marco cleared the chat")
        let decoded = try? JSONDecoder().decode(GroupEvent.self, from: Data(#"{"type":"cleared","through":4}"#.utf8))
        XCTAssertEqual(decoded?.through, 4)
    }

    func testTheDemoClearsEverythingUpToTheNewestMessageAndLeavesALine() throws {
        var chat = try XCTUnwrap(DemoState(fixtures: try SocialHubKitTests.fixtures()).conversations.first { !$0.messages.isEmpty })
        let newest = chat.messages.compactMap { $0.details?.sequence }.max() ?? 0
        chat.applyFixtureAction(.clear(newest))
        XCTAssertEqual(chat.messages.count, 1)
        XCTAssertEqual(chat.messages[0].system?.type, .cleared)
        XCTAssertEqual(chat.messages[0].authorId, "me")
    }
}
