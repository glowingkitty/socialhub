// Scanning without a guest profile (ScanChats.swift; web tests/real/scan-first-message.spec.ts).
import XCTest
@testable import SocialHubKit

@MainActor
final class ScanChatsTests: XCTestCase {
    private var bridge: FakeBridge!
    private var prefs: PrivatePrefs!
    private var now = Date(timeIntervalSince1970: 1_798_800_000)

    override func setUp() async throws {
        bridge = FakeBridge()
        prefs = PrivatePrefs(file: FileManager.default.temporaryDirectory.appendingPathComponent("scan-\(UUID().uuidString)")
            .appendingPathComponent("prefs.plist"), migrateFrom: nil)
        bridge.stubs["connection_redeem"] = .null
    }

    private func makeSession() -> LiveSession {
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        return LiveSession(client: client, profileStore: LocalProfileStore(defaults: UserDefaults(suiteName: "ScanChatsTests-\(UUID().uuidString)")!),
                           autoPoll: false, sleep: { _ in }, clock: { [unowned self] in self.now })
    }
    private func scanned(text: String = "", at: Date? = nil) -> WaitingScan {
        WaitingScan(personId: "acct:p9", name: "Lena Sommer", text: text, at: at ?? now,
                    ticket: .init(ticket: "preview-ticket", token: "token", peer: ["id": "p9", "username": "noa"]))
    }
    private func settle(_ done: () -> Bool) async {
        for _ in 0..<2_000 where !done() { await Task.yield() }
    }

    func testFirstMessageAsksOnceThenPublishesThePictureBeforeConnecting() async throws {
        let session = makeSession()
        await session.start()
        bridge.sharedPublished = false
        let task = Task { try await session.connectScanned(scanned(text: "Hello"), .send) }
        await settle { session.prompt != nil }
        XCTAssertEqual(session.prompt?.to, ProfileAction(name: "Lena Sommer", kind: .send))
        XCTAssertFalse(bridge.ops().contains("connection_redeem"), "nothing is sent before they introduced themselves")

        session.acceptProfile(name: "Robin", picture: Data([1, 2, 3]))
        let chat = try await task.value
        XCTAssertEqual(chat, "c-new")
        let ops = bridge.ops()
        let connected = try XCTUnwrap(ops.firstIndex(of: "connection_redeem"))
        let online = try XCTUnwrap(ops.firstIndex(of: "guest_connect"))
        let published = try XCTUnwrap(ops.lastIndex(of: "profile_shared_set"))
        XCTAssertTrue(online < published && published < connected, "the encrypted picture is there when they connect")
        XCTAssertEqual(bridge.args(of: "profile_shared_set")?["shared"]["photo"]["data"].string, Data([1, 2, 3]).base64EncodedString())
        XCTAssertEqual(bridge.args(of: "profile_shared_set")?["shared"]["name"].string, "Robin")
        XCTAssertNil(session.guestPicture, "only the encrypted profile keeps it")
    }

    func testInLockdownNoNameIsNeededAndNothingIsAskedTwice() async throws {
        let session = makeSession()
        await session.start()
        session.lockdownOn = true
        let task = Task { try await session.connectScanned(scanned(text: "Hello"), .send) }
        await settle { session.prompt != nil }
        session.acceptProfile(name: "")
        let chat = try await task.value
        XCTAssertEqual(chat, "c-new")
        XCTAssertNil(session.prompt)
        XCTAssertEqual(bridge.args(of: "guest_start"), [:])
    }

    func testClosingTheSheetSendsNothing() async throws {
        let session = makeSession()
        await session.start()
        let task = Task { try await session.connectScanned(scanned(text: "Hello"), .call) }
        await settle { session.prompt != nil }
        session.dismissPrompt()
        do { _ = try await task.value; XCTFail("connected without a profile") }
        catch { XCTAssertEqual(error as? CoreError, .profileRequired) }
        XCTAssertFalse(bridge.ops().contains("guest_connect"))
        XCTAssertFalse(bridge.ops().contains("connection_redeem"))
    }

    func testAnOldScanAsksToScanAgainBeforeAskingWhoTheyAre() async throws {
        let session = makeSession()
        await session.start()
        do { _ = try await session.connectScanned(scanned(at: now.addingTimeInterval(-601)), .send); XCTFail("ticket too old") }
        catch { XCTAssertEqual(CoreErrors.code(error), "connection_code_expired") }
        XCTAssertNil(session.prompt)
    }

    func testWhoWasScannedAndTheTextStayOnTheDevice() throws {
        var waiting = ["acct:p9": scanned(text: "Hello")]
        ScanChats.save(waiting, to: prefs)
        XCTAssertEqual(ScanChats.load(prefs, now: now), waiting)
        XCTAssertNil(ScanChats.load(prefs, now: now.addingTimeInterval(601))["acct:p9"]?.ticket, "the ticket is over")
        XCTAssertEqual(ScanChats.load(prefs, now: now.addingTimeInterval(601))["acct:p9"]?.text, "Hello")
        XCTAssertTrue(ScanChats.load(prefs, now: now.addingTimeInterval(31 * 86_400)).isEmpty)

        let code = try XCTUnwrap(ConnectionQR.parse("https://example.org/connect#c=" + "v2.1." + String(repeating: "a", count: 150)))
        let again = ScannedConnection(code: code, ticket: "new-ticket", peer: ["id": "p9"], hasSharedProfile: false, personId: "acct:p9",
                                      prefill: .init(personId: "acct:p9", name: "Lena", draft: ContactDraft()))
        ScanChats.remember(again, in: &waiting, now: now)
        XCTAssertEqual(waiting["acct:p9"]?.text, "Hello", "scanning again keeps what was written")
        XCTAssertEqual(waiting["acct:p9"]?.ticket?.ticket, "new-ticket")
        ScanChats.save([:], to: prefs)
        XCTAssertNil(prefs.data(forKey: ScanChats.storageKey))
    }

    func testTheChatIsAnOrdinaryOneOutOfTheListUntilSent() {
        var chats: [Conversation] = []
        let id = ScanChats.open(scanned(), in: &chats)
        ScanChats.open(scanned(), in: &chats)
        XCTAssertEqual(chats.count, 1)
        XCTAssertEqual(chats[0].request?.scan, true)
        XCTAssertTrue(RequestChats.listed(chats).isEmpty)
        XCTAssertEqual(RequestChats.listed(chats, openId: id).count, 1)
        RequestChats.sync(outgoing: [], conversations: &chats)
        XCTAssertEqual(chats.count, 1, "syncing requests leaves it alone")
    }
}
