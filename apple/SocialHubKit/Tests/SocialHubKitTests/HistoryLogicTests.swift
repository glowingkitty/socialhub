// Device-owned chat history (docs/specs/chat-history.md): the wording, the core's JSON, the live
// ops' arguments, the demo's stand-in, the new-device prompt, the order of journal commits before
// acknowledgements and transfer completion, and the native media cap.
// Web: frontend/tests/flows/chat-history.spec.ts, frontend/tests/components/chat-history-previews.spec.ts.
import XCTest
@testable import SocialHubKit

final class HistoryCopyTests: XCTestCase {
    func testWordingMatchesTheWeb() {
        XCTAssertEqual(HistoryCopy.title, "Chat history")
        XCTAssertEqual(HistoryCopy.fileMake, "Save a backup file")
        XCTAssertEqual(HistoryCopy.cloudSwitch, "Keep an encrypted backup on our server")
        XCTAssertEqual(HistoryCopy.restored(1), "Added 1 message.")
        XCTAssertEqual(HistoryCopy.restored(128), "Added 128 messages.")
        XCTAssertEqual(HistoryCopy.moved(1), "1 message moved to this device.")
        XCTAssertEqual(HistoryCopy.moved(128), "128 messages moved to this device.")
        XCTAssertEqual(HistoryCopy.sent(to: "ipad"), "History sent to the iPad.")
        XCTAssertEqual(HistoryCopy.approveLabel(HistoryTransferRequest(id: "t", platform: "ipad", code: "482 913")),
                       "Send history to the iPad, code 482 913")
        XCTAssertEqual(HistoryCopy.bannerText, "Bring your chat history to this device from another device or a backup.")
    }

    func testPlatformNames() {
        XCTAssertEqual(HistoryCopy.platformName("iphone"), "iPhone")
        XCTAssertEqual(HistoryCopy.platformName("mac"), "Mac")
        XCTAssertEqual(HistoryCopy.platformName("watch"), "Apple Watch")
        XCTAssertEqual(HistoryCopy.platformName("tui"), "Terminal")
        XCTAssertEqual(HistoryCopy.platformName("web-firefox"), "Browser")
        XCTAssertEqual(HistoryCopy.platformName("unknown"), "New device")
    }

    func testErrorsMatchTheWeb() {
        XCTAssertEqual(HistoryCopy.error(CoreError("chat_backup_unlock_failed")), "That backup key doesn’t open this backup.")
        XCTAssertEqual(HistoryCopy.error(CoreError("invalid_chat_backup")), "That file isn’t a SocialHub backup.")
        XCTAssertEqual(HistoryCopy.error(CoreError("413: history_quota_exceeded")),
                       "Your history is larger than the 100 MB cloud limit. Save a backup file instead.")
        XCTAssertEqual(HistoryCopy.error(CoreError("404: no_cloud_backup")), "There is no cloud backup yet.")
        XCTAssertEqual(HistoryCopy.error(CoreError("409: transfer_closed")), "That request was already answered or expired.")
        XCTAssertEqual(HistoryCopy.error(CoreError("offline")), "That didn’t work. Check your connection and try again.")
    }

    func testKeyConfirmationAndLines() {
        let key = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJK-_Q9z"
        XCTAssertTrue(HistoryCopy.keyConfirmed(key, typed: "_Q9z"))
        XCTAssertFalse(HistoryCopy.keyConfirmed(key, typed: "_q9z"), "case-sensitive like the key")
        XCTAssertFalse(HistoryCopy.keyLooksComplete("short"))
        XCTAssertTrue(HistoryCopy.keyLooksComplete(key))
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(HistoryCopy.fileLine(nil, now: now), "No backup file yet.")
        XCTAssertEqual(HistoryCopy.fileLine(HistoryBackupStatus(localAt: now), now: now), "Last backup file: today")
        XCTAssertEqual(HistoryCopy.cloudLine(.init(at: now, bytes: 1_840_000), limit: 100_000_000, now: now),
                       "Last cloud backup: today · 1.8 MB of 100 MB")
        XCTAssertEqual(HistoryCopy.fileName(now), "SocialHub chat backup 2027-01-15.shbackup")
    }

