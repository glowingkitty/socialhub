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
    /// What `call_keys` answers (the core says true: keys exist only for hybrid chats).
    var postQuantum = true
    var callSelfId: String? { selfId }
    func callChat(_ id: String) -> (title: String, personId: String)? { id == "chat" ? ("Lena", "acct:lena") : nil }
    var refreshed: [String] = []
    func callRefreshChat(_ id: String) async { refreshed.append(id) }
    /// Holds `call_record` until set to nil (a slow history line).
    var holdRecord = false
    func callOp(_ op: String, _ args: JSONValue) async throws -> JSONValue {
        ops.append((op, args))
        if op == "call_record" { while holdRecord { try? await Task.sleep(for: .milliseconds(10)) } }
        switch op {
        case "call_start":
            if let startError { throw startError }
            return ["id": "call-1", "epoch_id": "e1", "participant": "alice:aa", "ice_servers": [["urls": ["turn:relay"], "username": "u", "credential": "c"]],
                    "relay_required": true, "ring_seconds": 45]
        case "call_keys":
            var media: [String: JSONValue] = [:]
            for p in args["participants"].array ?? [] { media[p.string!] = .string(Data(repeating: 7, count: 32).base64EncodedString()) }
            return ["media": .object(media), "code": ["emoji": ["🐼", "🚲", "🌙", "🔑"], "names": ["panda", "bicycle", "moon", "key"]],
                    "post_quantum": .bool(postQuantum)]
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
    var cameraOn = false
    var screenOn = false
    var level = -1
    func setCamera(_ on: Bool, facing: CameraFacing) async -> Bool { cameraOn = on; return true }
    func switchCamera() async -> CameraFacing? { .back }
    var canSwitchCamera: Bool { true }
    func setScreen(_ on: Bool) async -> Bool { screenOn = on; return true }
    var supportsScreenShare: Bool { true }
    func setVideoLevel(_ level: Int) { self.level = level }
    func availableOutgoingBitrate() async -> Double? { 200_000 }
    var localDescription: String? { "v=0\r\na=fingerprint:sha-256 AA:BB\r\n" }
    var remoteDescription: String? { remote }
    func relayed() async -> Bool? { true }
    func close() { closed = true }
}

@MainActor
final class CallsTests: XCTestCase {
    /// No waiting, but a suspension point: the engine's loops (video adaptation every 4 s while a
    /// call is active) run on the main actor, and a sleep that never suspends spun one forever and
    /// starved every later test (the kit run on the Mac hung at 100 % CPU, 5 Dec 2026).
    let noSleep: LiveSleep = { _ in await Task.yield() }

    func testTexts() {
        XCTAssertEqual(CallText.duration(252), "4:12")
        XCTAssertEqual(CallText.duration(3725), "1:02:05")
        XCTAssertEqual(CallText.line(.started, seconds: 0), "Voice call started")
        XCTAssertEqual(CallText.line(.started, seconds: 0, media: "video"), "Video call started")
        XCTAssertEqual(CallText.line(.completed, seconds: 252), "Voice call · 4 min 12 s")
        XCTAssertEqual(CallText.line(.completed, seconds: 240, media: "audio", outgoing: true), "Voice call · Outgoing · 4 min")
        XCTAssertEqual(CallText.line(.completed, seconds: 48, media: "video", outgoing: false), "Video call · Incoming · 48 s")
        XCTAssertEqual(CallText.line(.completed, seconds: 3725), "Voice call · 1 h 2 min")
        XCTAssertEqual(CallVideoLevels.level(available: 200_000), 2)
        XCTAssertEqual(CallText.compare("Lena"), "Compare these with Lena: if you both see the same four, nobody else can listen in.")
        XCTAssertEqual(CallText.verify, "Verify encryption")
        XCTAssertEqual(CallVideoLevels.level(available: 500_000), 1)
        XCTAssertEqual(CallVideoLevels.camera[2].maxBitrate, 180_000)
        XCTAssertEqual(CallText.line(.cancelled, seconds: 0, media: "video"), "Video call cancelled")
        XCTAssertEqual(CallText.detail(CallRecord(outcome: .cancelled, seconds: 0, outgoing: true), time: "14:05"), "Outgoing · 14:05")
        XCTAssertEqual(CallText.detail(CallRecord(outcome: .completed, seconds: 9, outgoing: true), time: "14:05"), "14:05")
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
        var reported: [String] = []
        engine.onOutgoing = { view in
            reported.append(view.id)
            XCTAssertNil(media.prepared, "CallKit must be requested before WebRTC setup")
            XCTAssertTrue(core.signals("offer").isEmpty)
        }
        await engine.start(chatId: "chat", media: .audio)
        XCTAssertEqual(engine.current?.id, "call-1")
        XCTAssertEqual(reported, ["call-1"])
        XCTAssertEqual(engine.current?.phase, .calling)
        // Not met in person: relay only; our own key is set before the offer leaves.
        XCTAssertEqual(media.prepared?.relayOnly, true)
        XCTAssertEqual(media.prepared?.me, "alice:aa")
        XCTAssertNotNil(media.keys["alice:aa"])
        XCTAssertEqual(core.signals("offer").first?["sdp"].string?.hasPrefix("v=0"), true)
        // The call screen says "Post-quantum end-to-end encrypted" from the core's answer.
        XCTAssertEqual(engine.current?.postQuantum, true)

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
        let record = core.ops.last { $0.0 == "call_record" }?.1
        XCTAssertEqual(record?["outcome"].string, "completed")
        XCTAssertEqual(core.ops.first { $0.0 == "call_record" }?.1["outcome"].string, "started", "started first, then ended")
        // Each history line ("started", then "ended") refreshes the chat.
        XCTAssertEqual(core.refreshed, ["chat", "chat"])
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

        await engine.accept(video: true)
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

    func testVideoCallCameraScreenAndTheOtherSidesMedia() async throws {
        let core = FakeCallCore()
        let media = FakeCallMedia()
        let engine = CallEngine(core: core, media: { media }, sleep: noSleep)
        await engine.start(chatId: "chat", media: .video)
        XCTAssertEqual(engine.current?.media, .video)
        XCTAssertTrue(media.cameraOn, "a video call starts with the camera")
        XCTAssertEqual(engine.current?.camera, true)
        XCTAssertEqual(core.signals("offer").first?["media"].string, "video")
        func signal(_ kind: String, _ extra: [String: JSONValue] = [:]) -> JSONValue {
            var s: [String: JSONValue] = ["kind": .string(kind), "from": "lena:ll", "to": "alice:aa"]
            s.merge(extra) { $1 }
            return ["call_id": "call-1", "conversation_id": "chat", "epoch_id": "e1", "sender_id": "lena", "signal": .object(s)]
        }
        let live: JSONValue = [["id": "call-1", "conversation_id": "chat", "caller_id": "alice", "media": "video", "state": "answered"]]
        core.poll = ["cursor": 5, "signals": [signal("answer", ["sdp": "v=0\r\na=fingerprint:sha-256 CC:DD\r\n"]), signal("media", ["camera": true, "screen": true])], "calls": live]
        await engine.poll()
        XCTAssertEqual(engine.current?.remoteCamera, true)
        XCTAssertEqual(engine.current?.remoteScreen, true)
        media.onEvent?(.connected)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(core.ops.first { $0.0 == "call_record" }?.1["media"].string, "video")
        // Camera off and on, flip, screen.
        await engine.setCamera(false)
        XCTAssertFalse(media.cameraOn)
        XCTAssertEqual(core.signals("media").last?["camera"].bool, false)
        await engine.setCamera(true)
        await engine.switchCamera()
        XCTAssertEqual(engine.current?.facing, .back)
        await engine.setScreen(true)
        XCTAssertTrue(media.screenOn)
        XCTAssertEqual(core.signals("media").last?["screen"].bool, true)
        // The app goes to the background: the camera pauses and comes back.
        engine.setAppActive(false)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertFalse(media.cameraOn)
        engine.setAppActive(true)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(media.cameraOn)
        // Picture in Picture (iOS): the paused camera comes back while it shows, keeps filming
        // in the background, and pauses when it ends with the app still in the background.
        engine.setAppActive(false)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertFalse(media.cameraOn)
        engine.setBackgroundCamera(true)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(media.cameraOn)
        engine.setBackgroundCamera(false)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertFalse(media.cameraOn)
        engine.setBackgroundCamera(true)
        engine.setAppActive(true)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(media.cameraOn)
        engine.setAppActive(false)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(media.cameraOn, "with PiP the camera keeps filming in the background")
        engine.setBackgroundCamera(false)
        engine.setAppActive(true)
    }

    func testTheSystemCallScreenHearsAboutInAppMute() async {
        let core = FakeCallCore()
        let media = FakeCallMedia()
        let engine = CallEngine(core: core, media: { media }, sleep: noSleep)
        var heard: [Bool] = []
        engine.onMuteChanged = { heard.append($0) }
        await engine.start(chatId: "chat", media: .audio)
        engine.toggleMute()
        engine.toggleMute()
        XCTAssertEqual(heard, [true, false])
    }

    func testTheEncryptionLabelFollowsTheCoresAnswer() async {
        let core = FakeCallCore()
        core.postQuantum = false
        let engine = CallEngine(core: core, media: { FakeCallMedia() }, sleep: noSleep)
        await engine.start(chatId: "chat", media: .audio)
        XCTAssertEqual(engine.current?.postQuantum, false, "never claimed without the core saying so")
        XCTAssertEqual(EncryptionLabel.label(postQuantum: engine.current?.postQuantum ?? false), "End-to-end encrypted")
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
        caller.startError = CoreError("403: not_met")
        let refused = CallEngine(core: caller, media: { FakeCallMedia() }, sleep: noSleep)
        await refused.start(chatId: "chat", media: .audio)
        XCTAssertEqual(refused.current?.ended, .notAllowed)

        let noMic = FakeCallMedia()
        noMic.microphone = false
        let silent = CallEngine(core: FakeCallCore(), media: { noMic }, sleep: noSleep)
        await silent.start(chatId: "chat", media: .audio)
        XCTAssertEqual(silent.current?.ended, .microphone)
    }
}
