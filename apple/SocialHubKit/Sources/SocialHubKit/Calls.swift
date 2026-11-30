// One-to-one voice calls (docs/specs/calls.md): models, the texts the call screen shows, and the
// call engine. The engine mirrors the web's `frontend/src/lib/calls/engine.ts` step for step:
// the shared Rust core (through `CallCore`: the same ops as the web worker) starts calls, seals
// and opens every signal with the chat's MLS-derived call key and derives the media key
// material and the security code; the app's `CallMedia` (LiveKit's WebRTC with its frame
// cryptor, AES-GCM frame encryption in the same format as the web worker) moves the audio.
//
// Generic on purpose (video and group calls later, docs/plans/calls-video-groups.md): signals
// name participants (`account:join`), keys are per participant and key index.
//
// Web counterparts: frontend/src/lib/calls/state.ts, frontend/src/lib/calls/engine.ts,
// frontend/src/lib/calls/demo.ts
import Foundation
import Observation

/// A call in the chat history (`{"call": {media, outcome, seconds, caller}}` in the encrypted
/// message; web `CallRecord`).
public struct CallRecord: Codable, Hashable, Sendable {
    public enum Outcome: String, Codable, Sendable { case completed, declined, missed, cancelled, busy, failed }
    public var media: String
    public var outcome: Outcome
    public var seconds: Int
    /// This account called.
    public var outgoing: Bool
    public init(media: String = "audio", outcome: Outcome, seconds: Int, outgoing: Bool) {
        self.media = media; self.outcome = outcome; self.seconds = seconds; self.outgoing = outgoing
    }
    /// A received history line, or nil when the message is not a call.
    public static func received(_ json: JSONValue, selfId: String?) -> CallRecord? {
        guard let outcome = json["outcome"].string.flatMap(Outcome.init(rawValue:)) else { return nil }
        return CallRecord(media: json["media"].string ?? "audio", outcome: outcome, seconds: json["seconds"].int ?? 0,
                          outgoing: selfId != nil && json["caller"].string == selfId)
    }
    /// "Missed" styling: a call this account did not make and did not take.
    public var missed: Bool { outcome != .completed && !outgoing }
}

public enum CallPhase: String, Sendable { case calling, ringing, incoming, connecting, active, ended }
public enum CallEnd: String, Sendable {
    case completed, declined, missed, cancelled, busy, failed
    case answeredElsewhere = "answered_elsewhere"
    case notAllowed = "not_allowed"
    case microphone
}
public struct CallCode: Equatable, Sendable {
    public var emoji: [String]
    public var names: [String]
    public init(emoji: [String], names: [String]) { self.emoji = emoji; self.names = names }
}
public struct CallView: Equatable, Sendable, Identifiable {
    public var id: String
    public var chatId: String
    public var personId: String
    public var title: String
    public var incoming: Bool
    public var phase: CallPhase
    public var startedAt: Date?
    public var muted = false
    public var relayed: Bool?
    public var code: CallCode?
    public var ended: CallEnd?
    public var demo = false
    public init(id: String, chatId: String, personId: String, title: String, incoming: Bool, phase: CallPhase) {
        self.id = id; self.chatId = chatId; self.personId = personId; self.title = title; self.incoming = incoming; self.phase = phase
    }
}

