// Offline (docs/specs/offline.md): a chat's history renders from this device's encrypted journal
// without the network, and the newest feed is kept for offline viewing
// (web frontend/tests/flows/offline.spec.ts).
import Foundation
@testable import SocialHubKit
import XCTest

@MainActor
final class OfflineCacheTests: XCTestCase {
    let bridge = FakeBridge()

    func signedIn() async throws -> LiveSession {
        let defaults = UserDefaults(suiteName: "OfflineCacheTests-\(UUID().uuidString)")!
        let store = LocalProfileStore(defaults: defaults)
        store.accept(name: "ari")
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let session = LiveSession(client: client, profileStore: store, autoPoll: false, sleep: { _ in })
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        bridge.chatList = [["id": "g1", "sequence": 3]]
        bridge.chatInfo["g1"] = ["kind": "group", "name": "Dinner club", "members": [["id": "me1"], ["id": "p2", "username": "mika_42"]],
                                 "admins": ["me1"], "owner_id": "me1", "photo": false, "version": 1, "live_state": "ready"]
        try await session.refreshChats()
        return session
    }

    static let local: [JSONValue] = [
        ["id": "m1", "sender": "mika_42", "sender_id": "p2", "text": "Table at eight", "created_at": "2026-12-08T01:00:00Z"],
        ["id": "m2", "sender": "mika_42", "sender_id": "p2", "text": "", "created_at": "2026-12-08T01:01:00Z",
         "media": [["kind": "audio", "duration": 3, "waveform": [1, 2], "transcript": ["text": "bring the bread"]]]],
        ["id": "m3", "sender": "mika_42", "sender_id": "p2", "text": "This message was deleted", "deleted": true,
         "created_at": "2026-12-08T01:02:00Z"],
    ]

    func testOfflineTheWholeSavedHistoryShowsNotOnlyDeletedMessages() async throws {
        let session = try await signedIn()
        bridge.localMessages["g1"] = Self.local
        bridge.failing["chat_messages"] = "network_unreachable"
        bridge.failing["group_maintain"] = "network_unreachable"
        do { try await session.readChat("g1"); XCTFail("the network read fails offline") } catch {}
        let messages = session.chat("g1")?.messages ?? []
        XCTAssertEqual(messages.map(\.id), ["m1", "m2", "m3"])
        XCTAssertEqual(messages[0].text, "Table at eight")
        XCTAssertEqual(messages[1].media?.first?.transcript?.text, "bring the bread")
        XCTAssertEqual(messages.filter { $0.details?.deleted == true }.count, 1)
        XCTAssertNil(session.chatReadAt["g1"], "nothing came from the server")
        XCTAssertFalse(bridge.args(of: "chat_messages")?["archive"] == true)
        XCTAssertEqual(bridge.args(of: "chat_messages")?["limit"].int, 40)
    }

    func testBackOnlineTheServerHistoryReplacesTheSavedOneOnce() async throws {
        let session = try await signedIn()
        bridge.localMessages["g1"] = Self.local
        bridge.messages["g1"] = Self.local + [["id": "m4", "sender": "mika_42", "sender_id": "p2", "text": "On my way", "created_at": "2026-12-08T03:00:00Z"]]
        try await session.readChat("g1")
        XCTAssertEqual(session.chat("g1")?.messages.map(\.id), ["m1", "m2", "m3", "m4"])
        XCTAssertNotNil(session.chatReadAt["g1"])
        let localReads = bridge.calls.filter { $0.op == "chat_messages" && $0.args["local"] == true }.count
        try await session.readChat("g1")
        XCTAssertEqual(bridge.calls.filter { $0.op == "chat_messages" && $0.args["local"] == true }.count, localReads,
                       "the journal is read once per chat and launch")
    }

    func testOfflineNotificationCanOpenACachedMessageOutsideTheRestoredList() async throws {
        let session = try await signedIn()
        bridge.localMessages["unlisted-chat"] = Self.local
        bridge.failing["group_info"] = "network_unreachable"
        bridge.failing["chat_messages"] = "network_unreachable"
        session.openChatId = "unlisted-chat"
        let found = try await session.readNotificationChat("unlisted-chat", message: "m1", title: "Test conversation")
        XCTAssertTrue(found)
        XCTAssertEqual(session.chat("unlisted-chat")?.title, "Test conversation")
        XCTAssertEqual(session.chat("unlisted-chat")?.messages.first?.id, "m1")
        XCTAssertNil(session.chatReadAt["unlisted-chat"])
    }

