// Close friend and "Remove connection" from a profile reach the server (LiveRelations.swift).
import Foundation
@testable import SocialHubKit
import XCTest

@MainActor
final class LiveRelationsTests: XCTestCase {
    private func signedIn(_ bridge: FakeBridge) async throws -> LiveSession {
        bridge.connections = [["peer": ["id": "p2", "username": "mika_42"], "close": true]]
        let store = LocalProfileStore(defaults: UserDefaults(suiteName: "LiveRelationsTests-\(UUID().uuidString)")!)
        store.accept(name: "ari")
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let session = LiveSession(client: client, profileStore: store, autoPoll: false, sleep: { _ in try await Task.sleep(for: .milliseconds(20)) })
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        await session.finishBackgroundWork()
        try await session.refreshConnections()
        XCTAssertEqual(session.person("acct:p2")?.connected, true)
        XCTAssertEqual(session.person("acct:p2")?.closeFriend, true)
        return session
    }

    func testTakingSomeoneOffCloseFriendsReachesTheServer() async throws {
        let bridge = FakeBridge()
        let session = try await signedIn(bridge)
        bridge.stubs["connection_close"] = [:]
        bridge.connections = [["peer": ["id": "p2", "username": "mika_42"], "close": false]]
        try await session.setCloseFriend("acct:p2", false)
        XCTAssertEqual(bridge.args(of: "connection_close"), ["id": "p2", "close": false])
        XCTAssertEqual(session.person("acct:p2")?.closeFriend, false)
        XCTAssertEqual(session.person("acct:p2")?.connected, true)
    }

    func testRemovingAConnectionReachesTheServer() async throws {
        let bridge = FakeBridge()
        let session = try await signedIn(bridge)
        bridge.stubs["disconnect"] = [:]
        bridge.connections = []
        try await session.removeConnection("acct:p2")
        XCTAssertEqual(bridge.args(of: "disconnect"), ["id": "p2"])
        XCTAssertNotEqual(session.person("acct:p2")?.connected, true)
    }

    func testASavedRemovalIsNoErrorWhenTheRefreshFails() async throws {
        let bridge = FakeBridge()
        let session = try await signedIn(bridge)
        bridge.stubs["disconnect"] = [:]
        bridge.failing["connections"] = "500: internal"
        try await session.removeConnection("acct:p2")
        XCTAssertEqual(session.person("acct:p2")?.connected, false)
    }

    func testAFailedRemovalChangesNothing() async throws {
        let bridge = FakeBridge()
        let session = try await signedIn(bridge)
        bridge.failing["disconnect"] = "500: internal"
        do {
            try await session.removeConnection("acct:p2")
            XCTFail("the error must reach the person")
        } catch {}
        XCTAssertEqual(session.person("acct:p2")?.connected, true)
    }
}
