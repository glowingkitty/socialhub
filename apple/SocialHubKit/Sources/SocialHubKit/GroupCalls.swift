// Group calls (docs/specs/calls.md "Group calls"): a peer-to-peer **mesh**. Every device in the
// call has one WebRTC connection to every other device; the server only rings, keeps the seats and
// relays sealed signals (no media server). Media stays end-to-end encrypted like one-to-one calls:
// each sender encrypts every frame with its own key derived from the group's MLS epoch, on top of
// DTLS-SRTP per connection. This mirrors the web's `frontend/src/lib/calls/group.ts` step for step,
// so Apple and web devices meet in the same mesh (same signals, two transceivers per connection:
// audio, camera; VP8 only).
//
// Seats (Marco, 6 Dec 2026; the server enforces them): up to 3 devices hold a video seat (each then
// sends at most two video streams), up to 6 devices in a call (the others audio only). Video aims at
// 360p and drops with the uplink, a CPU that can't keep up, heat (thermal state) or a low battery
// (`GroupVideoLevels.level`).
//
// Who offers: for each pair, the device with the smaller participant id. A newcomer announces
// itself with `join`; each device already in the call answers with an `offer` (when it is the
// smaller id) or `hello` (then the newcomer offers). Offers, answers and candidates go to one
// account only (`to_account`), still sealed with the call's key.
//
// **SFU switch point** (docs/specs/calls.md "Server-routed mode"): the server says which `transport`
// a call uses. Today it is always `mesh` and this file runs it; a later `sfu` transport would get
// its own session type with the same surface (start, join, leave, camera, mute) and the same keys,
// picked in `CallEngine` by that field, with mesh kept as the privacy preference.
//
// Web counterparts: frontend/src/lib/calls/group.ts, group-levels.ts, state.ts, demo-group.ts
import Foundation

// MARK: models

/// Group call seats (web `GROUP_SEATS`; the server's answers win).
public enum GroupSeats {
    public static let video = 3
    public static let total = 6
}

/// Someone in a group call as this device sees them (also this device, `isSelf`).
public struct CallParticipant: Equatable, Sendable, Identifiable {
    public enum State: String, Sendable { case connecting, connected, reconnecting }
    /// Participant id (`account:join`); "me" in the demo.
    public var id: String
    /// App person id ("me" for this device).
    public var personId: String
    public var name: String
    public var isSelf = false
    /// Holds one of the video seats (sends and receives video).
    public var video = false
    /// Their camera is on (and reaches this device).
    public var camera = false
    public var muted = false
    public var state: State = .connected
    /// Talking right now (audio level), for the tile's ring.
    public var speaking = false
    public init(id: String, personId: String, name: String, isSelf: Bool = false, video: Bool = false, camera: Bool = false,
                muted: Bool = false, state: State = .connected, speaking: Bool = false) {
        self.id = id; self.personId = personId; self.name = name; self.isSelf = isSelf; self.video = video
        self.camera = camera; self.muted = muted; self.state = state; self.speaking = speaking
    }
}

/// A group call's extra state on the call view (web `GroupCallState`).
public struct GroupCallState: Equatable, Sendable {
    /// Everyone in the call, this device first.
    public var participants: [CallParticipant] = []
    public var videoSeats = GroupSeats.video
    public var maxParticipants = GroupSeats.total
    /// Who started it (app person id and name), for the incoming sheet.
    public var starterId: String
    public var starterName: String
    /// Incoming sheet: the video seats are full, so the main button joins with audio only.
    public var videoFull = false
    /// "mesh" today; the server's `transport` (the SFU switch point).
    public var transport = "mesh"
    public init(starterId: String, starterName: String, participants: [CallParticipant] = []) {
        self.starterId = starterId; self.starterName = starterName; self.participants = participants
    }
    /// This device holds a video seat or one is free (web `groupCameraAvailable`).
    public var cameraAvailable: Bool {
        if participants.contains(where: { $0.isSelf && $0.video }) { return true }
        return participants.filter(\.video).count < videoSeats
    }
}

/// A group call running in one of your groups (web `RunningGroupCall`).
public struct RunningGroupCall: Equatable, Sendable {
    public var id: String
    public var chatId: String
    public var media: CallMediaKind
    public var count: Int
    public var videoCount: Int
    /// This account is in it (on this or another device).
    public var joined: Bool
    public init(id: String, chatId: String, media: CallMediaKind, count: Int, videoCount: Int, joined: Bool) {
        self.id = id; self.chatId = chatId; self.media = media; self.count = count; self.videoCount = videoCount; self.joined = joined
    }
}

public extension CallSurface {
    /// The group call running in a chat that this account isn't in yet (shows Join; web `joinableCall`).
    func joinable(_ chatId: String) -> RunningGroupCall? {
        guard let call = running[chatId], !call.joined, !inChat(chatId) else { return nil }
        return call
    }
    /// The chat list's phone: your call in it, or a group call running in it (web `callRunningIn`).
    func callRunning(in chatId: String) -> Bool { inChat(chatId) || running[chatId] != nil }
}

// MARK: texts (web state.ts, GroupCallScreen.tsx, JoinCallButton.tsx; same wording)

public enum GroupCallText {
    /// "3 people", "Just you".
    public static func people(_ count: Int) -> String { count <= 1 ? L10n.Calls.groupJustYou : L10n.Calls.groupPeople(count: count) }
    public static func status(_ call: CallView, now: Date) -> String {
        guard let g = call.group else { return CallText.status(call, now: now) }
        switch call.phase {
        case .ended: return CallText.end(call.ended)
        case .incoming:
            if g.videoFull && call.media == .video { return L10n.Calls.groupVideoFull }
            return call.media == .video ? L10n.Calls.groupIncomingVideo : L10n.Calls.groupIncomingVoice
        case .calling, .ringing: return L10n.Calls.groupRinging
        case .connecting: return L10n.Calls.groupJoining
        case .active:
            let time = CallText.duration(Int(now.timeIntervalSince(call.startedAt ?? now)))
            if !g.participants.contains(where: { !$0.isSelf }) {
                return call.startedAt == nil ? L10n.Calls.groupWaiting : L10n.Calls.groupWaitingTime(time: time)
            }
            return "\(people(g.participants.count)) · \(time)"
        }
    }
    /// The incoming sheet's line: "Lena is calling the group".
    public static func caller(_ call: CallView) -> String { call.group.map { L10n.Calls.groupCaller(name: $0.starterName) } ?? "" }
    /// "Lena and Sam are in the call", "Lena, Sam and 2 others are in the call".
    public static func inCall(_ names: [String]) -> String {
        switch names.count {
        case 0: return ""
        case 1: return L10n.Calls.groupOneInCall(name: names[0])
        case 2...3: return L10n.Calls.groupListInCall(names: L10nFormat.list(names))
        default: return L10n.Calls.groupMoreInCall(first: names[0], second: names[1], count: names.count - 2)
        }
    }

    public static func kind(_ call: CallView) -> String {
        let encryption = EncryptionLabel.label(postQuantum: call.postQuantum)
        return call.media == .video ? L10n.Calls.groupKindVideoEncrypted(encryption: encryption)
            : L10n.Calls.groupKindVoiceEncrypted(encryption: encryption)
    }

    public static func videoFull(_ seats: Int) -> String { L10n.Calls.groupVideoSeatsFull(count: seats) }

    public static func seatNote(_ seats: Int, audioOnly: Bool) -> String {
        audioOnly ? L10n.Calls.groupVideoSeatsAudio(count: seats) : L10n.Calls.groupVideoSeats(count: seats)
    }

