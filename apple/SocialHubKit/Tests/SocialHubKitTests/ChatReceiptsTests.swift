// Delivered and read receipts (docs/specs/chat-receipts.md; web frontend/src/lib/chat-receipts.ts,
// frontend/tests/real/chat-receipts.spec.ts; server group_chats.rs `receipts_…`).
import Foundation
@testable import SocialHubKit
import XCTest

@MainActor
final class ChatReceiptsTests: XCTestCase {
    func chat(group: Bool = false, readReceipts: Bool, others: [ChatReceipts.Other]) -> Conversation {
        var chat = Conversation(id: "c1", personIds: others.map(\.id), title: "Mika", unread: 0, messages: [])
        if group { chat.group = GroupMeta(name: "Supper club", admins: [], creatorId: "me") }
        chat.receipts = ChatReceipts(readReceipts: readReceipts,
                                     setting: group ? .group(on: readReceipts, canChange: true)
                                         : .chat(mine: readReceipts, chosen: nil, defaultOn: false, peer: readReceipts),
                                     others: others)
        return chat
    }
    func message(_ seq: Int) -> Message {
        var message = Message(id: "m\(seq)", authorId: "me", text: "Hi", time: "")
        var details = ChatMessageDetails()
        details.sequence = seq
        message.details = details
        return message
    }

    func testOneToOneSentDeliveredRead() {
        XCTAssertEqual(ChatReceiptsLogic.label(chat(readReceipts: true, others: [.init(id: "acct:p2", delivered: 4, read: nil)]), message(5)), "Sent")
        XCTAssertEqual(ChatReceiptsLogic.label(chat(readReceipts: true, others: [.init(id: "acct:p2", delivered: 5, read: 3)]), message(5)), "Delivered")
        XCTAssertEqual(ChatReceiptsLogic.label(chat(readReceipts: true, others: [.init(id: "acct:p2", delivered: 6, read: 6)]), message(5)), "Read")
        // Off for either person: never Read, whatever arrived.
        XCTAssertEqual(ChatReceiptsLogic.label(chat(readReceipts: false, others: [.init(id: "acct:p2", delivered: 6, read: 6)]), message(5)), "Delivered")
        // Not on the server yet (no sequence) or nothing known: Sent.
        XCTAssertEqual(ChatReceiptsLogic.label(chat(readReceipts: true, others: []), message(5)), "Sent")
    }

    func testGroupsCountReaders() {
        let others: [ChatReceipts.Other] = [.init(id: "acct:a", delivered: 9, read: 9), .init(id: "acct:b", delivered: 9, read: nil),
                                            .init(id: "acct:c", delivered: 4, read: nil)]
        XCTAssertEqual(ChatReceiptsLogic.label(chat(group: true, readReceipts: true, others: others), message(5)), "Read by 1 of 3")
        XCTAssertEqual(ChatReceiptsLogic.label(chat(group: true, readReceipts: false, others: others), message(5)), "Sent")
        let all: [ChatReceipts.Other] = others.map { .init(id: $0.id, delivered: 9, read: nil) }
        XCTAssertEqual(ChatReceiptsLogic.label(chat(group: true, readReceipts: true, others: all), message(5)), "Delivered")
    }

    func testNotesExplainTheReciprocalRule() {
        var c = chat(readReceipts: false, others: [])
        c.receipts?.setting = .chat(mine: true, chosen: true, defaultOn: false, peer: false)
        XCTAssertEqual(ChatReceiptsLogic.note(c, name: "Mika"), "Mika has read receipts off, so neither of you sees them. Delivered still shows.")
        c.receipts?.setting = .chat(mine: true, chosen: true, defaultOn: false, peer: nil)
        XCTAssertEqual(ChatReceiptsLogic.note(c, name: "Mika"), "They show once Mika turns them on too.")
        c.receipts?.setting = .chat(mine: false, chosen: nil, defaultOn: false, peer: true)
        XCTAssertTrue(ChatReceiptsLogic.note(c, name: "Mika").hasPrefix("Off: neither of you"))
    }

    func testTheSessionReadsReceiptsAndMarksTheOpenChatRead() async throws {
        let bridge = FakeBridge()
        let defaults = UserDefaults(suiteName: "ChatReceiptsTests-\(UUID().uuidString)")!
        let store = LocalProfileStore(defaults: defaults)
        store.accept(name: "ari")
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let session = LiveSession(client: client, profileStore: store, autoPoll: false, sleep: { _ in })
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        bridge.chatList = [["id": "c1", "sequence": 2]]
        bridge.chatInfo["c1"] = ["kind": "direct", "members": [["id": "me1", "username": "ari"], ["id": "p2", "username": "mika_42"]]]
        bridge.messages["c1"] = [["id": "m1", "sender": "mika_42", "sender_id": "p2", "text": "Hi", "sequence": 2, "created_at": "2026-12-06T15:00:00Z"]]
        bridge.receipts["c1"] = ["known": true, "read_receipts": true, "device_read_through": 0,
                                 "setting": ["scope": "chat", "mine": true, "chosen": true, "default": false, "peer": true],
                                 "others": [["id": "p2", "delivered": 2, "read": 1]]]
        try await session.refreshChats()

        // Not open: no read receipt goes out.
        try await session.readChat("c1")
        XCTAssertNil(bridge.markedRead["c1"])
        XCTAssertEqual(session.chat("c1")?.receipts?.others, [.init(id: "acct:p2", delivered: 2, read: 1)])

        // Open and active: read up to the newest message.
        session.openChatId = "c1"
        try await session.readChat("c1")
        XCTAssertEqual(bridge.markedRead["c1"], 2)
        // In the background: nothing new is marked.
        bridge.messages["c1"]?.append(["id": "m2", "sender": "mika_42", "sender_id": "p2", "text": "Still?", "sequence": 3, "created_at": "2026-12-06T15:01:00Z"])
        session.setAppActive(false)
        try await session.readChat("c1")
        XCTAssertEqual(bridge.markedRead["c1"], 2)

        // The default goes through the core (synced private settings).
        let before = try await session.readReceiptDefault()
        XCTAssertFalse(before)
        try await session.setReadReceipts(scope: "default", chatId: nil, on: true)
        let after = try await session.readReceiptDefault()
        XCTAssertTrue(after)

        // Mirrored into the app state (not saved in the chat list cache).
        var state = DemoState(fixtures: try SocialHubKitTests.fixtures())
        LiveMirror.apply(people: session.people, chats: session.chats, openChatId: nil, to: &state)
        XCTAssertEqual(state.conversations.first { $0.id == "c1" }?.receipts?.readReceipts, true)
    }
}
