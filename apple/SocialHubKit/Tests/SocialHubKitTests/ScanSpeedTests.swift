// Marco's decision B and speed after a scan (23 Dec 2026; docs/specs/privacy-architecture.md
// PA-28..PA-31): the one-time key in the QR text, About me from the redemption at once, and the
// owner told the moment a code is used (long-poll), with the next code shown at once.
import XCTest
@testable import SocialHubKit

/// Answers the long-poll: the queued counts first, then waits until cancelled.
private actor WaitAnswers {
    var counts: [Int]
    private(set) var asked: [URL] = []
    init(_ counts: [Int]) { self.counts = counts }
    func next(_ url: URL) async throws -> Data {
        asked.append(url)
        if counts.isEmpty {
            try await Task.sleep(for: .seconds(60))
            throw CancellationError()
        }
        return Data("{\"count\":\(counts.removeFirst())}".utf8)
    }
}

@MainActor
final class ScanSpeedTests: XCTestCase {
    var bridge: FakeBridge!
    var defaults: UserDefaults!

    override func setUp() async throws {
        bridge = FakeBridge()
        defaults = UserDefaults(suiteName: "ScanSpeedTests-\(UUID().uuidString)")!
    }

    func makeSession(profile: String? = "ari") -> LiveSession {
        let store = LocalProfileStore(defaults: defaults)
        if let profile { store.accept(name: profile) }
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        return LiveSession(client: client, profileStore: store, autoPoll: false, sleep: { try await Task.sleep(for: $0) })
    }