/// The call screen's texts (web `state.ts`, same wording).
public enum CallText {
    public static func duration(_ seconds: Int) -> String {
        let s = max(0, seconds)
        let ss = String(format: "%02d", s % 60)
        if s >= 3600 { return "\(s / 3600):\(String(format: "%02d", s / 60 % 60)):\(ss)" }
        return "\(s / 60):\(ss)"
    }
    public static func status(_ call: CallView, now: Date) -> String {
        switch call.phase {
        case .ended: return end(call.ended)
        case .calling: return "Calling…"
        case .ringing: return "Ringing…"
        case .incoming: return "Incoming voice call"
        case .connecting: return "Connecting…"
        case .active: return duration(Int(now.timeIntervalSince(call.startedAt ?? now)))
        }
    }
    public static func end(_ end: CallEnd?) -> String {
        switch end {
        case .declined: return "Declined"
        case .missed: return "No answer"
        case .cancelled: return "Call cancelled"
        case .busy: return "Busy"
        case .failed: return "Call failed. Check your connection and try again."
        case .answeredElsewhere: return "Answered on another device"
        case .notAllowed: return "You can only call people you’re connected with."
        case .microphone: return "SocialHub needs your microphone for calls."
        default: return "Call ended"
        }
    }
    public static func codeLabel(_ code: CallCode) -> String { "Security code: \(code.names.joined(separator: ", "))" }
    public static func compare(_ name: String) -> String { "Compare these with \(name). If they match, nobody else can listen in." }
    /// The history line (core `call_line`, web demo): "Voice call · 4:12", "Missed voice call".
    /// A call's length in the history: "48 s", "4 min", "1 h 2 min" (core `call_duration`).
    public static func historyDuration(_ seconds: Int) -> String {
        let s = max(0, seconds)
        if s < 60 { return "\(s) s" }
        let minutes = (s + 30) / 60
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
    }
    /// The history line (core `call_line`, web `callLabel`): "Voice call · 4 min", "Missed voice call",
    /// "Declined voice call", "Call cancelled".
    public static func line(_ outcome: CallRecord.Outcome, seconds: Int) -> String {
        switch outcome {
        case .completed: return "Voice call · \(historyDuration(seconds))"
        case .declined: return "Declined voice call"
        case .cancelled: return "Call cancelled"
        case .busy: return "Voice call · busy"
        case .failed: return "Call failed"
        case .missed: return "Missed voice call"
        }
    }
    /// A history line's text from its record (also for lines saved with older wording).
    public static func line(_ record: CallRecord) -> String { line(record.outcome, seconds: record.seconds) }
    public static let relayed = "Relayed · your IP address is hidden"
    public static let encrypted = "End-to-end encrypted"
    public static let relaySetting = "Always relay calls to hide my IP address"
    public static let relayNote = "Calls with people you haven’t met in person always go through SocialHub’s relay, so neither of you learns the other’s IP address. Turn this on to relay every call. Relayed calls stay end-to-end encrypted; the relay only passes on scrambled audio."
}

/// The DTLS fingerprint of an SDP (both go into the security code; web `fingerprint`).
public func callFingerprint(_ sdp: String?) -> String? {
    guard let sdp else { return nil }
    for line in sdp.split(whereSeparator: \.isNewline) where line.hasPrefix("a=fingerprint:") {
        let parts = line.split(separator: " ")
        if parts.count == 2 { return parts[1].uppercased() }
    }
    return nil
}

/// An ICE candidate as signals carry it (the browser's `RTCIceCandidateInit` JSON).
public struct CallCandidate: Equatable, Sendable {
    public var candidate: String
    public var sdpMid: String?
    public var sdpMLineIndex: Int?
    public init(candidate: String, sdpMid: String?, sdpMLineIndex: Int?) {
        self.candidate = candidate; self.sdpMid = sdpMid; self.sdpMLineIndex = sdpMLineIndex
    }
    public var json: JSONValue {
        var o: [String: JSONValue] = ["candidate": .string(candidate)]
        if let sdpMid { o["sdpMid"] = .string(sdpMid) }
        if let sdpMLineIndex { o["sdpMLineIndex"] = .number(Double(sdpMLineIndex)) }
        return .object(o)
    }
    public init?(_ json: JSONValue) {
        guard let c = json["candidate"].string else { return nil }
        self.init(candidate: c, sdpMid: json["sdpMid"].string, sdpMLineIndex: json["sdpMLineIndex"].int)
    }
}
public struct CallIceServer: Equatable, Sendable {
    public var urls: [String]
    public var username: String?
    public var credential: String?
    public static func list(_ json: JSONValue) -> [CallIceServer] {
        (json.array ?? []).map { s in
            CallIceServer(urls: s["urls"].array?.compactMap(\.string) ?? s["urls"].string.map { [$0] } ?? [],
                          username: s["username"].string, credential: s["credential"].string)
        }
    }
}

