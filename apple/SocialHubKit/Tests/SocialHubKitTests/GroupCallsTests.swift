// Group calls (docs/specs/calls.md "Group calls"): the mesh engine against a scripted core and
// media, mirroring the web's tests/real/group-calls.spec.ts and tests/flows/group-calls.spec.ts
// (start, join, who offers, seats, video full, leave and the history line, the demo), plus the
// texts and the adaptive video levels (web tests/unit/group-call-levels.spec.ts, same numbers).
import Foundation
import XCTest
@testable import SocialHubKit

@MainActor
final class FakeGroupCore: CallCore {
    var ops: [(String, JSONValue)] = []
    var poll: JSONValue = ["cursor": 0, "signals": [], "calls": []]
    var callSelfId: String? { "alice" }
    var joinError: Error?
    var startError: Error?
    var left: JSONValue = ["ended": true, "answered": true, "seconds": 61]
    /// The server's participants (`call_join` and `call_start` answer with them).
    var participants: [JSONValue] = [["account_id": "alice", "participant": "alice:aa", "video": true]]
    func callChat(_ id: String) -> (title: String, personId: String)? { nil }
    func callGroup(_ id: String) -> String? { id == "crew" ? "Climbing crew" : nil }
    func callMember(_ accountId: String) -> (personId: String, name: String) {
        accountId == "alice" ? ("me", "You") : ("acct:\(accountId)", accountId.capitalized)
    }
    func callRefreshChat(_ id: String) async {}
    func record() -> JSONValue {
        ["id": "gc-1", "kind": "group", "conversation_id": "crew", "caller_id": "alice", "media": "audio", "epoch_id": "e1",
         "state": "running", "joined": true, "participants": .array(participants), "direct": [], "video_seats": 3,
         "max_participants": 6, "transport": "mesh", "ring_seconds": 45, "participant": "alice:aa", "post_quantum": false,
         "ice_servers": [["urls": ["turn:relay"]]]]
    }
    func callOp(_ op: String, _ args: JSONValue) async throws -> JSONValue {
        ops.append((op, args))
        switch op {
        case "call_start":
            if let startError { throw startError }
            return record()
        case "call_join":
            if let joinError { throw joinError }
            if args["media"].string == "video", let i = participants.firstIndex(where: { $0["account_id"].string == "alice" }) {
                participants[i]["video"] = true
            }
            return record()
        case "call_leave": return left
        case "call_participant": return ["participant": "alice:aa"]
        case "call_keys":
            var media: [String: JSONValue] = [:]
            for p in args["participants"].array ?? [] { media[p.string!] = .string(Data(repeating: 7, count: 32).base64EncodedString()) }
            return ["media": .object(media), "code": ["emoji": ["🦊", "🎸", "🌵", "⚓"], "names": ["fox", "guitar", "cactus", "anchor"]],
                    "post_quantum": false]
        case "call_poll":
            let r = poll
            poll = ["cursor": r["cursor"], "signals": [], "calls": r["calls"]]
            return r
        default: return ["ok": true]
        }
    }
    func signals(_ kind: String) -> [(signal: JSONValue, to: String?)] {
        ops.filter { $0.0 == "call_signal" && $0.1["signal"]["kind"].string == kind }.map { ($0.1["signal"], $0.1["to_account"].string) }
    }
}

@MainActor
final class FakeGroupLink: GroupCallLink {
    let peer: String
    let relayOnly: Bool
    var onEvent: ((CallMediaEvent) -> Void)?
    var remote: String?
    var candidates: [CallCandidate] = []
    var sendingVideo = false
    var level = -1
    var closed = false
    init(peer: String, relayOnly: Bool) { self.peer = peer; self.relayOnly = relayOnly }
    func offer() async throws -> String { "v=0\r\na=fingerprint:sha-256 AA:AA\r\n" }
    func answer(offer: String) async throws -> String { remote = offer; return "v=0\r\na=fingerprint:sha-256 AA:AA\r\n" }
    func accept(answer: String) async throws { remote = answer }
    func add(candidate: CallCandidate) async { candidates.append(candidate) }
    var hasRemoteDescription: Bool { remote != nil }
    var remoteDescription: String? { remote }
    func sendVideo(_ on: Bool) { sendingVideo = on }
    func setVideoLevel(_ level: Int) { self.level = level }
    func stats() async -> GroupLinkStats { GroupLinkStats(audioLevel: 0.2, available: 300_000, relayed: relayOnly) }
    func close() { closed = true }
}

