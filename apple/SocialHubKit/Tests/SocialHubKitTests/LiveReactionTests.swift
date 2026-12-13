import XCTest
@testable import SocialHubKit

@MainActor
final class LiveReactionTests: XCTestCase {
    func testPendingReactionAppearsBeforeSyncAndRollsBackOnFailure() async throws {
        let bridge = FakeBridge()
        let store = LocalProfileStore(defaults: UserDefaults(suiteName: "LiveReactionTests-\(UUID().uuidString)")!)
        store.accept(name: "ari")
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let session = LiveSession(client: client, profileStore: store, autoPoll: false, sleep: { _ in })
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        let fixtures = try SocialHubKitTests.fixtures()
        let chat = try XCTUnwrap(fixtures.conversations.first(where: { $0.id == "christopher" }))
        let message = try XCTUnwrap(chat.messages.first)
        let gate = ReactionGate()
        bridge.failing["chat_message_action"] = "offline"
        bridge.beforeCall = { op in
            if op == "chat_message_action" { await gate.wait() }
        }

        let send = Task { try await session.messageAction(.react(message.id, "❤️", true), in: chat.id) }
        await gate.entered()
        let shown = session.applyingPendingReactions(to: chat).messages.first
        XCTAssertEqual(shown?.details?.reactions?.first?.emoji, "❤️")
        XCTAssertEqual(shown?.details?.reactions?.first?.mine, true)
        XCTAssertNil(chat.messages.first?.details?.reactions)
        await gate.release()
        do {
            try await send.value
            XCTFail("The offline operation should fail")
        } catch {
            XCTAssertEqual(bridge.args(of: "chat_message_action")?["action"]["emoji"].string, "❤️")
        }
        XCTAssertEqual(session.applyingPendingReactions(to: chat), chat)
    }
}

private actor ReactionGate {
    private var completion: CheckedContinuation<Void, Never>?
    private var observers: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        await withCheckedContinuation { pending in
            completion = pending
            for observer in observers { observer.resume() }
            observers.removeAll()
        }
    }

    func entered() async {
        if completion != nil { return }
        await withCheckedContinuation { observers.append($0) }
    }

    func release() {
        completion?.resume()
        completion = nil
    }
}
