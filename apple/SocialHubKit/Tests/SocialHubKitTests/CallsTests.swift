// Calls (docs/specs/calls.md): the engine against a scripted core and media, mirroring the web's
// tests/real/calls.spec.ts flows (ringing, accept, answered elsewhere, decline, history line) and
// the call screen texts.
import Foundation
import XCTest
@testable import SocialHubKit

@MainActor
final class FakeCallCore: CallCore {
    var ops: [(String, JSONValue)] = []
    var poll: JSONValue = ["cursor": 0, "signals": [], "calls": []]
    var selfId: String? = "alice"
    var startError: Error?
    var callSelfId: String? { selfId }
    func callChat(_ id: String) -> (title: String, personId: String)? { id == "chat" ? ("Lena", "acct:lena") : nil }
    var refreshed: [String] = []
    func callRefreshChat(_ id: String) async { refreshed.append(id) }
    func callOp(_ op: String, _ args: JSONValue) async throws -> JSONValue {
        ops.append((op, args))
        switch op {
        case "call_start":
            if let startError { throw startError }
            return ["id": "call-1", "epoch_id": "e1", "participant": "alice:aa", "ice_servers": [["urls": ["turn:relay"], "username": "u", "credential": "c"]],
                    "relay_required": true, "ring_seconds": 45]
        case "call_keys":
            var media: [String: JSONValue] = [:]
            for p in args["participants"].array ?? [] { media[p.string!] = .string(Data(repeating: 7, count: 32).base64EncodedString()) }
            return ["media": .object(media), "code": ["emoji": ["🐼", "🚲", "🌙", "🔑"], "names": ["panda", "bicycle", "moon", "key"]]]
        case "call_poll":
            let r = poll
            poll = ["cursor": r["cursor"], "signals": [], "calls": r["calls"]]
            return r
        case "call_participant": return ["participant": "bob:bb"]
        case "call_turn": return ["ice_servers": [], "relay_required": false]
        default: return ["ok": true]
        }
    }
    func signals(_ kind: String) -> [JSONValue] {
        ops.filter { $0.0 == "call_signal" && $0.1["signal"]["kind"].string == kind }.map { $0.1["signal"] }
    }
}

@MainActor
final class FakeCallMedia: CallMedia {
    var onEvent: ((CallMediaEvent) -> Void)?
    var microphone = true
    var prepared: (servers: [CallIceServer], relayOnly: Bool, me: String)?
    var keys: [String: Data] = [:]
    var peer: String?
    var remote: String?
    var muted = false
    var closed = false
    func requestMicrophone() async -> Bool { microphone }
    func prepare(iceServers: [CallIceServer], relayOnly: Bool, me: String) throws { prepared = (iceServers, relayOnly, me) }
    func setKey(participant: String, material: Data, index: Int) { keys[participant] = material }
    func setPeer(_ participant: String) { peer = participant }
    func offer() async throws -> String { "v=0\r\na=fingerprint:sha-256 AA:BB\r\n" }
    func answer(offer: String) async throws -> String { remote = offer; return "v=0\r\na=fingerprint:sha-256 CC:DD\r\n" }
    func accept(answer: String) async throws { remote = answer }
    func add(candidate: CallCandidate) async {}
    func setMuted(_ muted: Bool) { self.muted = muted }
    var localDescription: String? { "v=0\r\na=fingerprint:sha-256 AA:BB\r\n" }
    var remoteDescription: String? { remote }
    func relayed() async -> Bool? { true }
    func close() { closed = true }
}

@MainActor
final class CallsTests: XCTestCase {
    let noSleep: LiveSleep = { _ in }

    func testTexts() {
        XCTAssertEqual(CallText.duration(252), "4:12")
        XCTAssertEqual(CallText.duration(3725), "1:02:05")
        XCTAssertEqual(CallText.line(.completed, seconds: 252), "Voice call · 4 min")
        XCTAssertEqual(CallText.line(.completed, seconds: 48), "Voice call · 48 s")
        XCTAssertEqual(CallText.line(.completed, seconds: 3725), "Voice call · 1 h 2 min")
        XCTAssertEqual(CallText.line(.completed, seconds: 3600), "Voice call · 1 h")
        XCTAssertEqual(CallText.line(.cancelled, seconds: 0), "Call cancelled")
        XCTAssertEqual(CallText.line(.declined, seconds: 0), "Declined voice call")
        XCTAssertEqual(CallText.line(.missed, seconds: 0), "Missed voice call")
        XCTAssertEqual(CallText.end(.answeredElsewhere), "Answered on another device")
        XCTAssertEqual(CallText.codeLabel(CallCode(emoji: [], names: ["dog", "moon"])), "Security code: dog, moon")
        XCTAssertEqual(callFingerprint("v=0\r\na=fingerprint:sha-256 ab:cd\r\n"), "AB:CD")
        XCTAssertEqual(CallRecord.received(["outcome": "missed", "seconds": 0, "caller": "lena"], selfId: "alice")?.missed, true)
        XCTAssertEqual(CallRecord.received(["outcome": "completed", "seconds": 9, "caller": "alice"], selfId: "alice")?.outgoing, true)
        XCTAssertNil(CallRecord.received(.null, selfId: "alice"))
        XCTAssertEqual(CallCandidate(["candidate": "candidate:1 1 udp 1 203.0.113.1 1 typ relay", "sdpMid": "0", "sdpMLineIndex": 0])?.sdpMid, "0")
    }