public enum CallMediaEvent: Sendable {
    case candidate(CallCandidate)
    case connected
    case disconnected
    case failed
}
/// The platform's WebRTC side (the app: LiveKit's WebRTC with `RTCFrameCryptor`). Frames are
/// encrypted with AES-GCM keys derived (HKDF-SHA256, salt `frameSalt`, 128 zero bytes of info)
/// from the key material `setKey` gets; the receiver decrypts with the peer's.
@MainActor
public protocol CallMedia: AnyObject {
    var onEvent: ((CallMediaEvent) -> Void)? { get set }
    /// Microphone permission (false: the call ends with `.microphone`).
    func requestMicrophone() async -> Bool
    /// A peer connection with the microphone track; `relayOnly`: only relay candidates.
    func prepare(iceServers: [CallIceServer], relayOnly: Bool, me: String) throws
    func setKey(participant: String, material: Data, index: Int)
    /// The participant whose frames arrive (decrypted with their key).
    func setPeer(_ participant: String)
    func offer() async throws -> String
    /// Applies the remote offer and returns the local answer.
    func answer(offer: String) async throws -> String
    func accept(answer: String) async throws
    func add(candidate: CallCandidate) async
    func setMuted(_ muted: Bool)
    var localDescription: String? { get }
    var remoteDescription: String? { get }
    /// Whether the selected candidate pair goes through the relay.
    func relayed() async -> Bool?
    func close()
}
public extension CallMedia {
    static var frameSalt: Data { Data("SocialHubCallFrameKey".utf8) }
}

/// The core ops the engine uses (LiveSession implements it).
@MainActor
public protocol CallCore: AnyObject {
    func callOp(_ op: String, _ args: JSONValue) async throws -> JSONValue
    var callSelfId: String? { get }
    /// A one-to-one chat's title and other person (app person id).
    func callChat(_ id: String) -> (title: String, personId: String)?
    func callRefreshChat(_ id: String) async
}

@MainActor
@Observable
public final class CallEngine {
    public private(set) var current: CallView?
    public var minimized = false
    /// Settings → Privacy and security: "Always relay calls to hide my IP address".
    public var alwaysRelay = false

    /// The app: CallKit and tones (iOS), sounds (macOS).
    @ObservationIgnored public var onIncoming: ((CallView) -> Void)?
    @ObservationIgnored public var onRinging: (() -> Void)?
    @ObservationIgnored public var onConnected: ((CallView) -> Void)?
    @ObservationIgnored public var onEnded: ((CallView) -> Void)?

    @ObservationIgnored let core: CallCore
    @ObservationIgnored let makeMedia: () -> CallMedia
    @ObservationIgnored let sleep: LiveSleep
    @ObservationIgnored var session: Session?
    @ObservationIgnored var cursor = 0
    @ObservationIgnored var handled = Set<String>()
    @ObservationIgnored var early: [String: [JSONValue]] = [:]
    @ObservationIgnored var pollTask: Task<Void, Never>?
    @ObservationIgnored var active = true

    final class Session {
        var view: CallView
        let caller: Bool
        var epoch: String
        var me: String
        var peer: String?
        var callerId: String
        var media: CallMedia?
        var offer: String?
        var candidates: [(from: String, candidate: CallCandidate)] = []
        var outgoing: [CallCandidate] = []
        var answerSent: Bool
        var keysFor = Set<String>()
        var recorded: Bool
        var ringTask: Task<Void, Never>?
        init(view: CallView, caller: Bool, epoch: String, me: String, callerId: String, answerSent: Bool, recorded: Bool) {
            self.view = view; self.caller = caller; self.epoch = epoch; self.me = me; self.callerId = callerId
            self.answerSent = answerSent; self.recorded = recorded
        }
    }

    public init(core: CallCore, media: @escaping () -> CallMedia, sleep: @escaping LiveSleep = { try await Task.sleep(for: $0) }) {
        self.core = core
        self.makeMedia = media
        self.sleep = sleep
    }

    // MARK: polling

