// The chat list opens from this device's encrypted cache and syncs in one request
// (docs/specs/chat-list.md; web frontend/tests/flows/chat-list-cache.spec.ts).
import Foundation
@testable import SocialHubKit
import XCTest

@MainActor
final class ChatListCacheTests: XCTestCase {
    var bridge: FakeBridge!

    override func setUp() async throws {
        bridge = FakeBridge()
    }

    func makeSession() -> LiveSession {
        let defaults = UserDefaults(suiteName: "ChatListCacheTests-\(UUID().uuidString)")!
        let store = LocalProfileStore(defaults: defaults)
        store.accept(name: "ari")
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        return LiveSession(client: client, profileStore: store, autoPoll: false, sleep: { _ in })
    }

    func signedIn() async throws -> LiveSession {
        let session = makeSession()
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        XCTAssertEqual(session.phase, .signedIn)
        return session
    }

    func seed() {
        bridge.chatList = [["id": "c1", "sequence": 3], ["id": "g1", "sequence": 5]]
        bridge.chatInfo["c1"] = ["kind": "direct", "members": [["id": "me1", "username": "ari"], ["id": "p2", "username": "mika_42"]]]
        bridge.chatInfo["g1"] = ["kind": "group", "name": "Supper club", "members": [["id": "me1"], ["id": "p2"], ["id": "p3"]],
                                 "admins": ["me1"], "owner_id": "me1", "photo": false, "version": 1, "live_state": "ready"]
        bridge.messages["c1"] = [["id": "m1", "sender": "mika_42", "sender_id": "p2", "text": "See you at 8", "created_at": "2026-12-05T19:00:00Z"]]
        bridge.messages["g1"] = [["id": "m2", "sender": "ari", "sender_id": "me1", "text": "Who brings bread?", "created_at": "2026-12-05T18:00:00Z"]]
    }