@MainActor
final class FakeGroupMedia: GroupCallMedia {
    var links: [String: FakeGroupLink] = [:]
    var keys: [String: Data] = [:]
    var camera = false
    var muted = false
    var closed = false
    var microphone = true
    func requestMicrophone() async -> Bool { microphone }
    func prepare(iceServers: [CallIceServer], me: String) throws {}
    var fingerprint: String? { "AA:AA" }
    func link(peer: String, relayOnly: Bool) throws -> GroupCallLink {
        let link = FakeGroupLink(peer: peer, relayOnly: relayOnly)
        links[peer] = link
        return link
    }
    func setKey(participant: String, material: Data) { keys[participant] = material }
    func setMuted(_ muted: Bool) { self.muted = muted }
    func setCamera(_ on: Bool, facing: CameraFacing) async -> Bool { camera = on; return true }
    func switchCamera() async -> CameraFacing? { .back }
    var canSwitchCamera: Bool { true }
    func close() { closed = true }
}

@MainActor
final class GroupCallsTests: XCTestCase {
    /// Short waits pass at once; the heartbeat and monitor loops (seconds) wait until cancelled,
    /// so they never spin on the main actor.
    let sleep: LiveSleep = { duration in
        if duration >= .seconds(2) { try await Task.sleep(for: .seconds(3600)) } else { await Task.yield() }
    }

    func testTextsLevelsAndLines() {
        XCTAssertEqual(GroupSeats.video, 3)
        XCTAssertEqual(GroupSeats.total, 6)
        XCTAssertEqual(GroupVideoLevels.levels.map { Int((Double(GroupVideoLevels.capture.height) / $0.scaleResolutionDownBy).rounded()) }, [360, 240, 180, 120])
        XCTAssertEqual(GroupVideoLevels.level(), 0)
        XCTAssertEqual(GroupVideoLevels.level(available: 1_000_000, streams: 2), 0)
        XCTAssertEqual(GroupVideoLevels.level(available: 600_000, streams: 2), 1)
        XCTAssertEqual(GroupVideoLevels.level(available: 300_000, streams: 2), 2)
        XCTAssertEqual(GroupVideoLevels.level(available: 200_000, streams: 2), 3)
        XCTAssertEqual(GroupVideoLevels.level(cpuLimited: true), 1)
        XCTAssertEqual(GroupVideoLevels.level(device: GroupDeviceState(batteryLow: true)), 1)
        XCTAssertEqual(GroupVideoLevels.level(device: GroupDeviceState(pressure: .serious)), 2)
        XCTAssertEqual(GroupVideoLevels.level(available: 2_000_000, device: GroupDeviceState(pressure: .critical)), 3)
        XCTAssertEqual(CallText.line(.started, seconds: 0, group: true), "Group voice call started")
        XCTAssertEqual(CallText.line(.completed, seconds: 720, media: "video", group: true), "Group video call · 12 min")
        XCTAssertEqual(CallText.line(.missed, seconds: 0, group: true), "Missed group voice call")
        XCTAssertEqual(CallRecord.received(["outcome": "started", "seconds": 0, "group": true], selfId: "alice")?.group, true)
        XCTAssertEqual(CallText.end(.callFull), "This call is full. Up to 6 people can be in a group call.")
        XCTAssertEqual(CallText.end(.callGone), "This call has ended.")
        XCTAssertEqual(GroupCallText.inCall(["Lena", "Sam"]), "Lena and Sam are in the call")
        XCTAssertEqual(GroupCallText.inCall(["Lena", "Sam", "Mira", "Jon"]), "Lena, Sam and 2 others are in the call")
        XCTAssertEqual(GroupCallText.joinButtonLabel(RunningGroupCall(id: "c", chatId: "crew", media: .audio, count: 2, videoCount: 0, joined: false), title: "Climbing crew"),
                       "Join the voice call in Climbing crew, 2 people in it")
        XCTAssertEqual(GroupCallText.tileLabel(CallParticipant(id: "x", personId: "lena", name: "Lena", muted: true, state: .connecting)), "Lena, muted, Connecting…")
        var view = CallView(id: "c", chatId: "crew", personId: "lena", title: "Climbing crew", incoming: true, phase: .incoming, media: .video)
        view.group = GroupCallState(starterId: "lena", starterName: "Lena")
        XCTAssertEqual(GroupCallText.caller(view), "Lena is calling the group")
        XCTAssertEqual(CallText.status(view, now: Date()), "Incoming group video call")
        view.group?.videoFull = true
        XCTAssertEqual(CallText.status(view, now: Date()), "Video is full · join with audio")
        view.phase = .active
        view.startedAt = Date(timeIntervalSince1970: 0)
        view.group?.participants = [CallParticipant(id: "me", personId: "me", name: "You", isSelf: true), CallParticipant(id: "l", personId: "lena", name: "Lena")]
        XCTAssertEqual(CallText.status(view, now: Date(timeIntervalSince1970: 252)), "2 people · 4:12")
        view.group?.participants.removeLast()
        XCTAssertEqual(CallText.status(view, now: Date(timeIntervalSince1970: 5)), "Waiting for others · 0:05")
        view.group?.participants = (1...3).map { CallParticipant(id: "\($0)", personId: "\($0)", name: "\($0)", video: true) }
        XCTAssertFalse(view.group!.cameraAvailable)
    }