    public static func cameraFull(_ seats: Int) -> String { L10n.Calls.groupCameraFull(count: seats) }
    public static var compare: String { L10n.Calls.groupCompare }
    public static var relayed: String { L10n.Calls.groupRelayed }
    public static func screenLabel(_ title: String) -> String { L10n.Notifications.callingGroupOnly(group: title) }

    public static func joinLabel(_ title: String, video: Bool, audioOnly: Bool) -> String {
        if audioOnly { return L10n.Calls.groupJoinAudioA11y(title: title) }
        return video ? L10n.Calls.groupJoinVideoA11y(title: title) : L10n.Calls.groupJoinA11y(title: title)
    }

    public static func declineLabel(_ title: String) -> String { L10n.Calls.groupDecline(title: title) }

    /// The chat header's Join button.
    public static func joinButtonLabel(_ call: RunningGroupCall, title: String) -> String {
        let media = call.media == .video ? L10n.Notifications.callMediaVideo : L10n.Notifications.callMediaVoice
        return L10n.Calls.groupJoinPillA11y(count: call.count, media: media, title: title)
    }

    public static func tileLabel(_ p: CallParticipant) -> String {
        let state: String? = p.state == .connecting ? L10n.Calls.statusConnecting
            : p.state == .reconnecting ? L10n.Calls.groupReconnecting : nil
        return [p.isSelf ? L10n.Calls.groupSelf : p.name, p.muted ? L10n.Calls.groupMuted : nil,
                state, p.speaking ? L10n.Calls.groupSpeaking : nil].compactMap { $0 }.joined(separator: ", ")
    }
}

// MARK: adaptive quality (web group-levels.ts; same numbers)

/// What the device says about heat and power (web: Compute Pressure "cpu" and the Battery API).
public struct GroupDeviceState: Equatable, Sendable {
    public enum Pressure: String, Sendable { case nominal, fair, serious, critical }
    public var pressure: Pressure
    public var batteryLow: Bool
    public init(pressure: Pressure = .nominal, batteryLow: Bool = false) { self.pressure = pressure; self.batteryLow = batteryLow }
    /// Thermal state and Low Power Mode from Foundation (the app adds the battery level on iOS).
    public static func current() -> GroupDeviceState {
        #if canImport(Darwin)
        let info = ProcessInfo.processInfo
        let pressure: Pressure
        switch info.thermalState {
        case .fair: pressure = .fair
        case .serious: pressure = .serious
        case .critical: pressure = .critical
        default: pressure = .nominal
        }
        return GroupDeviceState(pressure: pressure, batteryLow: info.isLowPowerModeEnabled)
        #else
        return GroupDeviceState()
        #endif
    }
}

public enum GroupVideoLevels {
    /// 360p, then 240p, 180p and 120p (each device encodes once per video peer).
    public static let levels: [CallVideoLevels.Limits] = [
        .init(maxBitrate: 450_000, scaleResolutionDownBy: 1, maxFramerate: 24),
        .init(maxBitrate: 250_000, scaleResolutionDownBy: 1.5, maxFramerate: 20),
        .init(maxBitrate: 140_000, scaleResolutionDownBy: 2, maxFramerate: 15),
        .init(maxBitrate: 70_000, scaleResolutionDownBy: 3, maxFramerate: 10),
    ]
    /// The camera's capture: 640×360 at 24 fps (the encoders scale down from it).
    public static let capture = (width: 640, height: 360, frameRate: 24)
    /// The level (0 = 360p … 3 = 120p) for one connection: the uplink shared by the video streams
    /// this device sends, a CPU that can't keep up, heat and a low battery. The worst wins.
    public static func level(available: Double? = nil, streams: Int = 1, cpuLimited: Bool = false,
                             device: GroupDeviceState = GroupDeviceState()) -> Int {
        var level = 0
        if let available, available > 0 {
            let share = available / Double(max(1, streams))
            level = share >= 420_000 ? 0 : share >= 230_000 ? 1 : share >= 120_000 ? 2 : 3
        }
        if cpuLimited { level = max(level, 1) }
        if device.pressure == .serious { level = max(level, 2) }
        if device.pressure == .critical { level = max(level, 3) }
        if device.batteryLow { level = max(level, 1) }
        return min(3, level)
    }
}

// MARK: media (the app implements it with LiveKit's WebRTC: WebRTCGroupMedia.swift)

/// What one connection reports every few seconds.
public struct GroupLinkStats: Equatable, Sendable {
    public var audioLevel: Double?
    public var available: Double?
    public var cpuLimited = false
    public var relayed: Bool?
    public init(audioLevel: Double? = nil, available: Double? = nil, cpuLimited: Bool = false, relayed: Bool? = nil) {
        self.audioLevel = audioLevel; self.available = available; self.cpuLimited = cpuLimited; self.relayed = relayed
    }
}

/// One connection of the mesh (to one other device): two transceivers, audio and camera.
@MainActor
public protocol GroupCallLink: AnyObject {
    var onEvent: ((CallMediaEvent) -> Void)? { get set }
    func offer() async throws -> String
    func answer(offer: String) async throws -> String
    func accept(answer: String) async throws
    func add(candidate: CallCandidate) async
    var hasRemoteDescription: Bool { get }
    var remoteDescription: String? { get }
    /// Send the camera on this connection (both hold a video seat) or nothing.
    func sendVideo(_ on: Bool)
    var sendingVideo: Bool { get }
    func setVideoLevel(_ level: Int)
    func stats() async -> GroupLinkStats
    func close()
}

/// A group call's media on this device: one microphone and camera shared by every connection,
/// one certificate (so everyone's security code is the same), one key per participant.
@MainActor
public protocol GroupCallMedia: AnyObject {
    func requestMicrophone() async -> Bool
    func prepare(iceServers: [CallIceServer], me: String) throws
    /// This device's DTLS fingerprint for the call (the same on every connection).
    var fingerprint: String? { get }
    func link(peer: String, relayOnly: Bool) throws -> GroupCallLink
    func setKey(participant: String, material: Data)
    func setMuted(_ muted: Bool)
    func setCamera(_ on: Bool, facing: CameraFacing) async -> Bool
    func switchCamera() async -> CameraFacing?
    var canSwitchCamera: Bool { get }
    func close()
}

// MARK: the mesh session

struct GroupListed {
    var account: String
    var participant: String
    var video: Bool
    var since: Date
}

final class GroupPeer {
    let id: String
    let account: String
    let link: GroupCallLink
    var offerer: Bool
    let createdAt = Date()
    var pending: [CallCandidate] = []
    var state: CallParticipant.State = .connecting
    var video: Bool
    var camera = false
    var muted = false
    var speaking = false
    var relayed: Bool?
    var level = 0
    var cpuStrikes = 0
    var disconnectTask: Task<Void, Never>?
    init(id: String, account: String, link: GroupCallLink, offerer: Bool, video: Bool) {
        self.id = id; self.account = account; self.link = link; self.offerer = offerer; self.video = video
    }
}