    func waitUntil(_ condition: @escaping @MainActor () -> Bool) async {
        for _ in 0..<400 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    func testOneRequestListsEveryChatWithItsDetails() async throws {
        seed()
        let session = try await signedIn()
        await session.finishBackgroundWork()   // the sign-in's own list request is not the one counted
        let before = bridge.ops().count
        try await session.refreshChats()
        let ops = Array(bridge.ops().dropFirst(before))
        XCTAssertEqual(ops.filter { $0 == "chat_overview" }.count, 1)
        XCTAssertFalse(ops.contains("group_info"), "no request per chat when the details come inline")
        XCTAssertFalse(ops.contains("chats"))
        XCTAssertEqual(Set(session.chats.map(\.title)), ["mika_42", "Supper club"])
        XCTAssertTrue(session.chatsSynced)
        XCTAssertFalse(session.chatListLoading)
    }

    func testAnOlderServerStillWorksChatByChat() async throws {
        seed()
        let session = try await signedIn()
        bridge.overviewDetails = false
        try await session.refreshChats()
        XCTAssertEqual(Set(session.chats.map(\.title)), ["mika_42", "Supper club"])
        XCTAssertTrue(bridge.ops().contains("group_info"))
    }

    func testLoadingUntilTheFirstSyncNeverEmpty() async throws {
        let session = makeSession()
        XCTAssertTrue(session.chatListLoading, "starting: the list may still come")
        let signed = try await signedIn()
        XCTAssertTrue(signed.chatListLoading || signed.chatsSynced)
        bridge.chatList = []
        try await signed.refreshChats()
        XCTAssertFalse(signed.chatListLoading, "a sync confirmed there are no chats")
    }

    func testPreviewsOfStaleChatsLoadInTheBackground() async throws {
        seed()
        let session = try await signedIn()
        try await session.refreshChats()
        await waitUntil { session.chats.allSatisfy { !$0.messages.isEmpty } }
        XCTAssertEqual(session.chat("c1")?.messages.last?.text, "See you at 8")
        XCTAssertEqual(session.chat("c1")?.listSequence, 3)
        XCTAssertNil(session.chat("c1")?.previewPending)
    }

    func testEncryptedListSnapshotKeepsMediaKindAndDeletedFlag() async throws {
        seed()
        let session = try await signedIn()
        bridge.messages["c1"] = [
            ["id": "photo", "text": "Look at this", "created_at": "2026-12-05T19:00:00Z",
             "media": [["kind": "image", "width": 4, "height": 3]]]
        ]
        bridge.messages["g1"] = [
            ["id": "deleted", "text": "This message was deleted", "created_at": "2026-12-05T18:00:00Z", "deleted": true]
        ]
        try await session.refreshChats()
        await waitUntil { session.chats.allSatisfy { !$0.messages.isEmpty } }
        let snapshot = try XCTUnwrap(session.chatListSnapshot(conversations: []))
        let decoded = try XCTUnwrap(ChatListSnapshot.decoded(snapshot.encoded()))
        // The rows' last messages live in the restored session (the returned rows carry only the list data).
        let restored = makeSession()
        _ = try XCTUnwrap(restored.restoreChatList(decoded, expectedAccount: "me1"))
        var state = DemoState(fixtures: try SocialHubKitTests.fixtures())
        LiveMirror.apply(people: restored.people, chats: restored.chats, openChatId: nil, to: &state)
        let previews = Dictionary(uniqueKeysWithValues: state.conversations.map { ($0.id, ChatList.preview($0)) })
        XCTAssertEqual(previews["c1"], "📷 Look at this")
        XCTAssertEqual(previews["g1"], "🗑 Message deleted")
    }

    func testSnapshotRoundTripRestoresRowsBeforeTheCoreAnswers() async throws {
        seed()
        let session = try await signedIn()
        try await session.refreshChats()
        await waitUntil { session.chats.allSatisfy { !$0.messages.isEmpty } }
        var rows = [Conversation(id: "c1", personIds: ["acct:p2"], title: "mika_42", unread: 2, messages: [], pinned: true)]
        rows[0].archived = nil
        let snapshot = try XCTUnwrap(session.chatListSnapshot(conversations: rows))
        XCTAssertEqual(snapshot.account, "me1")
        XCTAssertEqual(snapshot.chats.first { $0.id == "c1" }?.last?.text, "See you at 8")
        XCTAssertEqual(snapshot.chats.first { $0.id == "c1" }?.pinned, true)
        let vault = MemoryChatListVault()
        try vault.save(snapshot.encoded())

        // Next launch: the list shows from the vault before any core call.
        let next = FakeBridge()
        let client = CoreClient(apiURL: next.apiURL, bridge: next, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let fresh = LiveSession(client: client, profileStore: LocalProfileStore(defaults: UserDefaults(suiteName: "cache-\(UUID())")!),
                                autoPoll: false, sleep: { _ in })
        let restored = try XCTUnwrap(ChatListSnapshot.decoded(try XCTUnwrap(vault.load())))
        let local = try XCTUnwrap(fresh.restoreChatList(restored, expectedAccount: nil))
        XCTAssertTrue(next.ops().isEmpty, "no core call before the rows show")
        XCTAssertTrue(fresh.chatsFromCache)
        XCTAssertEqual(Set(fresh.chats.map(\.title)), ["mika_42", "Supper club"])
        XCTAssertEqual(fresh.chat("c1")?.messages.last?.text, "See you at 8")
        XCTAssertEqual(fresh.chat("c1")?.previewOnly, true)
        XCTAssertEqual(local.first { $0.id == "c1" }?.unread, 2)
        XCTAssertEqual(local.first { $0.id == "c1" }?.pinned, true)

        // The cached preview is no "new message": reading the history keeps the unread count.
        var state = DemoState(fixtures: try SocialHubKitTests.fixtures())
        state.conversations = local
        LiveMirror.apply(people: fresh.people, chats: fresh.chats, openChatId: nil, to: &state)
        XCTAssertEqual(state.conversations.first { $0.id == "c1" }?.unread, 2)
        XCTAssertEqual(state.conversations.first { $0.id == "c1" }?.pinned, true)
        XCTAssertEqual(state.conversations.first { $0.id == "c1" }?.messages.last?.text, "See you at 8")
    }

    /// A voice message's transcript stays with the cached last message, also this account's saved
    /// fallback, so the preview shows it at once on the next launch (docs/specs/voice-transcription.md).
    func testCachedVoicePreviewKeepsItsTranscript() async throws {
        seed()
        let session = try await signedIn()
        bridge.messages["c1"] = [["id": "v1", "sender": "mika_42", "sender_id": "p2", "text": "", "created_at": "2026-12-05T19:00:00Z",
                                  "media": [["kind": "audio", "duration": 7, "mime": "audio/mp4"]]]]
        bridge.messages["g1"] = [["id": "v2", "sender": "ari", "sender_id": "me1", "text": "", "created_at": "2026-12-05T18:00:00Z",
                                  "media": [["kind": "audio", "duration": 23, "transcript": ["text": "Bin gleich da", "lang": "de"]]]]]
        try await session.refreshChats()
        await waitUntil { session.chats.allSatisfy { !$0.messages.isEmpty } }
        let snapshot = try XCTUnwrap(session.chatListSnapshot(conversations: [], transcript: { id, index in
            id == "v1" && index == 0 ? VoiceTranscript(text: "Hey, are we still meeting?") : VoiceTranscript(text: "never")
        }))
        let restored = try XCTUnwrap(ChatListSnapshot.decoded(try snapshot.encoded()))
        XCTAssertEqual(restored.chats.first { $0.id == "c1" }?.last?.media?.first?.transcript?.text, "Hey, are we still meeting?")
        // The sender's own transcript is kept as it was.
        XCTAssertEqual(restored.chats.first { $0.id == "g1" }?.last?.media?.first?.transcript?.text, "Bin gleich da")

        let fresh = LiveSession(client: CoreClient(apiURL: bridge.apiURL, bridge: FakeBridge(), journal: MemoryJournalStore(),
                                                   masterStore: MemoryMasterKeyStore()),
                                profileStore: LocalProfileStore(defaults: UserDefaults(suiteName: "cache-\(UUID())")!),
                                autoPoll: false, sleep: { _ in })
        let rows = try XCTUnwrap(fresh.restoreChatList(restored, expectedAccount: nil))
        var state = DemoState(fixtures: try SocialHubKitTests.fixtures())
        state.conversations = rows
        LiveMirror.apply(people: fresh.people, chats: fresh.chats, openChatId: nil, to: &state)
        let row = try XCTUnwrap(state.conversations.first { $0.id == "c1" })
        XCTAssertEqual(ChatList.preview(row), "🎤 0:07 · Hey, are we still meeting?")
    }

    func testAnotherAccountsListIsNeverShown() throws {
        let snapshot = ChatListSnapshot(v: ChatListSnapshot.version, account: "someone-else", savedAt: Date(), chats: [
            .init(id: "c9", personIds: ["acct:p9"], title: "Noa", postQuantum: false, unread: 0),
        ], people: [])
        let session = makeSession()
        XCTAssertNil(session.restoreChatList(snapshot, expectedAccount: "me1"))
        XCTAssertTrue(session.chats.isEmpty)
        XCTAssertNotNil(session.restoreChatList(snapshot, expectedAccount: nil))
        session.dropCachedChats()
        XCTAssertTrue(session.chats.isEmpty)
        XCTAssertFalse(session.chatsFromCache)
    }

    func testNothingIsSavedBeforeTheServerConfirmedTheList() async throws {
        // The list is not confirmed while the server does not answer it (signing in syncs it at once otherwise).
        bridge.failing["chat_overview"] = "offline"
        let session = try await signedIn()
        XCTAssertNil(session.chatListSnapshot(conversations: []), "unconfirmed lists are never saved")
        XCTAssertNil(ChatListSnapshot.decoded(Data("{\"v\":99}".utf8)))
    }
}