    func testGroupCallNotifications() {
        let crew = NotificationPreview(from: "Anna", group: "Climbing crew")
        let call = NotificationPayload(["kind": "call", "c": "x", "k": "c1", "m": "voice", "g": 1])
        XCTAssertTrue(call.group)
        XCTAssertEqual(NotificationTexts.opened(call, crew), NotificationText(title: "Anna is calling Climbing crew",
                                                                             body: "End-to-end encrypted group voice call. Open SocialHub to join."))
        let missed = NotificationPayload(["kind": "missed_call", "call": "x", "chat": "c1", "media": "video", "group": true])
        XCTAssertEqual(NotificationTexts.opened(missed, crew)?.title, "Missed group video call in Climbing crew")
        XCTAssertEqual(NotificationTexts.opened(NotificationPayload(["kind": "call", "c": "x", "m": "voice"]), crew)?.title, "Anna is calling")
    }

    func testStartAnnouncesThenOffersToSmallerIdsAndHelloToLarger() async throws {
        let core = FakeGroupCore()
        let media = FakeGroupMedia()
        let engine = CallEngine(core: core, media: { FakeCallMedia() }, sleep: sleep)
        engine.makeGroupMedia = { media }
        await engine.start(chatId: "crew", media: .audio)
        XCTAssertEqual(engine.current?.id, "gc-1")
        XCTAssertEqual(CallText.status(engine.current!, now: Date()), "Ringing the group…")
        XCTAssertEqual(engine.current?.postQuantum, false, "a classical group says End-to-end encrypted")
        XCTAssertEqual(core.signals("join").count, 1)
        XCTAssertNil(core.signals("join").first?.to, "join goes to every member")
        XCTAssertNotNil(media.keys["alice:aa"], "our own key first")

        // Bob (a larger id) joins: alice:aa < bob:bb, so this device offers, to Bob's account only.
        core.participants.append(["account_id": "bob", "participant": "bob:bb", "video": false])
        core.poll = ["cursor": 1, "calls": [], "signals": [
            ["seq": 1, "call_id": "gc-1", "conversation_id": "crew", "epoch_id": "e1", "sender_id": "bob",
             "signal": ["kind": "join", "from": "bob:bb", "media": "audio"]],
        ]]
        await engine.poll()
        let offer = try XCTUnwrap(core.signals("offer").first)
        XCTAssertEqual(offer.signal["to"].string, "bob:bb")
        XCTAssertEqual(offer.to, "bob")
        XCTAssertEqual(media.links["bob:bb"]?.relayOnly, true, "not met in person: relay only")
        XCTAssertNotNil(media.keys["bob:bb"])

        let originalLink = try XCTUnwrap(media.links["bob:bb"])
        core.poll = ["cursor": 2, "calls": [], "signals": [
            ["seq": 2, "call_id": "gc-1", "conversation_id": "crew", "epoch_id": "e1", "sender_id": "bob",
             "signal": ["kind": "hello", "from": "bob:bb", "to": "alice:aa"]],
        ]]
        await engine.poll()
        XCTAssertEqual(core.signals("offer").count, 1)
        XCTAssertTrue(media.links["bob:bb"] === originalLink)
        XCTAssertFalse(originalLink.closed)

        // Bob answers; the connection comes up: active, the starter writes "started", same code.
        core.poll = ["cursor": 3, "calls": [], "signals": [
            ["seq": 3, "call_id": "gc-1", "conversation_id": "crew", "epoch_id": "e1", "sender_id": "bob",
             "signal": ["kind": "answer", "from": "bob:bb", "to": "alice:aa", "sdp": "v=0\r\na=fingerprint:sha-256 BB:BB\r\n"]],
        ]]
        await engine.poll()
        media.links["bob:bb"]?.onEvent?(.connected)
        for _ in 0..<20 { await Task.yield() }
        XCTAssertEqual(engine.current?.phase, .active)
        XCTAssertEqual(engine.current?.group?.participants.map(\.name), ["You", "Bob"])
        XCTAssertEqual(engine.current?.code?.names, ["fox", "guitar", "cactus", "anchor"])
        let fingerprints = core.ops.last { $0.0 == "call_keys" && $0.1["fingerprints"] != .null }?.1["fingerprints"]
        XCTAssertEqual(fingerprints, ["AA:AA", "BB:BB"])
        XCTAssertTrue(core.ops.contains { $0.0 == "call_record" && $0.1["outcome"].string == "started" })

        // Carol (a smaller id than alice:aa) joins: this device says hello, Carol offers.
        core.poll = ["cursor": 3, "calls": [], "signals": [
            ["seq": 3, "call_id": "gc-1", "conversation_id": "crew", "epoch_id": "e1", "sender_id": "aaron",
             "signal": ["kind": "join", "from": "aaron:00", "media": "audio"]],
        ]]
        await engine.poll()
        XCTAssertEqual(core.signals("hello").last?.signal["to"].string, "aaron:00")
        XCTAssertNil(media.links["aaron:00"])

        // Leaving: a leave signal to everyone, call_leave, and the last one out writes the line.
        await engine.hangUp()
        XCTAssertEqual(engine.current?.phase, .ended)
        XCTAssertEqual(core.signals("leave").count, 1)
        XCTAssertTrue(core.ops.contains { $0.0 == "call_leave" })
        XCTAssertTrue(core.ops.contains { $0.0 == "call_record" && $0.1["outcome"].string == "completed" && $0.1["seconds"].int == 61 })
        XCTAssertTrue(media.links["bob:bb"]?.closed ?? false)
        XCTAssertTrue(media.closed)
    }

