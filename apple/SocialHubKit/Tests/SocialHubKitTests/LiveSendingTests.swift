// A sent message is in the chat at once ("Sending…"), keeps its id through the core, and the
// server's copy takes its place: never a second bubble (docs/specs/chat-sending.md; web
// frontend/tests/real/chat-sending.spec.ts).
import Foundation
@testable import SocialHubKit
import XCTest

@MainActor
final class LiveSendingTests: XCTestCase {
    var bridge: FakeBridge!

    override func setUp() async throws {
        bridge = FakeBridge()
    }

    func signedIn() async throws -> LiveSession {
        let defaults = UserDefaults(suiteName: "LiveSendingTests-\(UUID().uuidString)")!
        let store = LocalProfileStore(defaults: defaults)
        store.accept(name: "ari")
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let session = LiveSession(client: client, profileStore: store, autoPoll: false, sleep: { _ in })
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        bridge.chatList = [["id": "c1", "sequence": 1]]
        bridge.chatInfo["c1"] = ["kind": "direct", "members": [["id": "me1", "username": "ari"], ["id": "p2", "username": "mika_42"]]]
        bridge.messages["c1"] = [["id": "m1", "sender": "mika_42", "sender_id": "p2", "text": "Hi", "created_at": "2026-12-06T15:00:00Z"]]
        try await session.refreshChats()
        try await session.readChat("c1")
        return session
    }