final class GroupSession {
    var view: CallView
    let chatId: String
    var id: String
    var epoch = ""
    var me = ""
    let account: String
    let starter: Bool
    /// This device holds a video seat.
    var seat = false
    var peers: [String: GroupPeer] = [:]
    var offering = Set<String>()
    /// The server's list from the last check-in, in its order.
    var listed: [(String, GroupListed)] = []
    var early: [String: [CallCandidate]] = [:]
    var media: GroupCallMedia?
    var ice: [CallIceServer] = []
    var direct = Set<String>()
    var keys = Set<String>()
    var joinedAt = Date()
    var aloneSince: Date?
    var hadOthers = false
    var startedRecorded = false
    var startedLine: Task<Void, Never>?
    var heartbeat: Task<Void, Never>?
    var monitor: Task<Void, Never>?
    var ringTask: Task<Void, Never>?
    var codeFor = ""
    /// Call transcription on this device (CallTranscribe.swift), as in one-to-one calls: the
    /// transcriber runs; what it heard in the current section; the sections kept for the chat; and
    /// each participant's account (for the lines' speakers, also after they left).
    var transcribingNow = false
    var sectionStart: Date?
    var resumedAt: TimeInterval = 0
    var heard: [CallHeardSegment] = []
    var transcript: [CallTranscriptSection] = []
    var accounts: [String: String] = [:]
    init(view: CallView, account: String, starter: Bool) {
        self.view = view; self.chatId = view.chatId; self.id = view.id; self.account = account; self.starter = starter
    }
    func listedEntry(_ id: String) -> GroupListed? { listed.first { $0.0 == id }?.1 }
    func setListed(_ id: String, _ entry: GroupListed) {
        if let i = listed.firstIndex(where: { $0.0 == id }) { listed[i].1 = entry } else { listed.append((id, entry)) }
    }
    func removeListed(_ id: String) { listed.removeAll { $0.0 == id } }
    var others: Int { listed.filter { $0.0 != me }.count }
}

enum GroupTiming {
    static let heartbeat: Duration = .seconds(10)
    /// A listed device we have no connection with after this long gets an offer or a hello again.
    static let reconnect: TimeInterval = 8
    /// Alone in the call after everyone else left: leave after this long.
    static let alone: TimeInterval = 180
}

extension CallEngine {
    var groupActive: Bool { group.map { $0.view.phase != .ended } ?? false }
    /// The running group call's media (the views draw its video tracks).
    public var currentGroupMedia: GroupCallMedia? { group?.media }

    // MARK: view

    private func groupView(_ id: String, chatId: String, incoming: Bool, phase: CallPhase, media: CallMediaKind, starter: String) -> CallView? {
        guard let title = core.callGroup(chatId) else { return nil }
        let who = core.callMember(starter)
        var view = CallView(id: id, chatId: chatId, personId: who.personId, title: title, incoming: incoming, phase: phase, media: media)
        view.videoAllowed = true
        view.group = GroupCallState(starterId: who.personId, starterName: who.name)
        return view
    }
    private func showGroup(_ view: CallView) {
        current = view
        minimized = false
    }
    private func update(_ s: GroupSession, _ change: (inout CallView) -> Void) {
        change(&s.view)
        if current?.id == s.view.id || group === s { current = s.view }
    }
    /// The participants as the tiles show them: this device first, then the server's order.
    private func render(_ s: GroupSession) {
        var tiles = [CallParticipant(id: s.me, personId: "me", name: "You", isSelf: true, video: s.seat, camera: s.view.camera,
                                     muted: s.view.muted)]
        for (id, listed) in s.listed where id != s.me {
            let peer = s.peers[id]
            let who = core.callMember(listed.account)
            tiles.append(CallParticipant(id: id, personId: who.personId, name: who.name, video: listed.video,
                                         camera: (peer?.camera ?? false) && s.seat, muted: peer?.muted ?? false,
                                         state: peer?.state ?? .connecting, speaking: peer?.speaking ?? false))
        }
        let relayed = s.peers.values.contains { $0.relayed == true }
        update(s) {
            $0.group?.participants = tiles
            $0.remoteCamera = tiles.contains { !$0.isSelf && $0.camera }
            $0.relayed = s.peers.isEmpty ? nil : relayed
        }
        mediaRevision += 1
        for (id, listed) in s.listed { s.accounts[id] = listed.account }
        Task { await self.syncGroupTranscribe(s) }
    }

    // MARK: transcription (docs/specs/voice-transcription.md "D. Calls", "Which device transcribes")

    /// Everyone listed is a participant: who comes must allow, who goes is dropped (and handed over).
    private func syncGroupTranscribe(_ s: GroupSession) async {
        guard group === s, s.view.phase == .active, !s.me.isEmpty else { return }
        let t = s.view.transcribe ?? CallTranscribe(participants: [s.me])
        let now = Set([s.me] + s.listed.map(\.0))
        let came = now.subtracting(t.participants).sorted()
        for p in t.participants where !now.contains(p) { await applyGroupTranscribe(s, .leave(p)) }
        for p in came { await applyGroupTranscribe(s, .join(p)) }
        guard came.contains(where: { $0 != s.me }), let after = s.view.transcribe else { return }
        // Newcomers learn what this device can do, and (from the transcribing device) that a run is on.
        if let cap = after.caps[s.me] {
            await send(s, ["kind": "transcribe", "state": "cap", "level": .number(Double(cap.level)), "power": .number(Double(cap.power))])
        }
        if let section = after.section, after.transcriber == s.me {
            var signal: [String: JSONValue] = ["kind": "transcribe", "state": .string(after.status == .active ? "active" : "paused"), "section": .string(section)]
            if let requester = after.requester { signal["requester"] = .string(requester) }
            await send(s, signal)
        }
    }
    func refreshGroupTranscribeCap() {
        guard let s = group, s.view.phase == .active else { return }
        Task { await announceGroupCap(s) }
    }
    private func announceGroupCap(_ s: GroupSession) async {
        let cap = transcribeCap
        guard s.view.transcribe?.caps[s.me] != cap else { return }
        await applyGroupTranscribe(s, .cap(by: s.me, level: cap.level, power: cap.power))
        await send(s, ["kind": "transcribe", "state": "cap", "level": .number(Double(cap.level)), "power": .number(Double(cap.power))])
    }
    func transcribeGroup(_ action: CallTranscribeAction) async {
        guard let s = group, s.view.phase == .active, let t = s.view.transcribe else { return }
        let section: String
        switch action {
        case .request:
            guard t.status == .off, t.canRequest else { return }
            section = CallTranscribe.newSection()
        case .allow, .decline:
            guard t.status == .asked, let current = t.section else { return }
            section = current
        case .stop:
            guard let current = t.section else { return }
            section = current
        }
        let requester = action == .request ? s.me : t.requester
        var signal: [String: JSONValue] = ["kind": "transcribe", "state": .string(action.rawValue), "section": .string(section)]
        if let requester { signal["requester"] = .string(requester) }
        let event: CallTranscribeEvent = switch action {
        case .request: .request(by: s.me, section: section)
        case .allow: .allow(by: s.me, section: section)
        case .decline: .decline(by: s.me, section: section)
        case .stop: .stop(by: s.me, section: section)
        }
        await applyGroupTranscribe(s, event)
        await send(s, signal)
    }
    private func applyGroupTranscribe(_ s: GroupSession, _ event: CallTranscribeEvent) async {
        let before = s.view.transcribe ?? CallTranscribe(participants: [s.me])
        let step = before.step(event, me: s.me)
        update(s) { $0.transcribe = step.state; $0.canTranscribe = step.state.canRequest }
        if step.state.status == .asked, before.status != .asked { minimized = false }
        let shouldRun = step.state.transcribing(me: s.me)
        if shouldRun, !s.transcribingNow, let transcriber {
            if s.sectionStart == nil { s.sectionStart = Date(); s.heard = [] }
            s.resumedAt = Date().timeIntervalSince(s.sectionStart ?? Date())
            s.transcribingNow = true
            transcriber.setMuted(s.view.muted)
            if !(await transcriber.start(media: s.media)) {
                // It can't after all: level 0, so the next device takes over.
                s.transcribingNow = false
                if s.heard.isEmpty { s.sectionStart = nil }
                let power = s.view.transcribe?.caps[s.me]?.power ?? 1
                await applyGroupTranscribe(s, .cap(by: s.me, level: 0, power: power))
                await send(s, ["kind": "transcribe", "state": "cap", "level": 0, "power": .number(Double(power))])
                return
            }
        } else if !shouldRun, s.transcribingNow {
            await pauseGroupTranscriber(s)
        }
        if step.ended != nil, s.sectionStart != nil { await endGroupSection(s) }
    }
    private func pauseGroupTranscriber(_ s: GroupSession) async {
        guard s.transcribingNow, let transcriber else { return }
        s.transcribingNow = false
        let offset = s.resumedAt
        s.heard += await transcriber.stop().map {
            CallHeardSegment(speaker: $0.speaker, text: $0.text, start: $0.start + offset, end: $0.end + offset)
        }
    }
    /// A section ended: what was heard becomes its lines (speakers by stream: this device's
    /// microphone, else the participant whose stream it was), kept for the chat.
    private func endGroupSection(_ s: GroupSession) async {
        await pauseGroupTranscriber(s)
        guard let start = s.sectionStart else { return }
        let me = core.callSelfId ?? s.account
        let lines = CallTranscriptLines.lines(s.heard) { stream in
            stream == CallSpeaker.local.rawValue ? me : s.accounts[stream] ?? String(stream.split(separator: ":").first ?? "")
        }
        s.transcript.append(CallTranscriptSection(startedAt: (start.timeIntervalSince1970 * 1000).rounded(),
                                                  seconds: Int(Date().timeIntervalSince(start).rounded()), lines: lines))
        s.sectionStart = nil
        s.heard = []
    }
    /// Leaving: the sections this device transcribed go to the chat, then the summary when it can.
    private func recordGroupTranscript(_ s: GroupSession) async {
        let sections = s.transcript
        s.transcript = []
        guard !sections.isEmpty else { return }
        for attempt in 0..<4 {
            do {
                _ = try await core.callOp("call_transcript_record", [
                    "chat_id": .string(s.chatId), "call_id": .string(s.id), "media": .string(s.view.media.rawValue),
                    "sections": CallTranscriptRecord.wire(sections),
                ])
                break
            } catch {
                try? await sleep(.milliseconds(800 * (attempt + 1)))
            }
        }
        await core.callRefreshChat(s.chatId)
        await summarizeCall(chatId: s.chatId, call: s.id, mine: CallTranscriptRecord(media: s.view.media.rawValue, sections: sections, call: s.id))
    }