    func testIncomingSheetJoinAndVideoSeats() async throws {
        let core = FakeGroupCore()
        let media = FakeGroupMedia()
        let engine = CallEngine(core: core, media: { FakeCallMedia() }, sleep: sleep)
        engine.makeGroupMedia = { media }
        let ringing: JSONValue = ["id": "gc-2", "kind": "group", "conversation_id": "crew", "caller_id": "lena", "media": "video",
                                  "state": "ringing", "joined": false, "video_seats": 3, "max_participants": 6,
                                  "participants": [["account_id": "lena", "participant": "lena:11", "video": true],
                                                   ["account_id": "sam", "participant": "sam:22", "video": true],
                                                   ["account_id": "mira", "participant": "mira:33", "video": true]]]
        core.poll = ["cursor": 0, "signals": [], "calls": [ringing]]
        await engine.poll()
        XCTAssertEqual(engine.current?.phase, .incoming)
        XCTAssertEqual(engine.current?.group?.videoFull, true, "three video seats taken")
        XCTAssertEqual(GroupCallText.caller(engine.current!), "Lena is calling the group")
        XCTAssertEqual(engine.running["crew"]?.count, 3)
        XCTAssertNotNil(engine.joinable("crew") ?? engine.running["crew"])

        // The main button joins with audio only.
        core.participants = [["account_id": "lena", "participant": "lena:11", "video": true],
                             ["account_id": "alice", "participant": "alice:aa", "video": false]]
        await engine.accept(video: true)
        let join = try XCTUnwrap(core.ops.first { $0.0 == "call_join" })
        XCTAssertEqual(join.1["media"].string, "audio")
        XCTAssertEqual(engine.current?.phase, .connecting)
        XCTAssertFalse(media.camera)

        // The camera needs a video seat: the server refuses while video is full.
        var notice: String?
        engine.onNotice = { notice = $0 }
        core.joinError = CoreError("409: video_full")
        await engine.setCamera(true)
        XCTAssertEqual(notice, "Video is full: up to 3 people can share video in a group call.")
        XCTAssertFalse(media.camera)
        core.joinError = nil
        await engine.setCamera(true)
        XCTAssertTrue(media.camera)
        XCTAssertEqual(engine.current?.camera, true)
    }