    func waitUntil(_ condition: @escaping @MainActor () -> Bool) async {
        for _ in 0..<400 {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(5))
        }
    }

    // MARK: QR text

    func testTheOneTimeKeyRoundTripsInTheQRText() throws {
        let token = "v2.70000000.\(String(repeating: "a", count: 150))"
        let once = String(repeating: "o", count: 42) + "1"
        let link = ConnectionQR.url(token: token, username: "", met: nil, once: once)
        XCTAssertTrue(link.contains("o=\(once)"))
        let code = try XCTUnwrap(ConnectionQR.parse(link))
        XCTAssertEqual(code.once, once)
        XCTAssertNil(code.key, "the long-lived profile key is never in the QR (PA-4)")
        // Anything but a 43-character base64url key is ignored, never sent on.
        XCTAssertNil(ConnectionQR.parse("\(token)#o=short")?.once)
        XCTAssertFalse(ConnectionQR.url(token: token, username: "", once: "not a key").contains("o="))
    }

    // MARK: Helpers

    func testWaitURLAndCount() throws {
        let url = try XCTUnwrap(ScanWatch.waitURL("https://example.org/api/connections/code/wait/w1", after: 3))
        XCTAssertEqual(url.absoluteString, "https://example.org/api/connections/code/wait/w1?after=3")
        XCTAssertEqual(ScanWatch.count(Data("{\"count\":4}".utf8)), 4)
        XCTAssertNil(ScanWatch.count(Data("<html>".utf8)))
    }

    func testTheNoticeNamesTheNewestScannerFromTheirIntroduction() throws {
        let photo = Data([1, 2, 3])
        let rows: JSONValue = [
            ["id": "r1", "direction": "incoming", "created_at": "2026-12-23T10:00:00Z", "sender": ["id": "old"],
             "intro": ["name": "Old"]],
            ["id": "r2", "direction": "incoming", "created_at": "2026-12-23T11:00:00Z", "sender": ["id": "p9"],
             "name": "noa", "intro": ["name": "Noa", "photo": ["mime": "image/jpeg", "data": .string(photo.base64EncodedString())]]],
            ["id": "r3", "direction": "outgoing", "created_at": "2026-12-23T12:00:00Z", "recipient": ["id": "x"]],
        ]
        let notice = try XCTUnwrap(ScanNotice.newest(rows))
        XCTAssertEqual(notice.requestId, "r2")
        XCTAssertEqual(notice.accountId, "p9")
        XCTAssertEqual(notice.name, "Noa")
        XCTAssertEqual(notice.photo, photo)
        XCTAssertNil(ScanNotice.newest([]))
    }

    // MARK: Scanner

    func testRedeemSendsTheOneTimeKeyAndShowsAboutMeAtOnce() async throws {
        let session = makeSession()
        bridge.stubs["connection_redeem"] = ["id": "c1", "state": "accepted",
            "private_profile": ["owner_id": "p9", "version": 2, "shared": ["name": "Noa", "note": "Ask me about night trains"]]]
        bridge.stubs["connection_card_publish"] = ["sent": true]
        let once = String(repeating: "o", count: 42) + "0"
        let code = ConnectionQR.Code(token: "v2.1.\(String(repeating: "a", count: 150))", username: "", once: once)
        let scan = try await session.previewConnection(code)
        try await session.redeemConnection(scan)
        let args = try XCTUnwrap(bridge.args(of: "connection_redeem"))
        XCTAssertEqual(args["once"].string, once)
        XCTAssertEqual(args["card"], false, "the card goes after the profile opened")
        let person = try XCTUnwrap(session.people.first { $0.coreId == "p9" })
        XCTAssertTrue(person.connected)
        XCTAssertEqual(person.privateAbout, "Ask me about night trains")
        XCTAssertFalse(bridge.ops().contains("private_profile_refresh"), "no extra round trip for About me")
        XCTAssertFalse(bridge.ops().contains("connection_card_publish"))
        XCTAssertFalse(bridge.ops().contains("connections"), "the list refreshes after the profile opened")

        await session.finishScannedConnection(scan)
        XCTAssertEqual(bridge.args(of: "connection_card_publish"), ["peer_id": "p9"])
    }

    // MARK: Owner

    func testTheOwnerLeavesCopiesShowsTheKeyAndAdvancesAtOnceAfterAScan() async throws {
        let session = makeSession()
        bridge.qrKey = true
        bridge.stubs["qr_copies_publish"] = ["stored": 8]
        bridge.stubs["connection_code_watch"] = ["watch_id": "w1", "count": 0,
                                                 "url": "https://example.org/api/connections/code/wait/w1"]
        bridge.stubs["peer_cards_publish_new"] = ["sent": 1]
        bridge.requests = [["id": "r2", "state": "accepted", "direction": "incoming", "via": "qr",
                            "created_at": "2026-12-23T11:00:00Z", "sender": ["id": "p9"], "intro": ["name": "Noa"]]]
        let answers = WaitAnswers([1])
        let gate = AsyncStream<Void>.makeStream()
        var scans = 0
        session.onScanned = { scans += 1 }
        // The long-poll answers only once the first code is on screen.
        session.scanWaitFetch = { url in
            for await _ in gate.stream { break }
            return try await answers.next(url)
        }
        let codes = Task { await session.runConnectionCodes() }
        await waitUntil { session.connectionQRText != nil }
        let first = try XCTUnwrap(session.connectionQRText)
        let shown = try XCTUnwrap(ConnectionQR.parse(first))
        XCTAssertEqual(shown.once?.count, 43, "the QR carries the code's one-time key")
        await waitUntil { self.bridge.args(of: "qr_copies_publish") != nil }
        let published = try XCTUnwrap(bridge.args(of: "qr_copies_publish")?["codes"].array)
        XCTAssertEqual(published.first?["once"].string, shown.once)
        XCTAssertEqual(Set(published.compactMap { $0["once"].string }).count, published.count, "a fresh key per code")

        let watch = Task { await session.runScanWatch() }
        gate.continuation.yield()
        await waitUntil { session.scanNotice != nil && session.connectionQRText != first }
        watch.cancel()
        codes.cancel()
        XCTAssertEqual(scans, 1)
        XCTAssertEqual(session.scanNotice?.name, "Noa")
        XCTAssertEqual(session.scanNotice?.accountId, "p9")
        XCTAssertNotEqual(session.connectionQRText, first, "the used code leaves the screen at once")
        XCTAssertEqual(bridge.args(of: "connection_requests"), ["scanned": true, "newest": true])
        let asked = await answers.asked
        XCTAssertEqual(asked.first?.absoluteString, "https://example.org/api/connections/code/wait/w1?after=0")
        await waitUntil { self.bridge.ops().contains("peer_cards_publish_new") }
        XCTAssertTrue(bridge.ops().contains("peer_cards_publish_new"))
    }

    func testAnOpenCodeAsksForScansOnlyWhileTheDeviceIsOnline() async throws {
        let session = makeSession()
        bridge.stubs["connection_code_watch"] = ["watch_id": "w1", "count": 0,
                                                 "url": "https://example.org/api/connections/code/wait/w1"]
        session.scanWaitFetch = { _ in throw URLError(.notConnectedToInternet) }
        var asked = 0
        var online = false
        session.networkAvailable = {
            asked += 1
            return online
        }
        let watch = Task { await session.runScanWatch() }
        await waitUntil { asked >= 2 }
        XCTAssertFalse(bridge.ops().contains("connection_code_watch"), "airplane mode sends nothing")
        online = true
        await waitUntil { self.bridge.ops().contains("connection_code_watch") }
        watch.cancel()
        XCTAssertTrue(bridge.ops().contains("connection_code_watch"), "back online it waits for scans again")
    }

    func testRemoveAndBlockEndsTheConnectionAndClearsTheNotice() async throws {
        let session = makeSession()
        bridge.stubs["connection_remove_block"] = ["removed": true]
        let notice = ScanNotice(requestId: "r2", accountId: "p9", name: "Noa")
        session.scanNotice = notice
        try await session.removeAndBlockScanner(notice)
        XCTAssertEqual(bridge.args(of: "connection_remove_block"), ["id": "p9"])
        XCTAssertNil(session.scanNotice)
    }

    func testTheAlertPushDoesNotSkipACode() async throws {
        let session = makeSession()
        bridge.requests = [["id": "r2", "state": "accepted", "direction": "incoming", "created_at": "2026-12-23T11:00:00Z",
                            "sender": ["id": "p9"], "intro": ["name": "Noa"]]]
        bridge.stubs["peer_cards_publish_new"] = ["sent": 1]
        var scans = 0
        session.onScanned = { scans += 1 }
        await session.scanned()
        XCTAssertEqual(session.scanNotice?.name, "Noa")
        XCTAssertEqual(scans, 0, "only the long-poll advances the code and plays the haptic")
    }
}