    func testCoreJSON() throws {
        let status = HistoryBackupStatus(["backup": ["size": 2048, "published_at": "2026-12-11T10:00:00Z"],
                                          "local_at": 1_800_000_000_000, "has_key": true, "cloud_on": false,
                                          "limits": ["messages": 100_000_000, "media": 1_000_000_000]])
        XCTAssertEqual(status.cloud?.bytes, 2048)
        XCTAssertTrue(status.cloudOn, "a cloud backup counts as on (web backupStatus)")
        XCTAssertEqual(status.localAt, Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertTrue(status.hasKey)
        XCTAssertEqual(status.limit, 100_000_000)
        let none = HistoryBackupStatus(["backup": .null, "local_at": .null, "has_key": false, "cloud_on": false, "limits": ["messages": 5]])
        XCTAssertNil(none.cloud)
        XCTAssertFalse(none.cloudOn)
        XCTAssertNil(none.localAt)

        XCTAssertEqual(OwnHistoryTransfer(["status": "requested", "code": "305 771"]), .requested(code: "305 771"))
        XCTAssertEqual(OwnHistoryTransfer(["status": "approved", "code": "305 771"]), .requested(code: "305 771"),
                       "approved still waits for the import")
        XCTAssertEqual(OwnHistoryTransfer(["status": "declined", "code": "305 771"]), .declined(code: "305 771"))
        XCTAssertEqual(OwnHistoryTransfer(["status": "imported", "messages": 4]), .complete(messages: 4))
        XCTAssertEqual(OwnHistoryTransfer(["status": "complete", "messages": 4]), .complete(messages: 4))
        XCTAssertEqual(OwnHistoryTransfer(["status": "expired"]), .expired)
        XCTAssertEqual(OwnHistoryTransfer(["status": "none"]), .none)

        let request = try XCTUnwrap(HistoryTransferRequest(["id": "t1", "platform": "iphone", "code": "123 456",
                                                            "created_at": "2026-12-11T10:00:00Z"]))
        XCTAssertEqual(request.platform, "iphone")
        XCTAssertNotNil(request.createdAt)
        XCTAssertNil(HistoryTransferRequest(["platform": "iphone"]))
    }

    func testPromptIsKeptUntilChosenOrClosed() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "HistoryPrompt-\(UUID().uuidString)"))
        XCTAssertFalse(HistoryLogic.promptDue(defaults))
        HistoryLogic.setPromptDue(true, defaults)
        XCTAssertTrue(HistoryLogic.promptDue(defaults))
        XCTAssertEqual(defaults.string(forKey: "socialhub-history-setup"), "due", "same key and value as the web")
        HistoryLogic.setPromptDue(false, defaults)
        XCTAssertFalse(HistoryLogic.promptDue(defaults))
        XCTAssertEqual(HistoryLogic.newDeviceOps, ["login", "passkey_login_finish", "pairing_finish", "password_login",
                                                   "password_login_code", "recover", "authenticator_login"])
    }
}

@MainActor
final class DemoHistoryTests: XCTestCase {
    func testBackupFileRestoreCloudAndNewDevices() async throws {
        let demo = DemoHistory()
        var status = try await demo.status()
        XCTAssertFalse(status.hasKey)
        XCTAssertNil(status.localAt)

        do { _ = try await demo.backupKey(create: false); XCTFail("no key yet") } catch {}
        let key = try await demo.backupKey(create: true)
        XCTAssertTrue(key.created)
        XCTAssertEqual(key.key.count, 43)
        XCTAssertNil(key.key.rangeOfCharacter(from: CharacterSet(charactersIn: "+/=")), "base64url like the core")
        let again = try await demo.backupKey(create: true)
        XCTAssertEqual(again, HistoryBackupKey(key: key.key, created: false), "shown once")

        let file = try await demo.backupFile()
        status = try await demo.backupSaved()
        XCTAssertNotNil(status.localAt)

        do {
            _ = try await demo.restoreFile(file, key: String(repeating: "A", count: 43))
            XCTFail("a wrong key opens nothing")
        } catch {
            XCTAssertEqual(HistoryCopy.error(error), "That backup key doesn’t open this backup.")
        }
        do {
            _ = try await demo.restoreFile(Data("not a backup".utf8), key: key.key)
            XCTFail("not a backup")
        } catch {
            XCTAssertEqual(HistoryCopy.error(error), "That file isn’t a SocialHub backup.")
        }
        let restored = try await demo.restoreFile(file, key: " \(key.key) ")
        XCTAssertEqual(restored, 128)

        do { _ = try await demo.restoreCloud(key: key.key); XCTFail("no cloud backup yet") } catch {
            XCTAssertEqual(HistoryCopy.error(error), "There is no cloud backup yet.")
        }
        status = try await demo.cloudUpload(withMedia: nil)
        XCTAssertTrue(status.cloudOn)
        XCTAssertEqual(status.cloud?.bytes, 1_840_000)
        let fromCloud = try await demo.restoreCloud(key: key.key)
        XCTAssertEqual(fromCloud, 128)
        status = try await demo.cloudOff()
        XCTAssertFalse(status.cloudOn)
        XCTAssertNil(status.cloud)

        let asking = try await demo.transferRequests()
        XCTAssertEqual(asking.map(\.code), ["482 913"])
        try await demo.approveTransfer(asking[0].id)
        let left = try await demo.transferRequests()
        XCTAssertTrue(left.isEmpty)
    }