    func testViewOnceUsesTheWriterOpeningWhenReadingAPage() async throws {
        let writer = FakeBridge(), reader = FakeBridge()
        let journal = MemoryJournalStore(record: ["api_url": .string(writer.apiURL)])
        let client = CoreClient(apiURL: writer.apiURL, bridge: writer, journal: journal,
                                masterStore: MemoryMasterKeyStore(master: "test-master"),
                                makeLocalReader: { reader })
        writer.restoreAsGuest = false
        reader.restoreAsGuest = false
        _ = try await client.restoreIfPossible()
        reader.localMessages["g1"] = [["id": "m", "media_expiry": ["status": "unopened"]]]
        writer.localMessages["g1"] = [["id": "m", "media_expiry": ["status": "opened"]]]
        let rows = try await client.cachedChatMessages("g1", account: "me1")
        XCTAssertEqual(rows.first?["media_expiry"]["status"], "opened")
        XCTAssertEqual(writer.args(of: "chat_messages")?["local"], true)
        XCTAssertEqual(writer.args(of: "chat_messages")?["limit"], 40)
    }

    func testACachedPageThatCannotBeReadThrowsInsteadOfReturningEmpty() async throws {
        let writer = FakeBridge(), reader = FakeBridge()
        let client = CoreClient(apiURL: writer.apiURL, bridge: writer, journal: MemoryJournalStore(),
                                masterStore: MemoryMasterKeyStore(), makeLocalReader: { reader })
        do {
            _ = try await client.cachedChatMessages("g1", account: "me1")
            XCTFail("no stored account: unknown, never an empty page")
        } catch is CancellationError {
        }
    }

    func testColdLaunchPublishesThumbnailAndFullChatWithinOneSecondWhileSyncWaits() async throws {
        let first = try await signedIn()
        let snapshot = try XCTUnwrap(first.chatListSnapshot(conversations: []))
        let vault = MemoryChatListVault()
        let defaults = UserDefaults(suiteName: "ColdLaunchTests-\(UUID().uuidString)")!
        let profile = LocalProfileStore(defaults: defaults)
        let journal = MemoryJournalStore(record: ["api_url": .string(bridge.apiURL)])
        let keys = MemoryMasterKeyStore(master: "test-master")
        let writerBridge = FakeBridge()
        writerBridge.restoreAsGuest = false
        writerBridge.failing["profile_image_status"] = "offline"
        let photoStore = ProfileImageStore()
        let writerClient = CoreClient(apiURL: bridge.apiURL, bridge: writerBridge, journal: journal, masterStore: keys)
        let writer = LiveSession(client: writerClient, profileStore: profile, autoPoll: false,
                                 profileImageStore: photoStore, ownPhotoVault: vault)
        let jpeg = Data([1, 2, 3])
        await writer.start()
        _ = try await writer.setProfileImage(.public, PreparedProfilePicture(small: jpeg, medium: jpeg, large: jpeg, width: 1, height: 1))
        await writer.ownPhotoWrite?.value
        XCTAssertNotNil(vault.load())

        let liveBridge = FakeBridge()
        liveBridge.restoreAsGuest = false
        let reader = FakeBridge()
        reader.restoreAsGuest = false
        reader.localMessages["g1"] = Self.local
        let photoReady = expectation(description: "cached profile thumbnail published")
        let chatReady = expectation(description: "full local history published")
        let networkStarted = expectation(description: "background sync entered its network call")
        let network = ColdLaunchNetworkGate()
        liveBridge.beforeCall = { op in
            if op == "chat_overview" {
                networkStarted.fulfill()
                await network.wait()
            } else if op != "device_platform" {
                await network.wait()
            }
        }
        let client = CoreClient(apiURL: bridge.apiURL, bridge: liveBridge, journal: journal, masterStore: keys,
                                makeLocalReader: { reader })
        let launch = LiveSession(client: client, profileStore: profile, autoPoll: false,
                                 profileImageStore: ProfileImageStore(), ownPhotoVault: vault)
        _ = launch.restoreChatList(snapshot, expectedAccount: "me1")
        var stages: [UInt64: UInt64] = [:]
        launch.onDiagnosticEvent = { event, fields in
            guard event == .startup, stages[fields[0]] == nil else { return }
            stages[fields[0]] = fields[2]
            if fields[0] == StartupStage.cachedProfilePhoto.rawValue { photoReady.fulfill() }
            if fields[0] == StartupStage.cachedMessages.rawValue { chatReady.fulfill() }
        }
        let startup = Task { await launch.start() }
        await XCTWaiter.fulfillment(of: [networkStarted], timeout: 1)
        let opening = Task { try? await launch.readChat("g1") }
        await XCTWaiter.fulfillment(of: [photoReady, chatReady], timeout: 1)
        XCTAssertLessThan(stages[StartupStage.cachedProfilePhoto.rawValue] ?? .max, 1_000)
        XCTAssertLessThan(stages[StartupStage.cachedMessages.rawValue] ?? .max, 1_000)
        let restored = launch.currentProfileImage(.public)
        XCTAssertEqual(launch.profileImageStore.data(restored?.path), jpeg)
        XCTAssertEqual(launch.chat("g1")?.messages.map(\.id), ["m1", "m2", "m3"])
        XCTAssertNil(launch.chatReadAt["g1"])
        XCTAssertEqual(reader.ops(), ["chat_reader_restore", "chat_messages"])
        await network.release()
        await startup.value
        await opening.value
        launch.forgetIdentity()
        await launch.ownPhotoWrite?.value
        XCTAssertNil(vault.load())
    }

