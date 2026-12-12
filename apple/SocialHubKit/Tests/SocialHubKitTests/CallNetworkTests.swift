// A call the network keeps from connecting (docs/specs/calls.md "When a call can't connect";
// Marco, 12 Dec 2026): an answered call that finds no media path ends with a plain reason instead of
// sitting on "Connecting…" or ending as "cancelled", tells the other side why, and stays on screen.
// Mirrors the web's tests/flows/call-network-failure.spec.ts and tests/real/calls.spec.ts.
import Foundation
import XCTest
@testable import SocialHubKit

@MainActor
final class CallNetworkTests: XCTestCase {
    let noSleep: LiveSleep = { _ in await Task.yield() }

    private func signal(_ kind: String, _ extra: [String: JSONValue] = [:]) -> JSONValue {
        var s: [String: JSONValue] = ["kind": .string(kind), "from": "lena:ll", "to": "alice:aa"]
        s.merge(extra) { $1 }
        return ["call_id": "call-1", "conversation_id": "chat", "epoch_id": "e1", "sender_id": "lena", "signal": .object(s)]
    }
    private let live: JSONValue = [["id": "call-1", "conversation_id": "chat", "caller_id": "alice", "media": "audio", "state": "answered"]]

    /// Alice calls; Lena answers. Returns the engine on "Connecting…".
    private func answered(_ core: FakeCallCore, _ media: FakeCallMedia, connectSeconds: Double = 60) async -> CallEngine {
        let engine = CallEngine(core: core, media: { media }, sleep: noSleep)
        engine.connectSeconds = connectSeconds
        await engine.start(chatId: "chat", media: .audio)
        core.poll = ["cursor": 5, "signals": [signal("accept"), signal("answer", ["sdp": "v=0\r\n"])], "calls": live]
        await engine.poll()
        XCTAssertEqual(engine.current?.phase, .connecting)
        return engine
    }

    /// Owner, 12 Dec 2026: the screen stayed until Close after a hang up; it waited for the history
    /// line (and the call summary). "Call ended" shows briefly, then it closes on its own.
    func testAHangUpClosesTheScreenWithoutWaitingForTheHistoryLine() async throws {
        XCTAssertEqual(CallEndedScreen.milliseconds, 1500)
        let core = FakeCallCore()
        let media = FakeCallMedia()
        let engine = await answered(core, media)
        media.onEvent?(.connected)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(engine.current?.phase, .active)
        core.holdRecord = true
        core.poll = ["cursor": 7, "signals": [signal("hangup")], "calls": live]
        let ending = Task { await engine.poll() }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertNil(engine.current, "closed while the history line is still being written")
        core.holdRecord = false
        await ending.value
        XCTAssertEqual(core.ops.last { $0.0 == "call_record" }?.1["outcome"].string, "completed")
    }

    func testTexts() {
        XCTAssertEqual(CallText.end(.networkPeer), "Couldn’t reach the other person’s device: network. Try again in a moment.")
        XCTAssertEqual(CallText.end(.networkServer), "Couldn’t reach the call server: network. Check your connection and try again.")
        XCTAssertTrue(CallEnd.networkPeer.isNetwork)
        XCTAssertFalse(CallEnd.cancelled.isNetwork)
    }

    func testNoMediaPathInTimeEndsWithTheOtherDeviceUnreachable() async throws {
        let core = FakeCallCore()
        let media = FakeCallMedia()
        let engine = await answered(core, media, connectSeconds: 0.05)
        // A relay candidate was gathered: this device reached the relay, the other side didn't.
        media.onEvent?(.candidate(CallCandidate(candidate: "candidate:1 1 udp 1 203.0.113.1 3478 typ relay", sdpMid: "0", sdpMLineIndex: 0)))
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(engine.current?.phase, .ended)
        XCTAssertEqual(engine.current?.ended, .networkPeer)
        // The other side learns why; the server and the history line say "failed".
        XCTAssertEqual(core.signals("hangup").first?["reason"].string, "network")
        XCTAssertEqual(core.ops.last { $0.0 == "call_state" }?.1["reason"].string, "failed")
        XCTAssertEqual(core.ops.last { $0.0 == "call_record" }?.1["outcome"].string, "failed")
        // It stays until closed and offers a voice message.
        XCTAssertTrue(engine.current?.keepsEndedScreen == true)
        XCTAssertEqual(LeaveMessage().offer(engine.current!, now: Date()), .voice)
    }

    func testARelayThisDeviceCannotReachEndsWithTheCallServerUnreachable() async throws {
        let core = FakeCallCore()
        let media = FakeCallMedia()
        let engine = await answered(core, media)
        XCTAssertEqual(media.prepared?.relayOnly, true)
        // Gathering ended without a single relay route (the relay's port is blocked).
        media.onEvent?(.gathered)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(engine.current?.ended, .networkServer)
        XCTAssertEqual(core.signals("hangup").first?["reason"].string, "network")
    }

    func testTheOtherSidesNetworkHangUpShowsTheReasonHere() async throws {
        let core = FakeCallCore()
        let media = FakeCallMedia()
        let engine = await answered(core, media)
        // This device reached the relay: the other side couldn't be reached.
        media.onEvent?(.candidate(CallCandidate(candidate: "candidate:1 1 udp 1 203.0.113.1 3478 typ relay", sdpMid: "0", sdpMLineIndex: 0)))
        try await Task.sleep(for: .milliseconds(20))
        core.poll = ["cursor": 7, "signals": [signal("hangup", ["reason": "network"])], "calls": live]
        await engine.poll()
        XCTAssertEqual(engine.current?.ended, .networkPeer)
        XCTAssertEqual(core.signals("hangup").count, 0, "nothing is sent back")
    }

    func testTheirNetworkHangUpWhileThisDeviceHasNoRelayRouteBlamesTheCallServer() async throws {
        // Their 20 seconds ran out first, but the relay was never reachable from here.
        let core = FakeCallCore()
        let engine = await answered(core, FakeCallMedia())
        core.poll = ["cursor": 7, "signals": [signal("hangup", ["reason": "network"])], "calls": live]
        await engine.poll()
        XCTAssertEqual(engine.current?.ended, .networkServer)
    }

    func testAPersonHangingUpWhileConnectingIsStillCancelled() async throws {
        let core = FakeCallCore()
        let engine = await answered(core, FakeCallMedia())
        core.poll = ["cursor": 7, "signals": [signal("hangup")], "calls": live]
        await engine.poll()
        XCTAssertEqual(engine.current?.ended, .cancelled)
        XCTAssertFalse(engine.current?.keepsEndedScreen == true)
    }

    func testAConnectedCallIsNotEndedByTheTimeout() async throws {
        let core = FakeCallCore()
        let media = FakeCallMedia()
        let engine = await answered(core, media, connectSeconds: 0.1)
        media.onEvent?(.connected)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(engine.current?.phase, .active)
        await engine.hangUp()
        XCTAssertNil(core.signals("hangup").first?["reason"].string)
    }

    func testTheDemoCanFailOnTheNetwork() {
        XCTAssertEqual(DemoCallEngine.Answer(rawValue: "unreachable"), .unreachable)
    }
}