    // MARK: signals

    private func send(_ s: GroupSession, _ signal: [String: JSONValue], to account: String? = nil) async {
        var body = signal
        body["from"] = .string(s.me)
        var args: [String: JSONValue] = ["chat_id": .string(s.chatId), "call_id": .string(s.id), "epoch_id": .string(s.epoch),
                                         "signal": .object(body)]
        if let account { args["to_account"] = .string(account) }
        _ = try? await core.callOp("call_signal", .object(args))
    }
    private func key(_ s: GroupSession, _ participant: String) async {
        guard !s.keys.contains(participant), let r = try? await core.callOp("call_keys", [
            "chat_id": .string(s.chatId), "call_id": .string(s.id), "epoch_id": .string(s.epoch), "participants": [.string(participant)],
        ]), let material = r["media"][participant].string.flatMap({ Data(base64Encoded: $0) }) else { return }
        s.media?.setKey(participant: participant, material: material)
        s.keys.insert(participant)
        let pq = r["post_quantum"] == .bool(true)
        if s.view.postQuantum != pq { update(s) { $0.postQuantum = pq } }
    }
    /// Video goes to a device only while both hold a video seat and this camera is on.
    private func applyVideo(_ s: GroupSession, _ peer: GroupPeer) {
        let on = s.view.camera && s.seat && peer.video
        guard peer.link.sendingVideo != on else { return }
        peer.link.sendVideo(on)
        if on { peer.link.setVideoLevel(peer.level) }
    }
    private func connection(_ s: GroupSession, id: String, account: String) throws -> GroupPeer {
        let relay = alwaysRelay || !s.direct.contains(account)
        guard let media = s.media else { throw CoreError("call_media_unavailable") }
        let link = try media.link(peer: id, relayOnly: relay)
        let peer = GroupPeer(id: id, account: account, link: link, offerer: s.me < id, video: s.listedEntry(id)?.video ?? false)
        link.onEvent = { [weak self, weak s, weak peer] event in
            guard let self, let s, let peer else { return }
            Task { @MainActor in await self.linkEvent(s, peer, event) }
        }
        s.peers[id] = peer
        return peer
    }
    private func linkEvent(_ s: GroupSession, _ p: GroupPeer, _ event: CallMediaEvent) async {
        guard group === s, s.peers[p.id] === p, s.view.phase != .ended else { return }
        switch event {
        case .candidate(let c):
            await send(s, ["kind": "candidate", "to": .string(p.id), "candidate": c.json], to: p.account)
        case .connected:
            p.disconnectTask?.cancel()
            p.state = .connected
            s.hadOthers = true
            s.aloneSince = nil
            if s.view.phase != .active {
                s.ringTask?.cancel()
                update(s) { $0.phase = .active; $0.startedAt = Date(); $0.me = s.me; $0.transcribe = CallTranscribe(participants: [s.me]) }
                onConnected?(s.view)
                Task { await self.recordStarted(s) }
                Task { await self.announceGroupCap(s) }
            }
            await sendMedia(s, to: p)
            await securityCode(s)
            p.relayed = (await p.link.stats()).relayed
        case .disconnected:
            p.state = .reconnecting
            p.disconnectTask?.cancel()
            p.disconnectTask = Task { [weak self] in
                try? await self?.sleep(.seconds(8))
                guard let self, !Task.isCancelled, p.state != .connected else { return }
                await self.restartPeer(s, p)
            }
        case .failed:
            await restartPeer(s, p)
        case .tracks:
            // Transcribing here: this participant's audio is heard too.
            if s.transcribingNow { transcriber?.refresh(media: s.media) }
        case .screenStopped, .gathered:
            return
        }
        render(s)
    }
    private func shouldOffer(_ peer: GroupPeer?) -> Bool {
        // A hello following a join must leave the outstanding offer intact for its answer.
        guard let peer else { return true }
        return !peer.link.hasRemoteDescription && Date().timeIntervalSince(peer.createdAt) > GroupTiming.reconnect
    }
    /// Offer to a device (this device has the smaller id).
    private func offerTo(_ s: GroupSession, _ participant: String, account: String) async {
        guard shouldOffer(s.peers[participant]), s.offering.insert(participant).inserted else { return }
        defer { s.offering.remove(participant) }
        await key(s, participant)
        guard group === s, s.view.phase != .ended, shouldOffer(s.peers[participant]) else { return }
        closePeer(s, participant)
        guard let p = try? connection(s, id: participant, account: account) else { return }
        applyVideo(s, p)
        guard let sdp = try? await p.link.offer(), s.peers[participant] === p else { return }
        await send(s, ["kind": "offer", "to": .string(participant), "sdp": .string(sdp)], to: account)
    }
    private func answerOffer(_ s: GroupSession, from: String, account: String, sdp: String) async {
        if let existing = s.peers[from], existing.offerer, !existing.link.hasRemoteDescription, s.me < from { return }
        closePeer(s, from)
        await key(s, from)
        guard let p = try? connection(s, id: from, account: account) else { return }
        p.offerer = false
        guard let answer = try? await p.link.answer(offer: sdp) else { return }
        applyVideo(s, p)
        await addPending(s, p)
        await send(s, ["kind": "answer", "to": .string(from), "sdp": .string(answer)], to: account)
    }
    private func addPending(_ s: GroupSession, _ p: GroupPeer) async {
        guard p.link.hasRemoteDescription else { return }
        let queued = (s.early.removeValue(forKey: p.id) ?? []) + p.pending
        p.pending = []
        for c in queued { await p.link.add(candidate: c) }
    }
    private func closePeer(_ s: GroupSession, _ id: String) {
        guard let p = s.peers.removeValue(forKey: id) else { return }
        p.disconnectTask?.cancel()
        p.link.onEvent = nil
        p.link.close()
        if s.transcribingNow { transcriber?.refresh(media: s.media) }
    }
    /// A connection that failed: the offerer starts it again (fresh relay credentials).
    private func restartPeer(_ s: GroupSession, _ p: GroupPeer) async {
        guard group === s, s.peers[p.id] === p else { return }
        closePeer(s, p.id)
        render(s)
        guard s.listedEntry(p.id) != nil else { return }
        if s.me < p.id { await offerTo(s, p.id, account: p.account) }
        else { await send(s, ["kind": "hello", "to": .string(p.id)], to: p.account) }
    }
    private func sendMedia(_ s: GroupSession, to p: GroupPeer? = nil) async {
        var signal: [String: JSONValue] = ["kind": "media", "muted": .bool(s.view.muted), "camera": .bool(s.view.camera && s.seat)]
        if let p { signal["to"] = .string(p.id) }
        await send(s, signal, to: p?.account)
    }
    /// Everyone's fingerprints, sorted: every device in the call sees the same four.
    private func securityCode(_ s: GroupSession) async {
        guard let own = s.media?.fingerprint else { return }
        let prints = s.peers.values.filter { $0.state == .connected }.compactMap { callFingerprint($0.link.remoteDescription) }
        guard !prints.isEmpty else { return }
        let all = ([own.uppercased()] + prints).sorted()
        let label = all.joined(separator: ",")
        guard label != s.codeFor else { return }
        s.codeFor = label
        guard let r = try? await core.callOp("call_keys", [
            "chat_id": .string(s.chatId), "call_id": .string(s.id), "epoch_id": .string(s.epoch), "participants": [],
            "fingerprints": .array(all.map(JSONValue.string)),
        ]) else { return }
        let code = CallCode(emoji: r["code"]["emoji"].array?.compactMap(\.string) ?? [], names: r["code"]["names"].array?.compactMap(\.string) ?? [])
        let pq = r["post_quantum"] == .bool(true)
        if group === s, s.codeFor == label, code.emoji.count == 4 { update(s) { $0.code = code; $0.postQuantum = pq } }
    }
    /// Every 2 s: who is speaking; every 4 s: the video level per connection.
    private func startMonitor(_ s: GroupSession) {
        s.monitor = Task { [weak self, weak s] in
            var tick = 0
            while !Task.isCancelled {
                try? await self?.sleep(.seconds(2))
                guard let self, let s, self.group === s, s.view.phase != .ended else { return }
                tick += 1
                var changed = false
                let streams = s.peers.values.filter(\.link.sendingVideo).count
                let device = self.groupDevice()
                for p in Array(s.peers.values) {
                    let stats = await p.link.stats()
                    let speaking = (stats.audioLevel ?? 0) > 0.04
                    if speaking != p.speaking { p.speaking = speaking; changed = true }
                    if let relayed = stats.relayed, relayed != p.relayed { p.relayed = relayed; changed = true }
                    if tick % 2 == 0, p.link.sendingVideo {
                        p.cpuStrikes = stats.cpuLimited ? p.cpuStrikes + 1 : 0
                        let level = GroupVideoLevels.level(available: stats.available, streams: streams, cpuLimited: p.cpuStrikes >= 2, device: device)
                        if level != p.level { p.level = level; p.link.setVideoLevel(level) }
                    }
                }
                if changed { self.render(s) }
            }
        }
    }