    /// Poll for signals and calls: fast during a call, slower otherwise (web `interval`).
    public func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.poll()
                let busy = self.session.map { $0.view.phase != .ended } ?? false
                let ms = busy ? (self.session?.view.phase == .active ? 1500 : 500) : (self.active ? 3000 : 15000)
                try? await self.sleep(.milliseconds(ms))
            }
        }
    }
    public func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }
    public func setAppActive(_ value: Bool) { active = value }

    @ObservationIgnored var polling = false
    public func poll() async {
        guard !polling else { return }
        polling = true
        defer { polling = false }
        guard let r = try? await core.callOp("call_poll", ["after": .number(Double(cursor)), "wait": 0]) else { return }
        cursor = max(cursor, r["cursor"].int ?? 0)
        for s in r["signals"].array ?? [] { await onSignal(s) }
        await onCalls(r["calls"].array ?? [])
    }

    // MARK: helpers

    private func send(_ s: Session, _ signal: [String: JSONValue]) async {
        var body = signal
        body["from"] = .string(s.me)
        _ = try? await core.callOp("call_signal", ["chat_id": .string(s.view.chatId), "call_id": .string(s.view.id),
                                                  "epoch_id": .string(s.epoch), "signal": .object(body)])
    }
    private func setState(_ id: String, _ state: String, _ reason: String? = nil) async throws {
        var args: [String: JSONValue] = ["call_id": .string(id), "state": .string(state)]
        if let reason { args["reason"] = .string(reason) }
        _ = try await core.callOp("call_state", .object(args))
    }
    private func show(_ s: Session) {
        session = s
        current = s.view
        minimized = false
    }
    private func update(_ s: Session, _ change: (inout CallView) -> Void) {
        change(&s.view)
        if current?.id == s.view.id || session === s { current = s.view }
    }
    private func keys(_ s: Session) async {
        guard let peer = s.peer else { return }
        let wanted = [s.me, peer].filter { !s.keysFor.contains($0) }
        guard !wanted.isEmpty, let r = try? await core.callOp("call_keys", [
            "chat_id": .string(s.view.chatId), "call_id": .string(s.view.id), "epoch_id": .string(s.epoch),
            "participants": .array(wanted.map(JSONValue.string)),
        ]) else { return }
        for p in wanted {
            guard let text = r["media"][p].string, let material = Data(base64Encoded: text) else { continue }
            s.media?.setKey(participant: p, material: material, index: 0)
            s.keysFor.insert(p)
        }
    }
    private func securityCode(_ s: Session) async {
        guard let local = callFingerprint(s.media?.localDescription), let remote = callFingerprint(s.media?.remoteDescription),
              let r = try? await core.callOp("call_keys", [
                  "chat_id": .string(s.view.chatId), "call_id": .string(s.view.id), "epoch_id": .string(s.epoch),
                  "participants": [], "fingerprints": [.string(local), .string(remote)],
              ]) else { return }
        let code = CallCode(emoji: r["code"]["emoji"].array?.compactMap(\.string) ?? [],
                            names: r["code"]["names"].array?.compactMap(\.string) ?? [])
        if session === s, code.emoji.count == 4 { update(s) { $0.code = code } }
    }
    private func connectMedia(_ s: Session, _ servers: [CallIceServer], relay: Bool) throws {
        let media = makeMedia()
        s.media = media
        media.onEvent = { [weak self, weak s] event in
            guard let self, let s else { return }
            Task { @MainActor in await self.mediaEvent(s, event) }
        }
        try media.prepare(iceServers: servers, relayOnly: relay || alwaysRelay, me: s.me)
    }
    private func mediaEvent(_ s: Session, _ event: CallMediaEvent) async {
        guard session === s, s.view.phase != .ended else { return }
        switch event {
        case .candidate(let c):
            if !s.caller && !s.answerSent { s.outgoing.append(c); return }
            var signal: [String: JSONValue] = ["kind": "candidate", "candidate": c.json]
            if let peer = s.peer { signal["to"] = .string(peer) }
            await send(s, signal)
        case .connected:
            if s.view.phase != .active {
                update(s) { $0.phase = .active; $0.startedAt = Date() }
                onConnected?(s.view)
                await securityCode(s)
            }
            if let relayed = await s.media?.relayed() { update(s) { $0.relayed = relayed } }
        case .disconnected:
            Task { [weak self] in
                try? await self?.sleep(.seconds(10))
                guard let self, self.session === s, s.view.phase != .ended, s.view.phase != .active else { return }
                await self.finish(s, .failed, tell: true)
            }
        case .failed:
            await finish(s, .failed, tell: true)
        }
    }
    private func addCandidates(_ s: Session) async {
        guard let peer = s.peer, s.media?.remoteDescription != nil else { return }
        let ready = s.candidates.filter { $0.from == peer }
        s.candidates.removeAll { $0.from == peer }
        for c in ready { await s.media?.add(candidate: c.candidate) }
    }

    /// End the call on this device; `tell` sends hang up or decline to the other side first.
    func finish(_ s: Session, _ reason: CallEnd, tell: Bool) async {
        guard s.view.phase != .ended else { return }
        let wasActive = s.view.phase == .active
        let seconds = s.view.startedAt.map { Int(Date().timeIntervalSince($0).rounded()) } ?? 0
        s.ringTask?.cancel()
        update(s) { $0.phase = .ended; $0.ended = reason }
        s.media?.close()
        handled.insert(s.view.id)
        onEnded?(s.view)
        let server: String = switch reason {
        case .completed, .declined, .missed, .cancelled, .busy: reason.rawValue
        default: "failed"
        }
        if tell && reason != .answeredElsewhere {
            let kind = s.view.incoming && !wasActive && reason == .declined ? "decline" : "hangup"
            await send(s, ["kind": .string(kind)])
            try? await setState(s.view.id, "ended", server)
        }
        // The caller's device writes the history line (an ordinary encrypted chat message).
        if s.caller, !s.recorded, ![.notAllowed, .microphone].contains(reason) {
            s.recorded = true
            _ = try? await core.callOp("call_record", [
                "chat_id": .string(s.view.chatId), "call_id": .string(s.view.id), "media": "audio",
                "outcome": .string(wasActive ? "completed" : server), "seconds": .number(Double(wasActive ? seconds : 0)),
            ])
            await core.callRefreshChat(s.view.chatId)
        }
        Task { [weak self] in
            try? await self?.sleep(.milliseconds(2500))
            guard let self else { return }
            if self.session === s { self.session = nil }
            if self.current?.id == s.view.id, self.current?.phase == .ended { self.current = nil }
            self.minimized = false
        }
    }

    // MARK: incoming

    func onCalls(_ list: [JSONValue]) async {
        let me = core.callSelfId
        if let s = session, s.view.phase != .ended {
            let live = list.first { $0["id"].string == s.view.id }
            if !s.caller, s.view.phase == .incoming {
                if live == nil { await finish(s, .missed, tell: false) }
                else if live?["state"].string == "answered" { await finish(s, .answeredElsewhere, tell: false) }
            } else if live == nil, s.view.phase != .calling {
                await finish(s, s.view.phase == .active ? .completed : s.caller ? .missed : .cancelled, tell: false)
            }
        }
        for c in list {
            guard let id = c["id"].string, let chat = c["conversation_id"].string, c["caller_id"].string != me,
                  !handled.contains(id), c["state"].string == "ringing", c["media"].string == "audio" else { continue }
            handled.insert(id)
            let participant = (try? await core.callOp("call_participant", [:]))?["participant"].string ?? ""
            let epoch = early[id]?.first?["epoch_id"].string ?? ""
            if let s = session, s.view.phase != .ended {
                if !epoch.isEmpty {
                    let busy = Session(view: CallView(id: id, chatId: chat, personId: "", title: "", incoming: true, phase: .ended),
                                       caller: false, epoch: epoch, me: participant, callerId: "", answerSent: true, recorded: true)
                    await send(busy, ["kind": "busy"])
                }
                _ = s
                try? await setState(id, "ended", "busy")
                continue
            }
            guard let info = core.callChat(chat) else { continue }
            let view = CallView(id: id, chatId: chat, personId: info.personId, title: info.title, incoming: true, phase: .incoming)
            let next = Session(view: view, caller: false, epoch: epoch, me: participant, callerId: c["caller_id"].string ?? "",
                               answerSent: false, recorded: false)
            show(next)
            onIncoming?(view)
            for signal in early.removeValue(forKey: id) ?? [] { await onSignal(signal) }
        }
    }

    func onSignal(_ o: JSONValue) async {
        guard let callId = o["call_id"].string else { return }
        let sig = o["signal"]
        guard let s = session, s.view.id == callId else {
            if !handled.contains(callId) { early[callId, default: []].append(o) }
            return
        }
        let from = sig["from"].string ?? ""
        guard from != s.me, s.view.phase != .ended else { return }
        if s.epoch.isEmpty { s.epoch = o["epoch_id"].string ?? "" }
        let own = o["sender_id"].string == core.callSelfId
        let kind = sig["kind"].string ?? ""
        if !s.caller {
            if own {
                if s.view.phase == .incoming, kind == "accept" || kind == "answer" { await finish(s, .answeredElsewhere, tell: false) }
                if s.view.phase == .incoming, kind == "decline" { await finish(s, .declined, tell: false) }
                return
            }
            guard o["sender_id"].string == s.callerId else { return }
            switch kind {
            case "offer":
                s.offer = sig["sdp"].string
                s.peer = from
                if s.view.phase == .incoming { await send(s, ["kind": "ringing", "to": .string(from)]) }
            case "candidate":
                if let c = CallCandidate(sig["candidate"]) { s.candidates.append((from, c)); await addCandidates(s) }
            case "hangup":
                await finish(s, s.view.phase == .active ? .completed : .cancelled, tell: false)
            default: break
            }
            return
        }
        if own { return }
        if let to = sig["to"].string, to != s.me { return }
        switch kind {
        case "ringing":
            if s.view.phase == .calling { update(s) { $0.phase = .ringing }; onRinging?() }
        case "accept":
            if s.peer == nil { s.peer = from }
            if s.view.phase == .calling || s.view.phase == .ringing { update(s) { $0.phase = .connecting } }
        case "answer":
            if let peer = s.peer, peer != from { return }
            s.peer = from
            s.media?.setPeer(from)
            s.ringTask?.cancel()
            if s.view.phase != .active { update(s) { $0.phase = .connecting } }
            await keys(s)
            if let sdp = sig["sdp"].string { try? await s.media?.accept(answer: sdp) }
            await addCandidates(s)
        case "candidate":
            if let c = CallCandidate(sig["candidate"]) { s.candidates.append((from, c)); await addCandidates(s) }
        case "decline":
            await finish(s, .declined, tell: false)
            try? await setState(s.view.id, "ended", "declined")
        case "busy":
            await finish(s, .busy, tell: false)
        case "hangup":
            await finish(s, s.view.phase == .active ? .completed : .cancelled, tell: false)
        default: break
        }
    }

    // MARK: actions

    public func start(chatId: String) async {
        if let s = session, s.view.phase != .ended { return }
        guard let info = core.callChat(chatId) else { return }
        let draft = CallView(id: "pending-\(UUID().uuidString)", chatId: chatId, personId: info.personId, title: info.title,
                             incoming: false, phase: .calling)
        let s = Session(view: draft, caller: true, epoch: "", me: "", callerId: core.callSelfId ?? "", answerSent: true, recorded: true)
        show(s)
        let media = makeMedia()
        guard await media.requestMicrophone() else { return await finish(s, .microphone, tell: false) }
        let started: JSONValue
        do {
            started = try await core.callOp("call_start", ["chat_id": .string(chatId), "media": "audio"])
        } catch {
            let text = String(describing: error)
            let reason: CallEnd = ["not_connected", "guest_voice_only", "account_suspended"].contains { text.contains($0) }
                ? .notAllowed : text.contains("call_in_progress") ? .busy : .failed
            return await finish(s, reason, tell: false)
        }
        guard session === s, let id = started["id"].string else { return }
        update(s) { $0.id = id }
        s.epoch = started["epoch_id"].string ?? ""
        s.me = started["participant"].string ?? ""
        s.recorded = false
        handled.insert(id)
        do {
            s.media = media
            media.onEvent = { [weak self, weak s] event in
                guard let self, let s else { return }
                Task { @MainActor in await self.mediaEvent(s, event) }
            }
            try media.prepare(iceServers: CallIceServer.list(started["ice_servers"]),
                              relayOnly: (started["relay_required"].bool ?? true) || alwaysRelay, me: s.me)
            // Our own key first, so the first frames already leave encrypted.
            if let own = try? await core.callOp("call_keys", [
                "chat_id": .string(chatId), "call_id": .string(id), "epoch_id": .string(s.epoch), "participants": [.string(s.me)],
            ]), let material = own["media"][s.me].string.flatMap({ Data(base64Encoded: $0) }) {
                media.setKey(participant: s.me, material: material, index: 0)
                s.keysFor.insert(s.me)
            }
            let offer = try await media.offer()
            await send(s, ["kind": "offer", "sdp": .string(offer), "media": "audio"])
        } catch {
            return await finish(s, .failed, tell: true)
        }
        let ring = started["ring_seconds"].int ?? 45
        s.ringTask = Task { [weak self] in
            try? await self?.sleep(.seconds(ring))
            guard let self, !Task.isCancelled, self.session === s, s.view.phase == .calling || s.view.phase == .ringing else { return }
            await self.finish(s, .missed, tell: true)
        }
    }

    public func accept() async {
        guard let s = session, !s.caller, s.view.phase == .incoming else { return }
        update(s) { $0.phase = .connecting }
        do { try await setState(s.view.id, "answered") } catch { return await finish(s, .answeredElsewhere, tell: false) }
        let media = makeMedia()
        guard await media.requestMicrophone() else { return await finish(s, .microphone, tell: true) }
        guard let turn = try? await core.callOp("call_turn", ["call_id": .string(s.view.id)]) else {
            return await finish(s, .failed, tell: true)
        }
        // The offer may still be on its way.
        for _ in 0..<40 where s.offer == nil && session === s {
            await poll()
            if s.offer == nil { try? await sleep(.milliseconds(250)) }
        }
        guard let offer = s.offer, let peer = s.peer else { return await finish(s, .failed, tell: true) }
        do {
            s.media = media
            media.onEvent = { [weak self, weak s] event in
                guard let self, let s else { return }
                Task { @MainActor in await self.mediaEvent(s, event) }
            }
            try media.prepare(iceServers: CallIceServer.list(turn["ice_servers"]),
                              relayOnly: (turn["relay_required"].bool ?? true) || alwaysRelay, me: s.me)
            media.setPeer(peer)
            await keys(s)
            await send(s, ["kind": "accept", "to": .string(peer)])
            let answer = try await media.answer(offer: offer)
            await addCandidates(s)
            await send(s, ["kind": "answer", "to": .string(peer), "sdp": .string(answer)])
            s.answerSent = true
            for c in s.outgoing { await send(s, ["kind": "candidate", "to": .string(peer), "candidate": c.json]) }
            s.outgoing = []
        } catch {
            await finish(s, .failed, tell: true)
        }
    }
    public func decline() async {
        guard let s = session, !s.caller, s.view.phase == .incoming else { return }
        await finish(s, .declined, tell: true)
    }
    public func hangUp() async {
        guard let s = session else { return }
        if s.view.phase == .ended { current = nil; return }
        if !s.caller && s.view.phase == .incoming { return await decline() }
        await finish(s, s.view.phase == .active ? .completed : .cancelled, tell: true)
    }
    public func toggleMute() {
        guard let s = session, s.view.phase != .ended else { return }
        update(s) { $0.muted.toggle() }
        s.media?.setMuted(s.view.muted)
        var signal: [String: JSONValue] = ["kind": "media", "muted": .bool(s.view.muted)]
        if let peer = s.peer { signal["to"] = .string(peer) }
        Task { await send(s, signal) }
    }
    public func minimize() { if current != nil, current?.phase != .incoming { minimized = true } }
    public func restore() { minimized = false }
    public func dismiss() {
        if current?.phase == .ended { current = nil }
        minimized = false
    }
    /// The call screen or incoming sheet is up (the tab bar hides).
    public var screenOpen: Bool { current != nil && !minimized }
    /// The account's PushKit token (iOS VoIP pushes for incoming calls).
    public func registerVoipToken(_ token: String, environment: String) async {
        _ = try? await core.callOp("voip_token", ["token": .string(token), "platform": "ios", "environment": .string(environment)])
    }
}