    func testOwnTransferIsApprovedOnTheSecondLook() async throws {
        let demo = DemoHistory()
        let asked = try await demo.requestTransfer()
        XCTAssertEqual(asked, .requested(code: "305 771"))
        let first = try await demo.transferStatus()
        XCTAssertEqual(first, .requested(code: "305 771"))
        let second = try await demo.transferStatus()
        XCTAssertEqual(second, .complete(messages: 128))
        try await demo.cancelTransfer()
        let reset = try await demo.transferStatus()
        XCTAssertEqual(reset, .none)
    }
}

@MainActor
final class LiveHistoryTests: XCTestCase {
    private func signedIn() async throws -> (LiveSession, FakeBridge) {
        let bridge = FakeBridge()
        let store = LocalProfileStore(defaults: UserDefaults(suiteName: "LiveHistoryTests-\(UUID().uuidString)")!)
        store.accept(name: "ari")
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let session = LiveSession(client: client, profileStore: store, autoPoll: false, sleep: { _ in })
        var due = 0
        session.onHistorySetupDue = { due += 1 }
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        XCTAssertEqual(due, 1, "a log in on this device offers to bring the history (web NEW_DEVICE_OPS)")
        return (session, bridge)
    }

    func testOpsSendTheWebWorkersArguments() async throws {
        let (session, bridge) = try await signedIn()
        let history = LiveHistory(session: session)
        bridge.stubs["chat_backup_status"] = ["backup": .null, "local_at": .null, "has_key": false, "cloud_on": false,
                                              "limits": ["messages": 100_000_000]]
        let status = try await history.status()
        XCTAssertNil(status.cloud)

        bridge.stubs["chat_backup_key"] = ["key": "k", "created": true]
        let key = try await history.backupKey(create: true)
        XCTAssertEqual(bridge.args(of: "chat_backup_key")?["create"], .bool(true))
        XCTAssertTrue(key.created)

        bridge.stubs["chat_backup_restore"] = ["restored": 3, "floors_applied": 0]
        let added = try await history.restoreFile(Data([1, 2, 3]), key: "  the-key \n")
        XCTAssertEqual(added, 3)
        XCTAssertEqual(bridge.args(of: "chat_backup_restore")?["key"], "the-key", "trimmed like the web")
        XCTAssertEqual(bridge.calls.last { $0.op == "chat_backup_restore" }?.bytes, Data([1, 2, 3]))

        bridge.stubs["chat_backup_restore_cloud"] = ["restored": 0, "floors_applied": 1]
        let none = try await history.restoreCloud(key: "the-key")
        XCTAssertEqual(none, 0)

        bridge.stubs["history_transfer_requests"] = [["id": "t1", "platform": "ipad", "code": "482 913", "created_at": "2026-12-11T10:00:00Z"]]
        let requests = try await history.transferRequests()
        XCTAssertEqual(requests.first?.code, "482 913")
        bridge.stubs["history_transfer_approve"] = ["status": "approved"]
        try await history.approveTransfer("t1")
        XCTAssertEqual(bridge.args(of: "history_transfer_approve")?["id"], "t1")
        bridge.stubs["history_transfer_decline"] = ["status": "declined"]
        try await history.declineTransfer("t2")
        XCTAssertEqual(bridge.args(of: "history_transfer_decline")?["id"], "t2")

        bridge.stubs["history_transfer_request"] = ["status": "requested", "code": "305 771"]
        let own = try await history.requestTransfer()
        XCTAssertEqual(own, .requested(code: "305 771"))
        bridge.stubs["history_transfer_import"] = ["status": "approved", "code": "305 771"]
        let waiting = try await history.transferStatus()
        XCTAssertEqual(waiting, .requested(code: "305 771"))
        bridge.stubs["history_transfer_cancel"] = [:]
        try await history.cancelTransfer()
        XCTAssertTrue(bridge.ops().contains("history_transfer_cancel"))
        XCTAssertFalse(bridge.ops().contains("history_requests"), "no unapproved history is served")
        XCTAssertFalse(bridge.ops().contains("history_export"))
    }
}