    func testOutgoingCallRingsConnectsAndRecordsTheLine() async throws {
        let core = FakeCallCore()
        let media = FakeCallMedia()
        let engine = CallEngine(core: core, media: { media }, sleep: noSleep)
        await engine.start(chatId: "chat")
        XCTAssertEqual(engine.current?.id, "call-1")
        XCTAssertEqual(engine.current?.phase, .calling)
        // Not met in person: relay only; our own key is set before the offer leaves.
        XCTAssertEqual(media.prepared?.relayOnly, true)
        XCTAssertEqual(media.prepared?.me, "alice:aa")
        XCTAssertNotNil(media.keys["alice:aa"])
        XCTAssertEqual(core.signals("offer").first?["sdp"].string?.hasPrefix("v=0"), true)

        func signal(_ kind: String, _ extra: [String: JSONValue] = [:]) -> JSONValue {
            var s: [String: JSONValue] = ["kind": .string(kind), "from": "lena:ll", "to": "alice:aa"]
            s.merge(extra) { $1 }
            return ["call_id": "call-1", "conversation_id": "chat", "epoch_id": "e1", "sender_id": "lena", "signal": .object(s)]
        }
        let live: JSONValue = [["id": "call-1", "conversation_id": "chat", "caller_id": "alice", "media": "audio", "state": "ringing"]]
        core.poll = ["cursor": 3, "signals": [signal("ringing")], "calls": live]
        await engine.poll()
        XCTAssertEqual(engine.current?.phase, .ringing)
        core.poll = ["cursor": 5, "signals": [signal("accept"), signal("answer", ["sdp": "v=0\r\na=fingerprint:sha-256 CC:DD\r\n"])], "calls": live]
        await engine.poll()
        XCTAssertEqual(engine.current?.phase, .connecting)
        XCTAssertEqual(media.peer, "lena:ll")
        XCTAssertNotNil(media.keys["lena:ll"], "the peer's key decrypts what arrives")
        media.onEvent?(.connected)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(engine.current?.phase, .active)
        XCTAssertEqual(engine.current?.code?.emoji.count, 4)
        XCTAssertEqual(engine.current?.relayed, true)

        engine.toggleMute()
        XCTAssertTrue(media.muted)
        await engine.hangUp()
        XCTAssertEqual(engine.current?.phase, .ended)
        XCTAssertTrue(media.closed)
        XCTAssertEqual(core.signals("hangup").count, 1)
        let record = core.ops.first { $0.0 == "call_record" }?.1
        XCTAssertEqual(record?["outcome"].string, "completed")
        XCTAssertEqual(core.refreshed, ["chat"])
    }

    func testIncomingCallAcceptAndAnsweredElsewhere() async {
        let core = FakeCallCore()
        core.selfId = "bob"
        let media = FakeCallMedia()
        let engine = CallEngine(core: core, media: { media }, sleep: noSleep)
        var rang: CallView?
        engine.onIncoming = { rang = $0 }
        let offer: JSONValue = ["call_id": "call-9", "conversation_id": "chat", "epoch_id": "e1", "sender_id": "lena",
                                "signal": ["kind": "offer", "from": "lena:ll", "sdp": "v=0\r\na=fingerprint:sha-256 AA:BB\r\n"]]
        let ringing: JSONValue = [["id": "call-9", "conversation_id": "chat", "caller_id": "lena", "media": "audio", "state": "ringing"]]
        core.poll = ["cursor": 2, "signals": [offer], "calls": ringing]
        await engine.poll()
        XCTAssertEqual(rang?.title, "Lena")
        XCTAssertEqual(engine.current?.phase, .incoming)
        XCTAssertEqual(core.signals("ringing").count, 1)

        await engine.accept()
        XCTAssertEqual(core.ops.first { $0.0 == "call_state" }?.1["state"].string, "answered")
        XCTAssertEqual(media.peer, "lena:ll")
        XCTAssertEqual(core.signals("answer").first?["to"].string, "lena:ll")
        XCTAssertEqual(media.prepared?.relayOnly, false)

        // A second device of the same account: the call was answered elsewhere.
        let other = FakeCallCore()
        other.selfId = "bob"
        let otherEngine = CallEngine(core: other, media: { FakeCallMedia() }, sleep: noSleep)
        other.poll = ["cursor": 2, "signals": [offer], "calls": ringing]
        await otherEngine.poll()
        XCTAssertEqual(otherEngine.current?.phase, .incoming)
        other.poll = ["cursor": 3, "signals": [], "calls": [["id": "call-9", "conversation_id": "chat", "caller_id": "lena", "media": "audio", "state": "answered"]]]
        await otherEngine.poll()
        XCTAssertEqual(otherEngine.current?.ended, .answeredElsewhere)
    }

    func testDeclineAndNotAllowed() async {
        let core = FakeCallCore()
        core.selfId = "bob"
        let engine = CallEngine(core: core, media: { FakeCallMedia() }, sleep: noSleep)
        core.poll = ["cursor": 1, "signals": [], "calls": [["id": "call-2", "conversation_id": "chat", "caller_id": "lena", "media": "audio", "state": "ringing"]]]
        await engine.poll()
        await engine.decline()
        XCTAssertEqual(engine.current?.ended, .declined)
        XCTAssertEqual(core.ops.first { $0.0 == "call_state" }?.1["reason"].string, "declined")
        XCTAssertNil(core.ops.first { $0.0 == "call_record" }, "the caller writes the line")

        let caller = FakeCallCore()
        caller.startError = CoreError("403: not_connected")
        let refused = CallEngine(core: caller, media: { FakeCallMedia() }, sleep: noSleep)
        await refused.start(chatId: "chat")
        XCTAssertEqual(refused.current?.ended, .notAllowed)

        let noMic = FakeCallMedia()
        noMic.microphone = false
        let silent = CallEngine(core: FakeCallCore(), media: { noMic }, sleep: noSleep)
        await silent.start(chatId: "chat")
        XCTAssertEqual(silent.current?.ended, .microphone)
    }
}