extension LiveSession: CallCore {
    public func callOp(_ op: String, _ args: JSONValue) async throws -> JSONValue { try await call(op, args) }
    public var callSelfId: String? { status?.accountId }
    public func callChat(_ id: String) -> (title: String, personId: String)? {
        guard let chat = chat(id), chat.group == nil, let person = chat.personIds.first else { return nil }
        return (chat.title, person)
    }
    public func callRefreshChat(_ id: String) async { try? await readChat(id) }
}

/// What the call screen drives: the live engine or the demo's simulation.
@MainActor
public protocol CallSurface: AnyObject {
    var current: CallView? { get }
    var minimized: Bool { get set }
    var alwaysRelay: Bool { get set }
    func start(chatId: String) async
    func accept() async
    func decline() async
    func hangUp() async
    func toggleMute()
    func minimize()
    func restore()
    func dismiss()
}
extension CallEngine: CallSurface {}

/// The demo's calls: simulated on this device (no microphone, nothing sent). The person
/// "answers" after a moment; hanging up leaves the same history line a live call does
/// (web `frontend/src/lib/calls/demo.ts`). `-SHIncomingCall <chat id>` shows the incoming sheet.
@MainActor
@Observable
public final class DemoCallEngine: CallSurface {
    public private(set) var current: CallView?
    public var minimized = false
    public var alwaysRelay = false
    @ObservationIgnored let chat: (String) -> (title: String, personId: String)?
    @ObservationIgnored let record: (CallView, CallRecord) -> Void
    @ObservationIgnored let sleep: LiveSleep
    @ObservationIgnored var run = 0
    public static let code = CallCode(emoji: ["🐼", "🚲", "🌙", "🔑"], names: ["panda", "bicycle", "moon", "key"])