    // MARK: seats and check-ins

    private func list(_ s: GroupSession, _ record: JSONValue) {
        let now = Date()
        var next: [(String, GroupListed)] = []
        for p in record["participants"].array ?? [] {
            guard let id = p["participant"].string, let account = p["account_id"].string else { continue }
            next.append((id, GroupListed(account: account, participant: id, video: p["video"].bool ?? false, since: s.listedEntry(id)?.since ?? now)))
        }
        s.listed = next
        s.direct = Set(record["direct"].array?.compactMap(\.string) ?? [])
        if let seats = record["video_seats"].int { s.view.group?.videoSeats = seats }
        if let max = record["max_participants"].int { s.view.group?.maxParticipants = max }
    }
    /// The server's answer to a check-in: drop devices that left, follow video seats, and reach
    /// devices we still have no connection with.
    private func reconcile(_ s: GroupSession, _ record: JSONValue) async {
        list(s, record)
        guard let mine = s.listedEntry(s.me) else { return await finishGroup(s, .answeredElsewhere, leave: false) }
        s.seat = mine.video
        for id in Array(s.peers.keys) where s.listedEntry(id) == nil { closePeer(s, id) }
        for (id, listed) in s.listed where id != s.me {
            if let peer = s.peers[id] {
                if peer.video != listed.video {
                    peer.video = listed.video
                    applyVideo(s, peer)
                }
            }
            let canRetry = s.me < id ? shouldOffer(s.peers[id]) : s.peers[id] == nil
            if canRetry, Date().timeIntervalSince(max(listed.since, s.joinedAt)) > GroupTiming.reconnect {
                var entry = listed
                entry.since = Date()
                s.setListed(id, entry)
                if s.me < id { Task { await self.offerTo(s, id, account: listed.account) } }
                else { await send(s, ["kind": "hello", "to": .string(id)], to: listed.account) }
            }
        }
        if s.others == 0, s.hadOthers, s.aloneSince == nil { s.aloneSince = Date() }
        if s.others > 0 { s.aloneSince = nil }
        render(s)
        if let since = s.aloneSince, Date().timeIntervalSince(since) > GroupTiming.alone { await finishGroup(s, .completed, leave: true) }
    }
    private func checkIn(_ s: GroupSession) async {
        do {
            let record = try await core.callOp("call_join", ["call_id": .string(s.id), "participant": .string(s.me),
                                                             "media": .string(s.seat ? "video" : "audio")])
            if group === s { await reconcile(s, record) }
        } catch {
            let text = String(describing: error)
            if group === s, text.contains("call_ended") || text.contains("410") { await finishGroup(s, .completed, leave: false) }
        }
    }

    // MARK: history lines

    private func record(_ s: GroupSession, outcome: String, seconds: Int) async {
        for attempt in 0..<4 {
            do {
                _ = try await core.callOp("call_record", [
                    "chat_id": .string(s.chatId), "call_id": .string(s.id), "media": .string(s.view.media.rawValue),
                    "outcome": .string(outcome), "seconds": .number(Double(seconds)),
                ])
                break
            } catch {
                try? await sleep(.milliseconds(800 * (attempt + 1)))
            }
        }
        await core.callRefreshChat(s.chatId)
    }
    /// The starter's device writes "Group voice call started" once someone is connected.
    private func recordStarted(_ s: GroupSession) async {
        guard s.starter, !s.startedRecorded else { return }
        s.startedRecorded = true
        let task = Task { await self.record(s, outcome: "started", seconds: 0) }
        s.startedLine = task
        await task.value
    }