/// Records the order of core calls and journal writes (CoreClient's after-commit steps).
final class OrderBridge: CoreBridge, @unchecked Sendable {
    let lock = NSLock()
    var events: [String] = []
    var pendingAcks = 1
    var failAck = false
    private var dirty = false

    func call(_ op: String, _ args: JSONValue, bytes: Data?) async throws -> JSONValue {
        try lock.withLock {
            events.append("call \(op)")
            dirty = true
            switch op {
            case "history_transfer_import": return ["id": "t1", "status": "imported", "messages": 4]
            case "history_transfer_complete": return ["status": "complete", "messages": 4]
            case "message_schedule_prepare": return ["id": "scheduled"]
            case "message_schedule_commit": return ["id": args["id"], "status": "scheduled"]
            case "relay_ack":
                if failAck { throw CoreError("offline") }
                pendingAcks = 0
                return ["acked": 1]
            default: return [:]
            }
        }
    }
    func relayAckPending() async -> Bool { lock.withLock { events.append("pending?"); return pendingAcks > 0 } }
    func restore(record: JSONValue, master: String) async throws -> JSONValue { [:] }
    func takeJournal() async -> JSONValue? {
        lock.withLock {
            guard dirty else { return nil }
            dirty = false
            return ["api_url": "https://example.org/api", "n": .number(Double(events.count))]
        }
    }
    func master() async -> String? { "master" }
    func chatFile(chat: String, message: String) async throws -> Data { Data() }
    func postMedia(post: String, index: Int, part: String) async throws -> Data { Data() }
    func contactPhoto(id: String) async throws -> Data { Data() }
    func profileImage(person: String, kind: String, size: String) async throws -> Data { Data() }
    func profileBackground(person: String, kind: String, size: String) async throws -> Data { Data() }
    func groupPhoto(chat: String, size: String) async throws -> Data { Data() }
    func chatMedia(chat: String, message: String, index: Int, part: String) async throws -> Data { Data() }
    func chatBackupFile() async throws -> Data { lock.withLock { events.append("backup file"); dirty = true; return Data("sealed".utf8) } }
}

/// A journal that writes its saves into the bridge's event list.
final class OrderJournal: JournalStore, @unchecked Sendable {
    let bridge: OrderBridge
    init(_ bridge: OrderBridge) { self.bridge = bridge }
    func load() throws -> JSONValue? { nil }
    func save(_ record: JSONValue) throws { bridge.lock.withLock { bridge.events.append("commit") } }
    func clear() throws {}
}

final class HistoryCommitOrderTests: XCTestCase {
    func testScheduledPacketUploadsOnlyAfterTheJournalCommit() async throws {
        let bridge = OrderBridge()
        bridge.pendingAcks = 0
        let client = CoreClient(apiURL: "https://example.org/api", bridge: bridge,
                                journal: OrderJournal(bridge), masterStore: MemoryMasterKeyStore())
        let result = try await client.call("message_schedule_prepare")
        XCTAssertEqual(result["status"], "scheduled")
        XCTAssertEqual(bridge.events, [
            "call message_schedule_prepare", "commit", "call message_schedule_commit", "commit", "pending?",
        ])
    }