    func testFullCallAndSeatMovedToAnotherDevice() async throws {
        let core = FakeGroupCore()
        let media = FakeGroupMedia()
        let engine = CallEngine(core: core, media: { FakeCallMedia() }, sleep: sleep)
        engine.makeGroupMedia = { media }
        core.poll = ["cursor": 0, "signals": [], "calls": [["id": "gc-3", "kind": "group", "conversation_id": "crew", "caller_id": "lena",
                                                            "media": "audio", "state": "running", "joined": false,
                                                            "participants": [["account_id": "lena", "participant": "lena:11", "video": false]]]]]
        await engine.poll()
        XCTAssertNil(engine.current, "a running call (not ringing) shows Join, not the sheet")
        XCTAssertEqual(engine.joinable("crew")?.id, "gc-3")
        core.joinError = CoreError("409: call_full")
        await engine.join(chatId: "crew", media: .audio)
        XCTAssertEqual(engine.current?.ended, .callFull)
        XCTAssertEqual(CallText.status(engine.current!, now: Date()), "This call is full. Up to 6 people can be in a group call.")
    }

    func testOneToOneEngineIgnoresGroupCalls() async {
        let core = FakeGroupCore()
        let engine = CallEngine(core: core, media: { FakeCallMedia() }, sleep: sleep)
        core.poll = ["cursor": 0, "signals": [], "calls": [["id": "gc-4", "kind": "group", "conversation_id": "elsewhere", "caller_id": "lena",
                                                            "media": "audio", "state": "ringing", "joined": false, "participants": []]]]
        await engine.poll()
        XCTAssertNil(engine.current)
        XCTAssertFalse(core.ops.contains { $0.0 == "call_state" }, "never answered busy for a group call")
    }

    func testDemoGroupCall() async {
        var lines: [CallRecord] = []
        let engine = DemoCallEngine(chat: { _ in nil }, record: { _, r in lines.append(r) }, sleep: { _ in await Task.yield() })
        engine.groupChat = { id in id == "makers" ? ("Friday Makers", [("marco", "Marco"), ("christopher", "Christopher"), ("ellie", "Ellie")]) : nil }
        await engine.start(chatId: "makers", media: .video)
        for _ in 0..<40 { await Task.yield() }
        XCTAssertEqual(engine.current?.phase, .active)
        XCTAssertEqual(engine.current?.group?.participants.count, 4)
        XCTAssertEqual(engine.current?.group?.participants.filter(\.video).count, 3, "three video seats, the fourth is audio only")
        XCTAssertEqual(lines.first.map(CallText.line), "Group video call started")
        await engine.hangUp()
        XCTAssertEqual(lines.last?.outcome, .completed)
        XCTAssertEqual(lines.last?.group, true)

        engine.current = nil
        engine.incoming(chatId: "makers", video: false)
        XCTAssertEqual(engine.current?.phase, .incoming)
        XCTAssertEqual(GroupCallText.caller(engine.current!), "Marco is calling the group")
        await engine.decline()
        XCTAssertNil(engine.current)
        XCTAssertEqual(engine.joinable("makers")?.count, 2, "the call still runs: Join")
    }
}