    // MARK: lifecycle

    private func prepare(_ s: GroupSession, _ record: JSONValue, media: GroupCallMedia) async throws {
        s.epoch = record["epoch_id"].string ?? ""
        s.ice = CallIceServer.list(record["ice_servers"])
        s.joinedAt = Date()
        list(s, record)
        s.seat = s.listedEntry(s.me)?.video ?? false
        update(s) { $0.postQuantum = record["post_quantum"] == .bool(true); $0.me = s.me }
        try media.prepare(iceServers: s.ice, me: s.me)
        s.media = media
        await key(s, s.me)
        s.heartbeat = Task { [weak self, weak s] in
            while !Task.isCancelled {
                try? await self?.sleep(GroupTiming.heartbeat)
                guard let self, let s, self.group === s, s.view.phase != .ended else { return }
                await self.checkIn(s)
            }
        }
        startMonitor(s)
        render(s)
    }

    func finishGroup(_ s: GroupSession, _ reason: CallEnd, leave: Bool) async {
        guard s.view.phase != .ended else { return }
        s.heartbeat?.cancel()
        s.monitor?.cancel()
        s.ringTask?.cancel()
        let wasActive = s.view.phase == .active
        // Transcribing here: the running section ends with the call (before the audio goes).
        if s.transcribingNow || s.sectionStart != nil { await endGroupSection(s) }
        update(s) { $0.phase = .ended; $0.ended = reason; $0.camera = false }
        for id in Array(s.peers.keys) { closePeer(s, id) }
        s.media?.close()
        groupHandled.insert(s.id)
        onEnded?(s.view)
        // "Call ended" briefly, then closed, without waiting for the leave and the history line.
        let delay = wasActive || reason != .completed ? CallEndedScreen.milliseconds : 0
        Task { [weak self] in
            try? await self?.sleep(.milliseconds(delay))
            guard let self else { return }
            if self.group === s { self.group = nil }
            if self.current?.id == s.id, self.current?.phase == .ended, self.current?.keepsEndedScreen != true { self.current = nil }
            self.minimized = false
        }
        if leave, !s.me.isEmpty {
            await send(s, ["kind": "leave"])
            // The last one out writes how the call went (the starter's device wrote "started").
            if let left = try? await core.callOp("call_leave", ["call_id": .string(s.id)]), left["ended"].bool == true {
                await s.startedLine?.value
                let answered = left["answered"].bool == true
                await record(s, outcome: answered ? "completed" : "missed", seconds: answered ? left["seconds"].int ?? 0 : 0)
            }
        }
        running[s.chatId] = nil
        if !s.transcript.isEmpty { Task { await self.recordGroupTranscript(s) } }
    }

    /// A join refused for its seats: `call_full` ends; `video_full` offers audio only.
    private func refused(_ view: CallView, _ error: Error) -> Bool {
        let text = String(describing: error)
        var next = view
        if text.contains("video_full") {
            next.phase = .incoming
            next.group?.videoFull = true
            showGroup(next)
            return true
        }
        if text.contains("call_full") || text.contains("call_ended") || text.contains("410") {
            next.phase = .ended
            next.ended = text.contains("call_full") ? .callFull : .callGone
            showGroup(next)
            Task { [weak self] in
                try? await self?.sleep(.seconds(4))
                if self?.current?.id == next.id, self?.current?.phase == .ended { self?.current = nil }
            }
            return true
        }
        return false
    }

    func startGroup(chatId: String, media kind: CallMediaKind) async {
        guard !groupActive, let me = core.callSelfId,
              var view = groupView("pending-\(UUID().uuidString)", chatId: chatId, incoming: false, phase: .calling, media: kind, starter: me)
        else { return }
        let s = GroupSession(view: view, account: me, starter: true)
        group = s
        showGroup(view)
        guard let media = makeGroupMedia?() else {
            update(s) { $0.phase = .ended; $0.ended = .failed }
            return
        }
        guard await media.requestMicrophone() else { return await finishGroup(s, .microphone, leave: false) }
        let started: JSONValue
        do {
            started = try await core.callOp("call_start", ["chat_id": .string(chatId), "media": .string(kind.rawValue)])
        } catch {
            let text = String(describing: error)
            if text.contains("group_call_running") {
                // Someone started one a moment ago: join it instead (the next poll lists it).
                group = nil
                for _ in 0..<8 where running[chatId] == nil {
                    await poll()
                    try? await sleep(.milliseconds(400))
                }
                return await joinGroup(chatId: chatId, media: kind, existing: view)
            }
            return await finishGroup(s, text.contains("account_suspended") ? .notAllowed : .failed, leave: false)
        }
        guard group === s, let id = started["id"].string else { return }
        s.id = id
        s.me = started["participant"].string ?? ""
        view.id = id
        update(s) { $0.id = id }
        onOutgoing?(s.view)
        groupHandled.insert(id)
        do { try await prepare(s, started, media: media) } catch { return await finishGroup(s, .failed, leave: true) }
        if kind == .video, s.seat { await setGroupCamera(true) }
        await send(s, ["kind": "join", "media": .string(kind.rawValue)])
        let ring = (started["ring_seconds"].int ?? 45) + 15
        s.ringTask = Task { [weak self] in
            try? await self?.sleep(.seconds(ring))
            guard let self, !Task.isCancelled, self.group === s, !s.hadOthers else { return }
            await self.finishGroup(s, .nobodyJoined, leave: true)
        }
    }

    func joinGroup(chatId: String, media kind: CallMediaKind, existing: CallView? = nil) async {
        guard let runningCall = running[chatId] ?? existing.map({ RunningGroupCall(id: $0.id, chatId: chatId, media: $0.media, count: 1, videoCount: 0, joined: false) }),
              let me = core.callSelfId,
              var view = existing ?? groupView(runningCall.id, chatId: chatId, incoming: true, phase: .connecting, media: runningCall.media, starter: me)
        else { return }
        view.phase = .connecting
        let s = GroupSession(view: view, account: me, starter: false)
        group = s
        showGroup(view)
        guard let media = makeGroupMedia?() else {
            update(s) { $0.phase = .ended; $0.ended = .failed }
            return
        }
        guard await media.requestMicrophone() else { return await finishGroup(s, .microphone, leave: false) }
        s.me = (try? await core.callOp("call_participant", [:]))?["participant"].string ?? ""
        let joined: JSONValue
        do {
            joined = try await core.callOp("call_join", ["call_id": .string(runningCall.id), "participant": .string(s.me),
                                                         "media": .string(kind.rawValue)])
        } catch {
            group = nil
            if !refused(view, error) {
                view.phase = .ended
                view.ended = .failed
                showGroup(view)
            }
            return
        }
        s.id = runningCall.id
        groupHandled.insert(runningCall.id)
        update(s) { $0.group?.videoFull = false }
        do { try await prepare(s, joined, media: media) } catch { return await finishGroup(s, .failed, leave: true) }
        onConnected?(s.view)
        if kind == .video, s.seat, s.view.media == .video, groupWantCamera { await setGroupCamera(true) }
        await send(s, ["kind": "join", "media": .string(kind.rawValue)])
    }

    public func join(chatId: String, media: CallMediaKind) async {
        guard !groupActive, session.map({ $0.view.phase == .ended }) ?? true else { return }
        groupWantCamera = true
        await joinGroup(chatId: chatId, media: media)
    }