    func testOfflineWording() {
        let zone = TimeZone(identifier: "Europe/Berlin")!
        let now = ISO8601DateFormatter().date(from: "2026-12-08T03:00:00Z")!
        let asOf = ISO8601DateFormatter().date(from: "2026-12-08T01:31:00Z")!
        XCTAssertEqual(OfflineNotice.chat(asOf: asOf, now: now, timeZone: zone), "You\u{2019}re offline \u{00B7} showing messages as of 02:31")
        XCTAssertEqual(OfflineNotice.chat(asOf: asOf.addingTimeInterval(-86_400), now: now, timeZone: zone),
                       "You\u{2019}re offline \u{00B7} showing messages as of 7 Dec, 02:31")
        XCTAssertEqual(OfflineNotice.chat(asOf: nil), "You\u{2019}re offline \u{00B7} showing saved messages")
        XCTAssertEqual(OfflineNotice.feed, "You\u{2019}re offline \u{00B7} this may be out of date")
    }

    func post(_ index: Int) -> Post {
        var post = Post(id: "p\(index)", authorId: "acct:p2", text: "Post \(index)", time: "", audience: "met", liked: false, likes: 0, comments: [])
        post.live = true
        return post
    }

    func testTheFeedKeepsOnlyTheNewestTenPostsWithTheirCardMedia() throws {
        let posts = (0..<14).map(post)
        let photo = LivePostMedia(index: 0, mime: "image/jpeg", size: 1, preview: true, feed: true)
        let items = Dictionary(uniqueKeysWithValues: posts.map { ($0.id, [photo]) })
        // A whole second: the snapshot is stored with ISO 8601 seconds, so a fractional "now" would not round-trip.
        let snapshot = FeedSnapshot.make(account: "me1", now: Date(timeIntervalSince1970: 1_800_000_000),
                                         posts: posts, events: [], spaces: [], mediaItems: items, people: [],
                                         media: { id, _, part in Data("\(id)-\(part.rawValue)".utf8) })
        XCTAssertEqual(snapshot.posts.map(\.id), (0..<10).map { "p\($0)" })
        XCTAssertNil(snapshot.mediaItems["p12"], "older posts leave the device")
        XCTAssertEqual(snapshot.media[FeedSnapshot.mediaKey("p0", 0, .thumb)], Data("p0-thumb".utf8))
        XCTAssertEqual(FeedSnapshot.decoded(try snapshot.encoded()), snapshot)
    }

    func testTheFeedRestoresSmallAuthorThumbnailsOnlyForItsAccount() async throws {
        let session = try await signedIn()
        let author = LivePerson(id: "acct:p2", coreId: "p2", username: "mika_42", name: "Mika",
                                connected: false, closeFriend: false, pictureAi: true)
        let bytes = Data([1, 2, 3])
        let snapshot = FeedSnapshot.make(account: "me1", posts: [post(1)], events: [], spaces: [],
                                         mediaItems: [:], people: [author], picture: { _ in bytes },
                                         pictureKey: { _ in "public:2" },
                                         media: { _, _, _ in nil })
        XCTAssertEqual(snapshot.people.first?.picture, bytes)
        var other = snapshot
        other.account = "someone-else"
        XCTAssertFalse(session.restoreFeed(other))
        XCTAssertNil(session.person(author.id)?.picture)
        XCTAssertTrue(session.restoreFeed(snapshot))
        XCTAssertEqual(session.profileImageStore.data(session.person(author.id)?.picture), bytes)
        XCTAssertEqual(session.person(author.id).flatMap(session.profileThumbnailKey), "public:2")
        let oversized = FeedSnapshot.make(account: "me1", posts: [post(1)], events: [], spaces: [],
                                          mediaItems: [:], people: [author],
                                          picture: { _ in Data(count: FeedSnapshot.avatarLimit + 1) },
                                          media: { _, _, _ in nil })
        XCTAssertNil(oversized.people.first?.picture)
    }

    func testARestoredFeedIsOnlyThisAccountsAndOnlyBeforeTheNetworkAnswers() async throws {
        let session = try await signedIn()
        let other = FeedSnapshot.make(account: "someone-else", posts: [post(1)], events: [], spaces: [], mediaItems: [:], people: [],
                                      media: { _, _, _ in nil })
        XCTAssertFalse(session.restoreFeed(other))
        XCTAssertNil(session.posts)
        let mine = FeedSnapshot.make(account: "me1", posts: [post(1)], events: [], spaces: [], mediaItems: [:], people: [],
                                     media: { _, _, _ in nil })
        XCTAssertTrue(session.restoreFeed(mine))
        XCTAssertEqual(session.posts?.map(\.id), ["p1"])
        XCTAssertFalse(session.restoreFeed(mine), "a loaded feed is never replaced by the cache")
    }
}

private actor ColdLaunchNetworkGate {
    private var released = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if released { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func release() {
        released = true
        for waiter in waiters { waiter.resume() }
        waiters = []
    }
}