    public init(chat: @escaping (String) -> (title: String, personId: String)?, record: @escaping (CallView, CallRecord) -> Void,
                sleep: @escaping LiveSleep = { try await Task.sleep(for: $0) }) {
        self.chat = chat; self.record = record; self.sleep = sleep
    }
    private func later(_ ms: Int, _ body: @escaping @MainActor () -> Void) {
        let token = run
        Task { [weak self] in
            try? await self?.sleep(.milliseconds(ms))
            guard let self, self.run == token else { return }
            body()
        }
    }
    private func connect() {
        guard current != nil else { return }
        current?.phase = .connecting
        later(600) { [weak self] in
            guard let self, self.current?.phase == .connecting else { return }
            self.current?.phase = .active
            self.current?.startedAt = Date()
            self.current?.code = Self.code
            self.current?.relayed = self.alwaysRelay
        }
    }
    private func finish(_ reason: CallEnd) {
        guard var call = current, call.phase != .ended else { return }
        run += 1
        let wasActive = call.phase == .active
        let seconds = call.startedAt.map { Int(Date().timeIntervalSince($0).rounded()) } ?? 0
        call.phase = .ended
        call.ended = reason
        current = call
        let outcome = CallRecord.Outcome(rawValue: wasActive ? "completed" : reason.rawValue) ?? .missed
        record(call, CallRecord(outcome: outcome, seconds: wasActive ? seconds : 0, outgoing: !call.incoming))
        later(2500) { [weak self] in
            if self?.current?.id == call.id { self?.current = nil }
            self?.minimized = false
        }
    }
    public func start(chatId: String) async {
        if let c = current, c.phase != .ended { return }
        guard let info = chat(chatId) else { return }
        run += 1
        var view = CallView(id: "demo-call-\(UUID().uuidString)", chatId: chatId, personId: info.personId, title: info.title, incoming: false, phase: .calling)
        view.demo = true
        current = view
        minimized = false
        later(1000) { [weak self] in if self?.current?.phase == .calling { self?.current?.phase = .ringing } }
        later(2400) { [weak self] in
            if self?.current?.phase == .ringing || self?.current?.phase == .calling { self?.connect() }
        }
    }
    public func incoming(chatId: String) {
        if let c = current, c.phase != .ended { return }
        guard let info = chat(chatId) else { return }
        run += 1
        var view = CallView(id: "demo-call-\(UUID().uuidString)", chatId: chatId, personId: info.personId, title: info.title, incoming: true, phase: .incoming)
        view.demo = true
        current = view
        minimized = false
        later(45_000) { [weak self] in self?.finish(.missed) }
    }
    public func accept() async {
        guard current?.phase == .incoming else { return }
        run += 1
        connect()
    }
    public func decline() async { if current?.phase == .incoming { finish(.declined) } }
    public func hangUp() async {
        guard let call = current else { return }
        if call.phase == .ended { current = nil; return }
        finish(call.phase == .active ? .completed : call.phase == .incoming ? .declined : .cancelled)
    }
    public func toggleMute() { if current?.phase != .ended { current?.muted.toggle() } }
    public func minimize() { if current != nil, current?.phase != .incoming { minimized = true } }
    public func restore() { minimized = false }
    public func dismiss() {
        if current?.phase == .ended { current = nil }
        minimized = false
    }
}