    func onGroupSignal(_ o: JSONValue) async {
        guard let s = group, s.id == o["call_id"].string, s.view.phase != .ended else { return }
        let sig = o["signal"]
        let from = sig["from"].string ?? ""
        let sender = o["sender_id"].string ?? ""
        guard from != s.me, sig["to"].string.map({ $0 == s.me }) ?? true else { return }
        // Another device of this account joined: the server moves the seat; the check-in ends here.
        if sender == s.account {
            if sig["kind"].string == "join" { await checkIn(s) }
            return
        }
        switch sig["kind"].string ?? "" {
        case "transcribe":
            guard s.view.phase == .active, let state = sig["state"].string else { break }
            s.accounts[from] = sender
            if state == "cap", let level = sig["level"].int {
                await applyGroupTranscribe(s, .cap(by: from, level: level, power: sig["power"].int ?? 1))
            } else if let section = sig["section"].string, let event = CallTranscribeEvent(state: state, by: from, section: section) {
                // A device not yet listed here (it just joined) counts once the list catches up.
                if s.view.transcribe?.participants.contains(from) == false, s.listedEntry(from) != nil { await syncGroupTranscribe(s) }
                await applyGroupTranscribe(s, event)
            }
        case "join":
            if s.listedEntry(from) == nil {
                s.setListed(from, GroupListed(account: sender, participant: from, video: sig["media"].string == "video", since: Date()))
            }
            if s.peers[from] != nil { closePeer(s, from) }
            if s.me < from { await offerTo(s, from, account: sender) }
            else { await send(s, ["kind": "hello", "to": .string(from)], to: sender) }
            await checkIn(s)
        case "hello":
            if s.me < from { await offerTo(s, from, account: sender) }
        case "offer":
            if let sdp = sig["sdp"].string { await answerOffer(s, from: from, account: sender, sdp: sdp) }
        case "answer":
            if let p = s.peers[from], p.offerer, let sdp = sig["sdp"].string, !p.link.hasRemoteDescription {
                try? await p.link.accept(answer: sdp)
                await addPending(s, p)
            }
        case "candidate":
            guard let c = CallCandidate(sig["candidate"]) else { break }
            if let p = s.peers[from] {
                if p.link.hasRemoteDescription { await p.link.add(candidate: c) } else { p.pending.append(c) }
            } else {
                s.early[from, default: []].append(c)
            }
        case "media":
            if let p = s.peers[from] {
                p.muted = sig["muted"].bool ?? false
                p.camera = sig["camera"].bool ?? false
                render(s)
            }
        case "leave":
            closePeer(s, from)
            s.removeListed(from)
            if s.others == 0, s.hadOthers, s.aloneSince == nil { s.aloneSince = Date() }
            render(s)
        default: break
        }
    }

    /// The poll's group calls: Join buttons, the incoming sheet, and the sheet going away.
    func onGroupCalls(_ list: [JSONValue]) async {
        let me = core.callSelfId
        var next: [String: RunningGroupCall] = [:]
        for c in list {
            guard let id = c["id"].string, let chat = c["conversation_id"].string, c["state"].string != "ended" else { continue }
            let people = c["participants"].array ?? []
            guard !people.isEmpty else { continue }
            next[chat] = RunningGroupCall(id: id, chatId: chat, media: c["media"].string == "video" ? .video : .audio, count: people.count,
                                          videoCount: people.filter { $0["video"].bool == true }.count, joined: c["joined"].bool == true)
        }
        if next != running { running = next }
        // The incoming sheet goes away when the call stops ringing, ends or this account joined elsewhere.
        if let view = current, view.group != nil, view.phase == .incoming, group?.id != view.id {
            let live = list.first { $0["id"].string == view.id }
            if live == nil || live?["state"].string != "ringing" || live?["joined"].bool == true {
                onEnded?(view)
                current = nil
            }
        }
        for c in list {
            guard let id = c["id"].string, let chat = c["conversation_id"].string, c["state"].string == "ringing",
                  c["joined"].bool != true, c["caller_id"].string != me, !groupHandled.contains(id) else { continue }
            groupHandled.insert(id)
            if let current, current.phase != .ended { continue }
            guard var view = groupView(id, chatId: chat, incoming: true, phase: .incoming, media: c["media"].string == "video" ? .video : .audio,
                                       starter: c["caller_id"].string ?? "") else { continue }
            let people = c["participants"].array ?? []
            view.group?.participants = people.compactMap { p in
                guard let pid = p["participant"].string, let account = p["account_id"].string else { return nil }
                let who = core.callMember(account)
                return CallParticipant(id: pid, personId: who.personId, name: who.name, video: p["video"].bool ?? false)
            }
            let seats = c["video_seats"].int ?? GroupSeats.video
            view.group?.videoSeats = seats
            view.group?.maxParticipants = c["max_participants"].int ?? GroupSeats.total
            view.group?.videoFull = view.media == .video && people.filter { $0["video"].bool == true }.count >= seats
            view.postQuantum = c["post_quantum"].bool ?? core.callChatPostQuantum(chat)
            showGroup(view)
            onIncoming?(view)
        }
    }

    // MARK: controls

    func acceptGroup(video: Bool) async {
        guard let view = current, let g = view.group, view.phase == .incoming else { return }
        // Video full: the main button joins with audio only.
        let media: CallMediaKind = view.media == .video && !g.videoFull ? .video : .audio
        groupWantCamera = video
        await joinGroup(chatId: view.chatId, media: media, existing: view)
    }
    func declineGroup() {
        guard let view = current, view.group != nil, view.phase == .incoming else { return }
        groupHandled.insert(view.id)
        onEnded?(view)
        current = nil
    }
    func hangUpGroup() async {
        if let view = current, view.group != nil, view.phase == .ended { current = nil; return }
        guard let s = group else { return declineGroup() }
        await finishGroup(s, .completed, leave: true)
    }
    func toggleGroupMute() {
        guard let s = group, s.view.phase != .ended else { return }
        update(s) { $0.muted.toggle() }
        s.media?.setMuted(s.view.muted)
        transcriber?.setMuted(s.view.muted)
        render(s)
        Task { await sendMedia(s) }
    }
    func setGroupCamera(_ on: Bool) async {
        guard let s = group, s.view.phase != .ended, let media = s.media else { return }
        if on {
            if !s.seat {
                // Take a video seat first (the server checks they aren't all taken).
                do {
                    let record = try await core.callOp("call_join", ["call_id": .string(s.id), "participant": .string(s.me), "media": "video"])
                    await reconcile(s, record)
                } catch {
                    if String(describing: error).contains("video_full") {
                        onNotice?(GroupCallText.cameraFull(s.view.group?.videoSeats ?? GroupSeats.video))
                    }
                    return
                }
                guard s.seat else { return }
            }
            guard await media.setCamera(true, facing: s.view.facing) else {
                onNotice?(L10n.Calls.cameraNeededApple)
                return
            }
            update(s) { $0.camera = true; $0.canSwitch = media.canSwitchCamera }
        } else {
            _ = await media.setCamera(false, facing: s.view.facing)
            update(s) { $0.camera = false }
        }
        for p in s.peers.values { applyVideo(s, p) }
        render(s)
        await sendMedia(s)
    }
    func switchGroupCamera() async {
        guard let s = group, s.view.camera, let facing = await s.media?.switchCamera() else { return }
        update(s) { $0.facing = facing }
        mediaRevision += 1
    }

    /// Tests: the mesh as this device sees it.
    public var groupDebug: (id: String, me: String, seat: Bool, peers: [(id: String, state: CallParticipant.State, offerer: Bool)])? {
        guard let s = group else { return nil }
        return (s.id, s.me, s.seat, s.peers.values.map { ($0.id, $0.state, $0.offerer) }.sorted { $0.id < $1.id })
    }
}