    func testAcksAndTransferCompletionOnlyAfterTheJournalCommit() async throws {
        let bridge = OrderBridge()
        let client = CoreClient(apiURL: "https://example.org/api", bridge: bridge, journal: OrderJournal(bridge), masterStore: MemoryMasterKeyStore())
        let result = try await client.call("history_transfer_import")
        XCTAssertEqual(result["status"], "complete", "the caller sees the completed transfer")
        XCTAssertEqual(bridge.events, [
            "call history_transfer_import", "commit",
            "call history_transfer_complete", "commit",
            "pending?", "call relay_ack", "commit",
        ])
    }

    func testNothingIsAcknowledgedWhenNothingWaits() async throws {
        let bridge = OrderBridge()
        bridge.pendingAcks = 0
        let client = CoreClient(apiURL: "https://example.org/api", bridge: bridge, journal: OrderJournal(bridge), masterStore: MemoryMasterKeyStore())
        _ = try await client.call("chat_sync")
        XCTAssertEqual(bridge.events, ["call chat_sync", "commit", "pending?"])
    }

    func testAFailedAckKeepsTheResultAndStaysPending() async throws {
        let bridge = OrderBridge()
        bridge.failAck = true
        let client = CoreClient(apiURL: "https://example.org/api", bridge: bridge, journal: OrderJournal(bridge), masterStore: MemoryMasterKeyStore())
        let result = try await client.call("chat_sync")
        XCTAssertEqual(result, [:])
        XCTAssertEqual(bridge.events, ["call chat_sync", "commit", "pending?", "call relay_ack", "commit"])
        XCTAssertEqual(bridge.pendingAcks, 1, "the next call tries again; the server keeps the packet until then")
    }

    func testTheBackupFileTimeIsCommittedBeforeTheFileIsHandedOut() async throws {
        let bridge = OrderBridge()
        let client = CoreClient(apiURL: "https://example.org/api", bridge: bridge, journal: OrderJournal(bridge), masterStore: MemoryMasterKeyStore())
        let file = try await client.chatBackupFile()
        XCTAssertEqual(file, Data("sealed".utf8))
        XCTAssertEqual(bridge.events, ["backup file", "commit"])
    }
}

final class MediaCacheCapTests: XCTestCase {
    private let gb = MediaCacheCap.gb

    func testChoicesAndTheFreeSpaceBound() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "MediaCap-\(UUID().uuidString)"))
        XCTAssertEqual(MediaCacheCap.load(defaults), 10, "10 GB to start")
        MediaCacheCap.save(20, defaults)
        XCTAssertEqual(MediaCacheCap.load(defaults), 20)
        MediaCacheCap.save(7, defaults)
        XCTAssertEqual(MediaCacheCap.load(defaults), 10, "only the offered sizes")
        XCTAssertEqual(MediaCacheCap.effective(chosenGB: 10, used: 0, free: nil), 10 * gb)
        XCTAssertEqual(MediaCacheCap.effective(chosenGB: 10, used: 1 * gb, free: 5 * gb), 4 * gb, "media kept plus free space after the reserve")
        XCTAssertEqual(MediaCacheCap.effective(chosenGB: 10, used: 3 * gb, free: 1 * gb), 3 * gb, "never asks to grow past the free space")
        XCTAssertEqual(MediaCacheCap.effective(chosenGB: 1, used: 0, free: 500 * gb), 1 * gb)
        XCTAssertEqual(MediaCacheCap.effective(chosenGB: 50, used: 10 * gb, free: 44 * gb), 50 * gb)
        XCTAssertEqual(MediaSyncLogic.format(50 * gb), "50 GB")
        XCTAssertEqual(MediaCacheCap.Copy.choice(10), "10 GB")
    }

    func testOldestMediaGoesFirstAndRecentStays() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let day: TimeInterval = 86_400
        let store = [
            (file: MediaSyncLogic.StoredFile(chat: "c", message: "old", index: 0, part: "thumb", size: Int(gb / 2), kind: .image, at: now - 30 * day), stored: now - 20 * day),
            (file: MediaSyncLogic.StoredFile(chat: "c", message: "old", index: 0, part: "full", size: Int(gb / 2), kind: .image, at: now - 30 * day), stored: now - 20 * day),
            (file: MediaSyncLogic.StoredFile(chat: "c", message: "opened", index: 0, part: "full", size: Int(gb), kind: .video, at: now - 40 * day), stored: now - 60),
            (file: MediaSyncLogic.StoredFile(chat: "c", message: "opened", index: 0, part: "feed", size: Int(gb), kind: .video, at: now - 40 * day), stored: now - 60),
            (file: MediaSyncLogic.StoredFile(chat: "c", message: "mid", index: 0, part: "full", size: Int(gb), kind: .file, at: now - 10 * day), stored: now - 9 * day),
            (file: MediaSyncLogic.StoredFile(chat: "c", message: "new", index: 0, part: "full", size: Int(gb), kind: .audio, at: now - 1 * day), stored: now - day),
        ]
        let items = MediaCacheCap.items(store)
        XCTAssertEqual(items.count, 4)
        XCTAssertEqual(items.first { $0.message == "old" }?.size, 1 * gb, "every size of an item together")
        XCTAssertTrue(MediaCacheCap.evictions(items, cap: 5 * gb, now: now).isEmpty, "under the cap nothing goes")
        let out = MediaCacheCap.evictions(items, cap: 3 * gb, now: now)
        XCTAssertEqual(out.map(\.message), ["old", "mid"], "oldest first; something just opened stays even when older")
    }
}