    func waitUntil(_ condition: @escaping @MainActor () -> Bool) async {
        for _ in 0..<400 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    /// Holds `chat_send` until `open()`.
    func holdSends() -> () -> Void {
        let (stream, continuation) = AsyncStream<Void>.makeStream()
        bridge.sendGate = { for await _ in stream { break } }
        return { continuation.yield(); continuation.finish() }
    }

    func own(_ session: LiveSession) -> [LiveMessage] {
        session.chat("c1")?.messages.filter { $0.authorId == "me" } ?? []
    }

    func testTheMessageIsInTheChatBeforeTheCoreAnswersAndTheServerCopyTakesItsPlace() async throws {
        let session = try await signedIn()
        let open = holdSends()
        let sending = Task { try await session.send("On my way", in: "c1") }
        await waitUntil { self.own(session).count == 1 }
        let bubble = try XCTUnwrap(own(session).first)
        XCTAssertEqual(bubble.text, "On my way")
        XCTAssertEqual(bubble.upload?.phase, .sending)
        // A lowercase UUID v4: what the server accepts as the message's id.
        XCTAssertEqual(bubble.id, bubble.id.lowercased())
        XCTAssertEqual(UUID(uuidString: bubble.id)?.uuidString.lowercased(), bubble.id)

        // The app's state shows it with "Sending…".
        var state = DemoState(fixtures: try SocialHubKitTests.fixtures())
        LiveMirror.apply(people: session.people, chats: session.chats, openChatId: "c1", to: &state)
        XCTAssertEqual(state.conversations.first { $0.id == "c1" }?.messages.last?.upload?.phase, .sending)

        open()
        try await sending.value
        XCTAssertEqual(bridge.args(of: "chat_send")?["message_id"].string, bubble.id)
        let after = own(session)
        XCTAssertEqual(after.map(\.id), [bubble.id], "one bubble, same id")
        XCTAssertNil(after.first?.upload, "the server's copy")
        XCTAssertEqual(session.chat("c1")?.messages.map(\.id), ["m1", bubble.id])

        // Mirrored again: still one message, now without a status (the view shows "Sent").
        LiveMirror.apply(people: session.people, chats: session.chats, openChatId: "c1", to: &state)
        let mirrored = state.conversations.first { $0.id == "c1" }?.messages ?? []
        XCTAssertEqual(mirrored.map(\.id), ["m1", bubble.id])
        XCTAssertNil(mirrored.last?.upload)
    }

    func testAFailedSendSaysNotSentAndRetrySendsTheSameMessageOnce() async throws {
        let session = try await signedIn()
        bridge.failing["chat_send"] = "network: offline"
        do {
            try await session.send("Retry me", in: "c1")
            XCTFail("expected a failure")
        } catch {}
        let failed = try XCTUnwrap(own(session).first)
        XCTAssertEqual(failed.upload?.phase, .failed)
        XCTAssertNotNil(failed.upload?.error)
        // A refresh meanwhile keeps it (the server doesn't have it).
        try await session.readChat("c1")
        XCTAssertEqual(own(session).map { $0.upload?.phase }, [.failed])

        bridge.failing["chat_send"] = nil
        try await session.retrySend(failed.id)
        XCTAssertEqual(bridge.args(of: "chat_send")?["message_id"].string, failed.id)
        XCTAssertEqual(own(session).map(\.id), [failed.id])
        XCTAssertNil(own(session).first?.upload)
        XCTAssertEqual(bridge.messages["c1"]?.filter { $0["text"].string == "Retry me" }.count, 1)
    }

    /// The server got it but the answer was lost: the next read brings its copy, which replaces the
    /// failed bubble (same id), never a second one.
    func testALostAnswerNeverShowsTheMessageTwice() async throws {
        let session = try await signedIn()
        bridge.failing["chat_send"] = "network: connection lost"
        try? await session.send("Lost reply", in: "c1")
        let id = try XCTUnwrap(own(session).first?.id)
        bridge.messages["c1"]?.append(["id": .string(id), "sender": "ari", "sender_id": "me1", "text": "Lost reply",
                                       "created_at": "2026-12-06T16:00:00Z"])
        try await session.readChat("c1")
        XCTAssertEqual(own(session).map(\.id), [id])
        XCTAssertNil(own(session).first?.upload)
    }

    func testMessagesSentQuicklyStayInOrderWhileSending() async throws {
        let session = try await signedIn()
        let open = holdSends()
        let first = Task { try await session.send("one", in: "c1") }
        await waitUntil { self.own(session).count == 1 }
        let second = Task { try await session.send("two", in: "c1") }
        await waitUntil { self.own(session).count == 2 }
        XCTAssertEqual(own(session).map(\.text), ["one", "two"])
        XCTAssertEqual(own(session).map { $0.upload?.phase }, [.sending, .sending])
        open()
        bridge.sendGate = nil
        try await first.value
        try await second.value
        XCTAssertEqual(own(session).map(\.text), ["one", "two"])
        XCTAssertEqual(own(session).compactMap(\.upload), [])
    }

    func testAStickerIsInTheChatAtOnceToo() async throws {
        let session = try await signedIn()
        let open = holdSends()
        let sticker = MessageSticker(id: "wave", pack: "hello", src: "/stickers/wave.webp", alt: "Waving hand")
        let sending = Task { try await session.sendSticker(sticker, in: "c1") }
        await waitUntil { self.own(session).count == 1 }
        XCTAssertEqual(own(session).first?.stickerId, "wave")
        XCTAssertEqual(own(session).first?.upload?.phase, .sending)
        open()
        try await sending.value
        XCTAssertEqual(bridge.args(of: "chat_send")?["sticker"]["id"], "wave")
        XCTAssertEqual(bridge.args(of: "chat_send")?["message_id"].string, own(session).first?.id)
        XCTAssertEqual(own(session).count, 1)
    }

    func testTheMirrorKeepsOnlyTheAppsUploadingMediaBubbles() throws {
        var state = DemoState(fixtures: try SocialHubKitTests.fixtures())
        let chat = LiveChat(id: "c1", personIds: ["acct:p2"], title: "Mika", messages: [])
        LiveMirror.apply(people: [], chats: [chat], openChatId: nil, to: &state)
        let index = try XCTUnwrap(state.conversations.firstIndex { $0.id == "c1" })
        var media = Message(id: "sending-1", authorId: "me", text: "Look", time: "")
        media.media = [ChatMedia(kind: .image, width: 4, height: 3)]   // a media bubble: it has its files
        media.upload = MessageUpload(phase: .uploading, done: 1, total: 4)
        var text = Message(id: "0c3f7f9e-6a7b-4c1d-9e2f-3a4b5c6d7e8f", authorId: "me", text: "gone", time: "")
        text.upload = MessageUpload(phase: .sending)
        state.conversations[index].messages = [media, text]
        LiveMirror.apply(people: [], chats: [chat], openChatId: nil, to: &state)
        // The text's bubble comes from the session (its pending list), never from the old state.
        XCTAssertEqual(state.conversations[index].messages.map(\.id), ["sending-1"])
    }
}