// MARK: the demo's group calls (web demo-group.ts)

/// Simulated on this device (no microphone or camera, nothing sent). Calling a group: its members
/// join one after another (a video call fills the three video seats first, everyone after that is
/// audio only); an incoming group call (`-SHIncomingCall <group chat id>`) shows the sheet and, once
/// joined, the others are already there. The history gets the same lines an account's group call writes.
@MainActor
final class DemoGroupCalls {
    unowned let engine: DemoCallEngine
    private var run = 0
    static let code = CallCode(emoji: ["🦊", "🎸", "🌵", "⚓"], names: ["fox", "guitar", "cactus", "anchor"])
    static let joinMs = 1600
    init(engine: DemoCallEngine) { self.engine = engine }

    private func later(_ ms: Int, _ body: @escaping @MainActor () -> Void) {
        let token = run
        Task { [weak self] in
            try? await self?.engine.sleep(.milliseconds(ms))
            guard let self, self.run == token else { return }
            body()
        }
    }
    private func members(_ chatId: String) -> [(id: String, name: String)] { engine.groupChat?(chatId)?.members ?? [] }
    private func view(_ chatId: String, incoming: Bool, phase: CallPhase, media: CallMediaKind, starter: (id: String, name: String)) -> CallView? {
        guard let info = engine.groupChat?(chatId) else { return nil }
        var view = CallView(id: "demo-group-call-\(UUID().uuidString)", chatId: chatId, personId: starter.id, title: info.title,
                            incoming: incoming, phase: phase, media: media)
        view.demo = true
        view.videoAllowed = true
        view.canSwitch = true
        view.postQuantum = engine.postQuantum
        view.group = GroupCallState(starterId: starter.id, starterName: starter.name)
        return view
    }
    private func me(_ call: CallView) -> CallParticipant {
        CallParticipant(id: "me", personId: "me", name: "You", isSelf: true, video: call.media == .video, camera: call.camera, muted: call.muted)
    }
    /// A simulated member joins: video while a video seat is free, else audio only.
    private func arrive(_ who: (id: String, name: String), index: Int) {
        guard var call = engine.current, var g = call.group, call.phase != .ended,
              g.participants.count < g.maxParticipants, !g.participants.contains(where: { $0.personId == who.id }) else { return }
        let video = call.media == .video && g.participants.filter(\.video).count < g.videoSeats
        let seated = g.participants.first { $0.isSelf }?.video ?? false
        g.participants.append(CallParticipant(id: "\(who.id):demo", personId: who.id, name: who.name, video: video,
                                              camera: video && seated, muted: index % 3 == 2))
        call.group = g
        call.remoteCamera = g.participants.contains { !$0.isSelf && $0.camera }
        if call.phase != .active {
            call.phase = .active
            call.startedAt = Date()
            call.code = Self.code
            call.relayed = engine.alwaysRelay
            if !call.incoming { record(call, .started, seconds: 0) }
        }
        engine.current = call
        engine.mediaRevision += 1
    }
    private func record(_ call: CallView, _ outcome: CallRecord.Outcome, seconds: Int) {
        var view = call
        if call.incoming { view.personId = call.group?.starterId ?? call.personId }
        engine.record(view, CallRecord(media: call.media.rawValue, outcome: outcome, seconds: seconds, outgoing: !call.incoming, group: true))
    }
    private func enter(_ call: CallView, camera: Bool, others: [(id: String, name: String)], delay: Int) {
        var call = call
        call.camera = camera && call.media == .video
        let mine = me(call)
        call.group?.participants = [mine]
        engine.current = call
        engine.minimized = false
        for (i, who) in others.enumerated() {
            later(delay + i * Self.joinMs) { [weak self] in self?.arrive(who, index: i) }
        }
    }
    func start(chatId: String, media: CallMediaKind) {
        guard let call = view(chatId, incoming: false, phase: .calling, media: media, starter: ("me", "You")) else { return }
        run += 1
        // `-SHCallAnswer never|decline|busy`: nobody joins (the "Leave a message" button).
        let others = engine.answer == .answer ? Array(members(chatId).prefix(4)) : []
        enter(call, camera: media == .video, others: others, delay: Self.joinMs)
    }
    func incoming(chatId: String, video: Bool) {
        let people = members(chatId)
        guard let starter = people.first, var call = view(chatId, incoming: true, phase: .incoming, media: video ? .video : .audio, starter: starter)
        else { return }
        run += 1
        let already = Array(people.prefix(2))
        call.group?.participants = already.map { CallParticipant(id: "\($0.id):demo", personId: $0.id, name: $0.name, video: video) }
        engine.running[chatId] = RunningGroupCall(id: call.id, chatId: chatId, media: call.media, count: already.count,
                                                  videoCount: video ? already.count : 0, joined: false)
        engine.current = call
        engine.minimized = false
        later(45_000) { [weak self] in
            if self?.engine.current?.id == call.id, self?.engine.current?.phase == .incoming { self?.engine.current = nil }
        }
    }
    func accept(video: Bool) {
        guard var call = engine.current, let g = call.group, call.phase == .incoming else { return }
        run += 1
        let others = g.participants.map { (id: $0.personId, name: $0.name) }
        call.phase = .connecting
        engine.running[call.chatId] = nil
        enter(call, camera: video && !g.videoFull, others: others, delay: 500)
    }
    func join(chatId: String, media: CallMediaKind) {
        guard engine.current.map({ $0.phase == .ended }) ?? true else { return }
        let runningCall = engine.running[chatId]
        let people = members(chatId)
        guard let call = view(chatId, incoming: true, phase: .connecting, media: runningCall?.media ?? media,
                              starter: people.first ?? ("me", "You")) else { return }
        run += 1
        engine.running[chatId] = nil
        enter(call, camera: media == .video, others: Array(people.prefix(max(1, runningCall?.count ?? 2))), delay: 500)
    }
    func decline() {
        guard engine.current?.phase == .incoming else { return }
        run += 1
        engine.current = nil
    }
    func hangUp() {
        guard var call = engine.current else { return }
        if call.phase == .ended { engine.current = nil; return }
        if call.phase == .incoming { return decline() }
        run += 1
        let wasActive = call.phase == .active
        let seconds = call.startedAt.map { Int(Date().timeIntervalSince($0).rounded()) } ?? 0
        call.phase = .ended
        call.ended = wasActive ? .completed : .nobodyJoined
        call.camera = false
        engine.current = call
        // In the demo you are the last one out: the line says how it went.
        record(call, wasActive ? .completed : .missed, seconds: wasActive ? seconds : 0)
        engine.running[call.chatId] = nil
        later(CallEndedScreen.milliseconds) { [weak self] in
            if self?.engine.current?.id == call.id, self?.engine.current?.keepsEndedScreen != true { self?.engine.current = nil }
            self?.engine.minimized = false
        }
    }
    func toggleMute() {
        guard var call = engine.current, call.phase != .ended else { return }
        call.muted.toggle()
        let muted = call.muted
        let people = (call.group?.participants ?? []).map { var p = $0; if p.isSelf { p.muted = muted }; return p }
        call.group?.participants = people
        engine.current = call
    }
    func setCamera(_ on: Bool) {
        guard var call = engine.current, var g = call.group, call.phase != .ended else { return }
        let mine = g.participants.first { $0.isSelf }
        if on, !(mine?.video ?? false), !g.cameraAvailable { return }
        call.camera = on
        g.participants = g.participants.map { var p = $0; if p.isSelf { p.video = p.video || on; p.camera = on }; return p }
        call.group = g
        engine.current = call
    }
}