/// Photos and files in the cloud backup: newest first, one per item, within the item limit and
/// the 1 GB cap; the status and the demo match the web.
final class HistoryBackupMediaTests: XCTestCase {
    private func item(_ message: String, _ size: Int, daysAgo: Double, index: Int = 0) -> BackupMediaCandidate {
        BackupMediaCandidate(chat: "c", message: message, index: index, size: size, kind: .image,
                             at: Date(timeIntervalSince1970: 1_800_000_000 - daysAgo * 86_400))
    }

    func testNewestFirstUntilTheCap() {
        // One item is at most 100 MB (HistoryLogic.mediaItemLimit); these are 40 MB each.
        let mb40 = 40_000_000
        let picked = HistoryLogic.backupMedia([
            item("old", mb40, daysAgo: 30),
            item("new", mb40, daysAgo: 1),
            item("mid", mb40, daysAgo: 10),
            item("new", mb40, daysAgo: 1),                     // the same item twice
            item("huge", 200 * 1024 * 1024, daysAgo: 0),       // over the item limit
        ], cap: 130_000_000, used: 2_000_000)
        XCTAssertEqual(picked.map(\.message), ["new", "mid", "old"])
        let tight = HistoryLogic.backupMedia([item("old", mb40, daysAgo: 30), item("new", mb40, daysAgo: 1),
                                              item("small", 1_000, daysAgo: 40)], cap: 50_000_000, used: 2_000_000)
        XCTAssertEqual(tight.map(\.message), ["new", "small"], "a later smaller one still fits")
    }

    @MainActor func testStatusCopyAndDemo() async throws {
        let status = HistoryBackupStatus(try JSONValue.parse("""
        {"backup":{"size":1840000,"total_bytes":185840000,"published_at":"2026-12-10T10:00:00Z","with_media":true,
          "media":{"count":12,"bytes":184000000}},"cloud_on":true,"has_key":true,"local_at":null,
         "limits":{"messages":100000000,"media":1000000000}}
        """))
        XCTAssertTrue(status.withMedia)
        XCTAssertEqual(status.activeLimit, 1_000_000_000)
        XCTAssertEqual(status.cloud?.mediaCount, 12)
        XCTAssertEqual(HistoryCopy.capText(1_000_000_000), "1 GB")
        XCTAssertEqual(HistoryCopy.capText(100_000_000), "100 MB")
        XCTAssertEqual(HistoryCopy.mediaSwitch, "Include photos and files")
        XCTAssertTrue(HistoryCopy.mediaLine(count: 12, bytes: 184_000_000).hasPrefix("Photos and files: 12 · "))

        let demo = DemoHistory()
        _ = try await demo.backupKey(create: true)
        var now = try await demo.cloudUpload(withMedia: true)
        XCTAssertEqual(now.cloud?.mediaCount, DemoHistory.mediaCount)
        now = try await demo.cloudUpload(withMedia: nil)
        XCTAssertTrue(now.withMedia, "nil keeps the choice")
        now = try await demo.cloudUpload(withMedia: false)
        XCTAssertEqual(now.cloud?.mediaCount, 0)
    }
}
