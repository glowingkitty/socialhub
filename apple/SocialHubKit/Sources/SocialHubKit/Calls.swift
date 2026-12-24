// One-to-one voice and video calls with screen sharing (docs/specs/calls.md): models, the texts
// the call screen shows, and the call engine. The engine mirrors the web's
// `frontend/src/lib/calls/engine.ts` step for step: the shared Rust core (through `CallCore`: the
// same ops as the web worker) starts calls, seals and opens every signal with the chat's
// MLS-derived call key and derives the media key material and the security code; the app's
// `CallMedia` (LiveKit's WebRTC with its frame cryptor, AES-GCM frame encryption in the same
// format as the web worker) moves audio, camera and screen on three fixed transceivers.
//
// Web counterparts: frontend/src/lib/calls/state.ts, frontend/src/lib/calls/engine.ts,
// frontend/src/lib/calls/demo.ts
import Foundation
import Observation

/// A call in the chat history (`{"call": {media, outcome, seconds, caller}}` in the encrypted
/// message; web `CallRecord`).
public struct CallRecord: Codable, Hashable, Sendable {
    public enum Outcome: String, Codable, Sendable { case started, completed, declined, missed, cancelled, busy, failed }
    public var media: String
    public var outcome: Outcome
    public var seconds: Int
    /// This account called.
    public var outgoing: Bool
    /// A group call's line ("Group voice call started"; docs/specs/calls.md "Group calls").
    public var group: Bool?
    public init(media: String = "audio", outcome: Outcome, seconds: Int, outgoing: Bool, group: Bool? = nil) {
        self.media = media; self.outcome = outcome; self.seconds = seconds; self.outgoing = outgoing; self.group = group
    }
    /// A received history line, or nil when the message is not a call.
    public static func received(_ json: JSONValue, selfId: String?) -> CallRecord? {
        guard let outcome = json["outcome"].string.flatMap(Outcome.init(rawValue:)) else { return nil }
        return CallRecord(media: json["media"].string ?? "audio", outcome: outcome, seconds: json["seconds"].int ?? 0,
                          outgoing: selfId != nil && json["caller"].string == selfId, group: json["group"].bool == true ? true : nil)
    }
    /// The accent colour: a call to this account that nobody took.
    public var missed: Bool { outcome == .missed && !outgoing }
}

public enum CallMediaKind: String, Sendable { case audio, video }
/// The header's one call button (web `ChatCallButton` `HOLD_MS`): a press this long is a video call.
public enum ChatCallHold { public static let seconds: Double = 0.45 }
public enum CameraFacing: String, Sendable { case front, back }
public enum CallPhase: String, Sendable { case calling, ringing, incoming, connecting, active, ended }
public enum CallEnd: String, Sendable {
    case completed, declined, missed, cancelled, busy, failed
    case answeredElsewhere = "answered_elsewhere"
    case notAllowed = "not_allowed"
    case microphone
    case guestLimit = "guest_daily_call_limit"
    /// Group calls: every seat is taken, the call ended before you joined, nobody joined.
    case callFull = "call_full"
    case callGone = "call_gone"
    case nobodyJoined = "nobody_joined"
    /// The call never connected: this device couldn't reach the call server or its relay, or the
    /// two devices couldn't reach each other (also when the other side reports it).
    case networkServer = "network_server"
    case networkPeer = "network_peer"
    /// Ends that mean the network kept the call from connecting (a reason, kept on screen).
    public var isNetwork: Bool { self == .networkServer || self == .networkPeer }
    /// A call this device couldn't start (refused before it rang): a guest over today's minutes,
    /// someone you haven't met, no microphone. Its reason stays on screen too (web `REFUSED_ENDS`).
    public var isRefused: Bool { self == .guestLimit || self == .notAllowed || self == .microphone }
    /// Ended calls whose screen stays with the reason until closed (web `keepsReason`).
    public var keepsReason: Bool { isNetwork || isRefused }
}
/// An answered call that finds no media path within this long ends with a network reason.
public enum CallConnect { public static let seconds = 20 }

/// How long "Call ended" shows before the call screen closes (web `ENDED_SCREEN_MS`).
public enum CallEndedScreen { public static let milliseconds = 1500 }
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
    public var media: CallMediaKind
    public var phase: CallPhase
    public var startedAt: Date?
    public var muted = false
    public var relayed: Bool?
    public var code: CallCode?
    /// Keys from the hybrid post-quantum suite and AES-256 media: from the chat's state at first,
    /// then from the core's `call_keys` answer (EncryptionLabel.swift; web `CallView.postQuantum`).
    public var postQuantum = false
    public var ended: CallEnd?
    /// This device's camera, which one, and whether there is another to switch to.
    public var camera = false
    public var facing: CameraFacing = .front
    public var canSwitch = false
    /// This device shares its screen.
    public var screen = false
    /// The other side's camera, screen and microphone (their `media` signals).
    public var remoteCamera = false
    public var remoteScreen = false
    public var remoteMuted = false
    /// Camera and screen sharing are allowed (no guest in the call; the server says).
    public var videoAllowed = false
    public var demo = false
    /// Call transcription (CallTranscribe.swift) once the call runs, this device's participant id
    /// in it, and whether this device can transcribe (the app with its on-device transcriber).
    public var transcribe: CallTranscribe?
    /// Group calls (mesh): the participants and seats (GroupCalls.swift). One-to-one calls leave it nil.
    public var group: GroupCallState?
    public var me = ""
    public var canTranscribe = false
    public init(id: String, chatId: String, personId: String, title: String, incoming: Bool, phase: CallPhase, media: CallMediaKind = .audio) {
        self.id = id; self.chatId = chatId; self.personId = personId; self.title = title; self.incoming = incoming; self.phase = phase
        self.media = media
    }
    /// Video fills the screen: their camera or screen, or your own camera.
    public var videoLayout: Bool {
        phase != .ended && (remoteScreen || remoteCamera || camera)
    }
}

/// The call screen's texts (web `state.ts`, same wording).
/// Calls only between people marked as met (owner, 6 Dec 2026; docs/specs/calls.md "Who can call
/// whom"; web `lib/calls/met.ts`, same wording). The server says per 1:1 chat whether the other
/// person is met (`met`) and refuses other calls (`403 not_met`).
public enum CallMet {
    public static var needsMet: String { L10n.Calls.needMet }

    /// Why the chat's call button is locked, or nil when calling is allowed. Chats without the
    /// server's answer (the demo, older servers) are callable unless they came through a link.
    public static func lockedReason(met: Bool?, link: String?) -> String? {
        if met ?? (link == nil) { return nil }
        return link == "received" ? L10n.Calls.needMetTapMet : L10n.Calls.needMetOnceConnected
    }

    public static func lockedReason(_ conversation: Conversation) -> String? {
        lockedReason(met: conversation.met, link: conversation.link)
    }
}

public enum CallText {
    /// "0:42", "12:03", "1:02:05" (the same in every language).
    public static func duration(_ seconds: Int) -> String {
        L10nFormat.clock(TimeInterval(max(0, seconds)))
    }
    public static func status(_ call: CallView, now: Date) -> String {
        if call.phase != .ended, call.group != nil { return GroupCallText.status(call, now: now) }
        switch call.phase {
        case .ended: return end(call.ended)
        case .calling: return L10n.Calls.statusCalling
        case .ringing: return L10n.Calls.statusRinging
        case .incoming: return call.media == .video ? L10n.Calls.statusIncomingVideo : L10n.Calls.statusIncomingVoice
        case .connecting: return L10n.Calls.statusConnecting
        case .active: return duration(Int(now.timeIntervalSince(call.startedAt ?? now)))
        }
    }
    public static func end(_ end: CallEnd?) -> String {
        switch end {
        case .declined: return L10n.Calls.endDeclined
        case .missed: return L10n.Calls.endNoAnswer
        case .cancelled: return L10n.Calls.endCancelled
        case .busy: return L10n.Calls.endBusy
        case .failed: return L10n.Calls.endFailed
        case .answeredElsewhere: return L10n.Calls.endAnsweredElsewhere
        case .notAllowed: return CallMet.needsMet
        case .guestLimit: return L10n.Calls.endGuestMinutes
        case .microphone: return L10n.Calls.endMicrophone
        case .callFull: return L10n.Calls.endGroupFull(count: GroupSeats.total)
        case .callGone: return L10n.Calls.endGroupGone
        case .nobodyJoined: return L10n.Calls.endNobodyJoined
        case .networkServer: return L10n.Calls.endNetworkServer
        case .networkPeer: return L10n.Calls.endNetworkPeer
        default: return L10n.Calls.endEnded
        }
    }
    public static func codeLabel(_ code: CallCode) -> String { L10n.Calls.a11ySecurityCode(words: code.names.joined(separator: ", ")) }
    /// The one line under the security code (Verify encryption; web `CallScreen`).
    public static func compare(_ name: String) -> String { L10n.Calls.verifyCompare(name: name) }
    /// The call menu's item that shows the security code (hidden by default; owner, 30 Nov 2026).
    public static var verify: String { L10n.Calls.verifyEncryption }
    /// A call's length in the history: "48 s", "4 min 12 s", "4 min", "1 h 2 min" (core `call_duration`).
    public static func historyDuration(_ seconds: Int) -> String {
        let s = max(0, seconds)
        if s < 60 { return L10n.Calls.durationSeconds(seconds: s) }
        if s < 3600 { return s % 60 == 0 ? L10n.Calls.durationMinutes(minutes: s / 60) : L10n.Calls.durationMinutesSeconds(minutes: s / 60, seconds: s % 60) }
        let m = s % 3600 / 60
        return m == 0 ? L10n.Calls.durationHours(hours: s / 3600) : L10n.Calls.durationHoursMinutes(hours: s / 3600, minutes: m)
    }
    /// The history line (core `call_line`, web `callLabel`). Every line names the media (owner,
    /// 5 Dec 2026): "Voice call started", "Voice call · Outgoing · 4 min 12 s" (with `outgoing`),
    /// "Missed voice call", "Declined video call", "Video call cancelled".
    public static func line(_ outcome: CallRecord.Outcome, seconds: Int, media: String = "audio", outgoing: Bool? = nil, group: Bool = false) -> String {
        if group { return groupLine(outcome, seconds: seconds, media: media, outgoing: outgoing) }
        let video = media == "video"
        switch outcome {
        case .started: return video ? L10n.Calls.lineVideoStarted : L10n.Calls.lineVoiceStarted
        case .completed:
            let duration = historyDuration(seconds)
            guard let outgoing else { return video ? L10n.Calls.lineVideoCompleted(duration: duration) : L10n.Calls.lineVoiceCompleted(duration: duration) }
            if outgoing { return video ? L10n.Calls.lineVideoOutgoing(duration: duration) : L10n.Calls.lineVoiceOutgoing(duration: duration) }
            return video ? L10n.Calls.lineVideoIncoming(duration: duration) : L10n.Calls.lineVoiceIncoming(duration: duration)
        case .declined: return video ? L10n.Calls.lineVideoDeclined : L10n.Calls.lineVoiceDeclined
        case .cancelled: return video ? L10n.Calls.lineVideoCancelled : L10n.Calls.lineVoiceCancelled
        case .busy: return video ? L10n.Calls.lineVideoBusy : L10n.Calls.lineVoiceBusy
        case .failed: return video ? L10n.Calls.lineVideoFailed : L10n.Calls.lineVoiceFailed
        case .missed: return video ? L10n.Calls.lineVideoMissed : L10n.Calls.lineVoiceMissed
        }
    }
    private static func groupLine(_ outcome: CallRecord.Outcome, seconds: Int, media: String, outgoing: Bool?) -> String {
        let video = media == "video"
        let title = video ? L10n.Calls.groupVideoTitle : L10n.Calls.groupVoiceTitle
        let kind = video ? L10n.Calls.groupVideoKind : L10n.Calls.groupVoiceKind
        switch outcome {
        case .started: return L10n.Calls.groupLineStarted(title: title)
        case .completed:
            let duration = historyDuration(seconds)
            guard let outgoing else { return L10n.Calls.groupLineCompleted(title: title, duration: duration) }
            let direction = outgoing ? L10n.Calls.outgoing : L10n.Calls.incoming
            return L10n.Calls.groupLineDirectional(title: title, direction: direction, duration: duration)
        case .declined: return L10n.Calls.groupLineDeclined(kind: kind)
        case .cancelled: return L10n.Calls.groupLineCancelled(title: title)
        case .busy: return L10n.Calls.groupLineBusy(title: title)
        case .failed: return L10n.Calls.groupLineFailed(title: title)
        case .missed: return L10n.Calls.groupLineMissed(kind: kind)
        }
    }

    /// A history line's text from its record (also for lines saved with older wording).
    public static func line(_ record: CallRecord) -> String {
        line(record.outcome, seconds: record.seconds, media: record.media, outgoing: record.outgoing, group: record.group == true)
    }
    /// Under the line: the direction (unless the line already says it) and the time.
    public static func detail(_ record: CallRecord, time: String) -> String {
        record.outcome == .completed ? time : detail(outgoing: record.outgoing, time: time)
    }
    /// "Outgoing · 14:05" / "Incoming · 14:05".
    public static func detail(outgoing: Bool, time: String) -> String {
        outgoing ? L10n.Calls.detailOutgoing(time: time) : L10n.Calls.detailIncoming(time: time)
    }
    public static var relayed: String { L10n.Calls.relayed }
    public static var sharing: String { L10n.Calls.sharingScreen }
    public static var shareOnComputer: String { L10n.Calls.screenShareComputer }
    public static var relaySetting: String { L10n.Calls.relayToggle }
    public static var relayNote: String { L10n.Calls.relayNote }
}

/// Encoder limits per bandwidth level (web `VIDEO_LEVELS`, same numbers): the camera trades
/// resolution and frame rate for smoothness; a shared screen keeps its resolution.
public enum CallVideoLevels {
    public struct Limits: Equatable, Sendable {
        public var maxBitrate: Int
        public var scaleResolutionDownBy: Double
        public var maxFramerate: Int
    }
    public static let camera: [Limits] = [
        Limits(maxBitrate: 1_200_000, scaleResolutionDownBy: 1, maxFramerate: 30),
        Limits(maxBitrate: 450_000, scaleResolutionDownBy: 2, maxFramerate: 24),
        Limits(maxBitrate: 180_000, scaleResolutionDownBy: 4, maxFramerate: 15),
    ]
    public static let screen: [Limits] = [
        Limits(maxBitrate: 1_500_000, scaleResolutionDownBy: 1, maxFramerate: 15),
        Limits(maxBitrate: 700_000, scaleResolutionDownBy: 1, maxFramerate: 8),
        Limits(maxBitrate: 300_000, scaleResolutionDownBy: 1.5, maxFramerate: 4),
    ]
    /// The level for an available outgoing bitrate (bits per second).
    public static func level(available: Double?) -> Int {
        guard let available, available > 0 else { return 0 }
        if available >= 700_000 { return 0 }
        if available >= 280_000 { return 1 }
        return 2
    }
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
    /// The other side's camera or screen track arrived (the views redraw).
    case tracks
    /// The system ended this device's screen sharing (the picker's stop, a window closed).
    case screenStopped
    /// Candidate gathering ended (no more local candidates will come).
    case gathered
}
/// The platform's WebRTC side (the app: LiveKit's WebRTC with `RTCFrameCryptor`). Three fixed
/// transceivers: audio, camera, screen (VP8). Frames are encrypted with AES-GCM keys derived
/// (HKDF-SHA256, salt `frameSalt`, 128 zero bytes of info) from the key material `setKey` gets.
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
    /// The camera on or off (false: no permission or no camera).
    func setCamera(_ on: Bool, facing: CameraFacing) async -> Bool
    /// Front ↔ back (phones) or the next camera (Macs); nil when there is no other.
    func switchCamera() async -> CameraFacing?
    var canSwitchCamera: Bool { get }
    /// Screen sharing on or off (macOS: the system picker; false when cancelled or unsupported).
    func setScreen(_ on: Bool) async -> Bool
    var supportsScreenShare: Bool { get }
    /// Encoder limits for a bandwidth level (`CallVideoLevels`).
    func setVideoLevel(_ level: Int)
    func availableOutgoingBitrate() async -> Double?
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
    /// The chat runs on the hybrid post-quantum suite (the core's chat list; EncryptionLabel).
    func callChatPostQuantum(_ id: String) -> Bool
    /// A group chat's title (nil: not a group this device knows).
    func callGroup(_ id: String) -> String?
    /// An account's app person id and name ("me" and "You" for this account).
    func callMember(_ accountId: String) -> (personId: String, name: String)
    /// Call summaries (CallSummaries.swift): a call's transcript parts in a chat, whether it has a
    /// summary, and this account's own name for the summary's input.
    func callTranscripts(_ chatId: String, call: String) -> [CallTranscriptRecord]
    func callHasSummary(_ chatId: String, call: String) -> Bool
    var callSelfName: String { get }
}
public extension CallCore {
    func callChatPostQuantum(_ id: String) -> Bool { false }
    func callGroup(_ id: String) -> String? { nil }
    func callMember(_ accountId: String) -> (personId: String, name: String) {
        accountId == callSelfId ? ("me", L10n.Calls.you) : ("acct:\(accountId)", L10n.Calls.someone)
    }
}

/// What the call screen drives: the live engine or the demo's simulation.
@MainActor
public protocol CallSurface: AnyObject {
    var current: CallView? { get }
    var minimized: Bool { get set }
    var alwaysRelay: Bool { get set }
    /// Bumped when video tracks change (the views redraw).
    var mediaRevision: Int { get }
    var supportsScreenShare: Bool { get }
    func start(chatId: String, media: CallMediaKind) async
    /// Group calls running in your groups, by chat id (the Join button and the chat list's phone).
    var running: [String: RunningGroupCall] { get }
    /// Join the group call running in a chat (its Join button), with or without video.
    func join(chatId: String, media: CallMediaKind) async
    func accept(video: Bool) async
    func decline() async
    func hangUp() async
    func toggleMute()
    func setCamera(_ on: Bool) async
    func switchCamera() async
    func setScreen(_ on: Bool) async
    /// Call transcription: start (`request`), answer the prompt (`allow`, `decline`) or `stop`.
    func transcribe(_ action: CallTranscribeAction) async
    /// Reads again whether this device can transcribe (the speech model may have arrived).
    func refreshTranscribeReady()
    func minimize()
    func restore()
    func dismiss()
}
public extension CallSurface {
    func refreshTranscribeReady() {}
    /// A call is running or ringing in this chat (the chat list's indicator, the header control).
    func inChat(_ chatId: String) -> Bool {
        guard let c = current else { return false }
        return c.chatId == chatId && c.phase != .ended && c.phase != .incoming
    }
    /// The call is minimised and still running or ringing.
    var minimizedCall: CallView? {
        guard minimized, let c = current, c.phase != .ended, c.phase != .incoming else { return nil }
        return c
    }
    /// The Transcribe toggle: start, decline while asked, or stop (nothing when this device can't start it).
    func toggleTranscribe() async {
        refreshTranscribeReady()
        guard let c = current, c.phase == .active, let action = c.transcribe?.toggleAction(canTranscribe: c.canTranscribe) else { return }
        await transcribe(action)
    }
    /// The call is being transcribed (the toggle glows for everyone; also on the pill).
    var transcribing: Bool { current?.phase == .active && current?.transcribe?.on == true }
}

@MainActor
@Observable
public final class CallEngine: CallSurface {
    public internal(set) var current: CallView?
    public internal(set) var running: [String: RunningGroupCall] = [:]
    public var minimized = false
    /// Settings → Privacy and security: "Always relay calls to hide my IP address".
    public var alwaysRelay = false
    public internal(set) var mediaRevision = 0

    /// The app: CallKit and tones (iOS), sounds (macOS).
    @ObservationIgnored public var onIncoming: ((CallView) -> Void)?
    @ObservationIgnored public var onOutgoing: ((CallView) -> Void)?
    @ObservationIgnored public var onConnected: ((CallView) -> Void)?
    @ObservationIgnored public var onEnded: ((CallView) -> Void)?
    /// The app's on-device transcriber (nil: this device can't transcribe calls).
    @ObservationIgnored public var transcriber: CallTranscriber?
    /// The app's on-device summarizer (Apple Intelligence; nil or `model == nil`: this device can't).
    @ObservationIgnored public var summarizer: CallSummarizer?
    /// What this device can do for the election: the transcriber's level, raised to 4 when it can
    /// also summarize with Apple Intelligence (3 with an offline model).
    var transcribeCap: CallTranscribeCap {
        guard let transcriber, transcriber.ready else { return CallTranscribeCap(level: 0, power: transcriber?.capability.power ?? 1) }
        let cap = transcriber.capability
        let level = summarizer?.model == nil ? min(cap.level, 2) : CallTranscribeCap.summaryLevel
        return CallTranscribeCap(level: max(level, cap.level), power: cap.power)
    }

    @ObservationIgnored let core: CallCore
    @ObservationIgnored let makeMedia: () -> CallMedia
    @ObservationIgnored let sleep: LiveSleep
    @ObservationIgnored var session: Session?
    @ObservationIgnored var cursor = 0
    @ObservationIgnored var handled = Set<String>()
    @ObservationIgnored var early: [String: [JSONValue]] = [:]
    @ObservationIgnored var pollTask: Task<Void, Never>?
    @ObservationIgnored var active = true
    /// The camera was paused because the app went to the background (iOS can't film then).
    @ObservationIgnored var cameraPaused = false
    /// iOS can't film in the background; a Mac window can (false there).
    @ObservationIgnored public var pausesCameraInBackground = true
    /// Picture in Picture on iOS (multitasking camera access): the camera keeps filming while
    /// the app is in the background (`setBackgroundCamera`).
    @ObservationIgnored var backgroundCamera = false
    /// The app: the system call screen's mute follows the in-app button (CallKit on iOS).
    @ObservationIgnored public var onMuteChanged: ((Bool) -> Void)?
    /// Group calls (GroupCalls.swift): the mesh's media (nil: this device can't do group calls),
    /// the running group call, and what the device says about heat and battery.
    @ObservationIgnored public var makeGroupMedia: (() -> GroupCallMedia)?
    @ObservationIgnored var group: GroupSession?
    @ObservationIgnored var groupHandled = Set<String>()
    @ObservationIgnored var groupWantCamera = true
    @ObservationIgnored public var groupDevice: () -> GroupDeviceState = { GroupDeviceState.current() }
    /// A short message for the person (the app shows a toast).
    @ObservationIgnored public var onNotice: ((String) -> Void)?
    @ObservationIgnored public var onDiagnosticEvent: ((DiagnosticEvent, [UInt64]) -> Void)?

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
        var startedRecorded = false
        var startedLine: Task<Void, Never>?
        var level = 0
        var ringTask: Task<Void, Never>?
        var adaptTask: Task<Void, Never>?
        /// Started when the call is answered: no media path by then ends it with a network reason.
        var connectTask: Task<Void, Never>?
        /// Only relay candidates are allowed, how many this device gathered, and whether gathering ended.
        var relayOnly = false
        var relayCandidates = 0
        var gathered = false
        /// Call transcription on this device: the transcriber runs; what it heard in the current
        /// section (times from the section's start); the sections kept for the chat.
        var transcribingNow = false
        var sectionStart: Date?
        var resumedAt: TimeInterval = 0
        var heard: [CallHeardSegment] = []
        var transcript: [CallTranscriptSection] = []
        init(view: CallView, caller: Bool, epoch: String, me: String, callerId: String, answerSent: Bool, recorded: Bool) {
            self.view = view; self.caller = caller; self.epoch = epoch; self.me = me; self.callerId = callerId
            self.answerSent = answerSent; self.recorded = recorded
        }
    }

    /// How long an answered call may look for a media path (`CallConnect.seconds`; tests shorten it).
    @ObservationIgnored public var connectSeconds = Double(CallConnect.seconds)

    public init(core: CallCore, media: @escaping () -> CallMedia, sleep: @escaping LiveSleep = { try await Task.sleep(for: $0) }) {
        self.core = core
        self.makeMedia = media
        self.sleep = sleep
    }

    /// The running call's media (the views draw its video tracks).
    public var currentMedia: CallMedia? { session?.media }
    public var supportsScreenShare: Bool { session?.media?.supportsScreenShare ?? false }

    // MARK: polling

    /// Poll for signals and calls: fast during a call, slower otherwise (web `interval`).
    public func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.poll()
                let busy = self.session.map { $0.view.phase != .ended } ?? false
                let ms = self.groupActive ? 1000 : busy ? (self.session?.view.phase == .active ? 1500 : 500) : (self.active ? 3000 : 15000)
                try? await self.sleep(.milliseconds(ms))
            }
        }
    }
    public func stopPolling() {
        pollTask?.cancel()
        pollTask = nil
    }
    /// The app went to the background or came back: polling slows down, and the camera pauses
    /// while the app can't film (iOS), then resumes.
    public func setAppActive(_ value: Bool) {
        active = value
        guard pausesCameraInBackground, let s = session, s.view.phase == .active else { return }
        Task {
            if !value, s.view.camera, !backgroundCamera {
                cameraPaused = true
                await setCamera(false)
            } else if value, cameraPaused {
                cameraPaused = false
                await setCamera(true)
            }
        }
    }

    /// Picture in Picture started (true) or ended (false) on iOS: while it shows, the camera may
    /// film in the background, so a paused camera comes back; when it ends with the app still in
    /// the background, the camera pauses as before.
    public func setBackgroundCamera(_ allowed: Bool) {
        backgroundCamera = allowed
        guard pausesCameraInBackground, let s = session, s.view.phase == .active else { return }
        Task {
            if allowed, cameraPaused {
                cameraPaused = false
                await setCamera(true)
            } else if !allowed, !active, s.view.camera {
                cameraPaused = true
                await setCamera(false)
            }
        }
    }

    @ObservationIgnored var polling = false
    public func poll() async {
        guard !polling else { return }
        polling = true
        defer { polling = false }
        guard let r = try? await core.callOp("call_poll", ["after": .number(Double(cursor)), "wait": 0]) else { return }
        cursor = max(cursor, r["cursor"].int ?? 0)
        let list = r["calls"].array ?? []
        // Group calls go to the mesh (GroupCalls.swift); everything else is one-to-one.
        let groups = Set(list.filter { $0["kind"].string == "group" }.compactMap { $0["id"].string })
        for s in r["signals"].array ?? [] {
            if let id = s["call_id"].string, groups.contains(id) || group?.id == id || groupHandled.contains(id) { await onGroupSignal(s) }
            else { await onSignal(s) }
        }
        await onCalls(list.filter { $0["kind"].string != "group" })
        await onGroupCalls(list.filter { $0["kind"].string == "group" })
    }

    // MARK: helpers

    private func send(_ s: Session, _ signal: [String: JSONValue]) async {
        var body = signal
        body["from"] = .string(s.me)
        _ = try? await core.callOp("call_signal", ["chat_id": .string(s.view.chatId), "call_id": .string(s.view.id),
                                                  "epoch_id": .string(s.epoch), "signal": .object(body)])
    }
    /// Tells the other side what this device sends. Async callers await the returned task, so the
    /// signal is out (and in order) when `setCamera`/`setScreen` return.
    @discardableResult
    private func sendMedia(_ s: Session) -> Task<Void, Never>? {
        guard let peer = s.peer, s.view.phase != .ended else { return nil }
        let signal: [String: JSONValue] = ["kind": "media", "to": .string(peer), "muted": .bool(s.view.muted),
                                           "camera": .bool(s.view.camera), "screen": .bool(s.view.screen)]
        return Task { await send(s, signal) }
    }
    private func setState(_ id: String, _ state: String, _ reason: String? = nil) async throws {
        var args: [String: JSONValue] = ["call_id": .string(id), "state": .string(state)]
        if let reason { args["reason"] = .string(reason) }
        _ = try await core.callOp("call_state", .object(args))
    }
    private func show(_ s: Session) {
        recordPhase(s.view.phase)
        session = s
        current = s.view
        minimized = false
    }
    public func refreshTranscribeReady() {
        if current?.group != nil { return refreshGroupTranscribeCap() }
        guard let s = session, s.view.phase == .active else { return }
        Task { await announceCap(s) }
    }
    /// Tells the other side what this device can do (only when it changed), so both elect the same.
    private func announceCap(_ s: Session) async {
        let cap = transcribeCap
        guard s.view.transcribe?.caps[s.me] != cap else { return }
        await applyTranscribe(s, .cap(by: s.me, level: cap.level, power: cap.power))
        await send(s, ["kind": "transcribe", "state": "cap", "level": .number(Double(cap.level)), "power": .number(Double(cap.power))])
    }
    private func recordPhase(_ phase: CallPhase) {
        let phases: [CallPhase] = [.calling, .ringing, .incoming, .connecting, .active, .ended]
        onDiagnosticEvent?(.call, [1, UInt64((phases.firstIndex(of: phase) ?? 0) + 1)])
    }
    private func update(_ s: Session, _ change: (inout CallView) -> Void) {
        let previous = s.view.phase
        change(&s.view)
        if previous != s.view.phase { recordPhase(s.view.phase) }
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
        let pq = r["post_quantum"] == .bool(true)
        if session === s, s.view.postQuantum != pq { update(s) { $0.postQuantum = pq } }
    }
    private func securityCode(_ s: Session) async {
        guard let local = callFingerprint(s.media?.localDescription), let remote = callFingerprint(s.media?.remoteDescription),
              let r = try? await core.callOp("call_keys", [
                  "chat_id": .string(s.view.chatId), "call_id": .string(s.view.id), "epoch_id": .string(s.epoch),
                  "participants": [], "fingerprints": [.string(local), .string(remote)],
              ]) else { return }
        let code = CallCode(emoji: r["code"]["emoji"].array?.compactMap(\.string) ?? [],
                            names: r["code"]["names"].array?.compactMap(\.string) ?? [])
        let pq = r["post_quantum"] == .bool(true)
        if session === s, code.emoji.count == 4 { update(s) { $0.code = code; $0.postQuantum = pq } }
    }
    private func attach(_ media: CallMedia, to s: Session) {
        s.media = media
        media.onEvent = { [weak self, weak s] event in
            guard let self, let s else { return }
            Task { @MainActor in await self.mediaEvent(s, event) }
        }
    }
    private func mediaEvent(_ s: Session, _ event: CallMediaEvent) async {
        guard session === s, s.view.phase != .ended else { return }
        switch event {
        case .candidate(let c):
            // i18n-ignore: an SDP candidate marker, not UI text.
            if c.candidate.contains(" typ relay") { s.relayCandidates += 1 }
            if !s.caller && !s.answerSent { s.outgoing.append(c); return }
            var signal: [String: JSONValue] = ["kind": "candidate", "candidate": c.json]
            if let peer = s.peer { signal["to"] = .string(peer) }
            await send(s, signal)
        case .connected:
            s.connectTask?.cancel()
            if s.view.phase != .active {
                let participants = [s.me] + (s.peer.map { [$0] } ?? [])
                // Keep what the other side already said it can do (its cap may arrive with the answer).
                var fresh = CallTranscribe(participants: participants)
                fresh.caps = s.view.transcribe?.caps ?? [:]
                update(s) {
                    $0.phase = .active; $0.startedAt = Date()
                    $0.me = s.me; $0.canTranscribe = false; $0.transcribe = fresh
                }
                await announceCap(s)
                onConnected?(s.view)
                sendMedia(s)
                startAdapting(s)
                await recordStarted(s)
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
            // Never connected: the network kept the devices apart; a running call that drops: failed.
            await finish(s, s.view.phase == .active ? .failed : networkEnd(s), tell: true)
        case .gathered:
            s.gathered = true
            // The relay can't be reached from here (blocked port, no network): say so once answered.
            if s.relayOnly, s.relayCandidates == 0, s.view.phase == .connecting { await finish(s, .networkServer, tell: true) }
        case .tracks:
            mediaRevision += 1
        case .screenStopped:
            if s.view.screen {
                update(s) { $0.screen = false }
                sendMedia(s)
            }
        }
    }
    private func addCandidates(_ s: Session) async {
        guard let peer = s.peer, s.media?.remoteDescription != nil else { return }
        let ready = s.candidates.filter { $0.from == peer }
        s.candidates.removeAll { $0.from == peer }
        for c in ready { await s.media?.add(candidate: c.candidate) }
    }
    /// The caller's device writes "Voice call started" once the call connects.
    private func recordStarted(_ s: Session) async {
        guard s.caller, !s.startedRecorded else { return }
        s.startedRecorded = true
        let task = Task { await self.record(s, outcome: "started", seconds: 0) }
        s.startedLine = task
        await task.value
    }
    /// A history line is an ordinary encrypted message: a send that fails (a sync racing it, a
    /// short network drop) is retried a few times so the line is not lost (web `record`).
    private func record(_ s: Session, outcome: String, seconds: Int) async {
        for attempt in 0..<4 {
            do {
                _ = try await core.callOp("call_record", [
                    "chat_id": .string(s.view.chatId), "call_id": .string(s.view.id), "media": .string(s.view.media.rawValue),
                    "outcome": .string(outcome), "seconds": .number(Double(seconds)),
                ])
                break
            } catch {
                try? await sleep(.milliseconds(800 * (attempt + 1)))
            }
        }
        await core.callRefreshChat(s.view.chatId)
    }
    private func startAdapting(_ s: Session) {
        s.adaptTask?.cancel()
        s.adaptTask = Task { [weak self, weak s] in
            while !Task.isCancelled {
                try? await self?.sleep(.seconds(4))
                guard let self, let s, self.session === s, s.view.phase == .active else { return }
                let available = await s.media?.availableOutgoingBitrate()
                guard s.view.camera || s.view.screen else { continue }
                let level = CallVideoLevels.level(available: available)
                if level != s.level {
                    s.level = level
                    s.media?.setVideoLevel(level)
                }
            }
        }
    }

    /// End the call on this device; `tell` sends hang up or decline to the other side first.
    func finish(_ s: Session, _ reason: CallEnd, tell: Bool) async {
        guard s.view.phase != .ended else { return }
        let wasActive = s.view.phase == .active
        let seconds = s.view.startedAt.map { Int(Date().timeIntervalSince($0).rounded()) } ?? 0
        s.ringTask?.cancel()
        s.adaptTask?.cancel()
        s.connectTask?.cancel()
        // The screen closes first: the call is `.ended` at once (the app dismisses the call UI on
        // that, owner 16 Dec 2026), and everything slow (the transcript section, the media,
        // the hang-up message) runs after it.
        let section = s.view.transcribe?.section
        let endsSection = (s.transcribingNow || s.sectionStart != nil) && section != nil && s.view.transcribe?.recorded == true
        update(s) { $0.phase = .ended; $0.ended = reason; $0.camera = false; $0.screen = false }
        handled.insert(s.view.id)
        onEnded?(s.view)
        // Transcribing here: the running section ends with the call (before the audio goes).
        if endsSection, let section { await endSection(s, section) }
        s.media?.close()
        cameraPaused = false
        // "Call ended" shows briefly, then the screen closes by itself (owner, 12 Dec 2026: it
        // waited for the history line and the call summary, so it stayed until Close). Calls
        // that offer something (a reason, "Leave a voice message") stay until closed.
        Task { [weak self] in
            try? await self?.sleep(.milliseconds(CallEndedScreen.milliseconds))
            guard let self else { return }
            if self.session === s { self.session = nil }
            if self.current?.id == s.view.id, self.current?.phase == .ended, self.current?.keepsEndedScreen != true { self.current = nil }
            self.minimized = false
        }
        let server: String = switch reason {
        case .completed, .declined, .missed, .cancelled, .busy: reason.rawValue
        default: "failed"
        }
        if tell && reason != .answeredElsewhere {
            let kind = s.view.incoming && !wasActive && reason == .declined ? "decline" : "hangup"
            // The other side learns that the network, not a person, ended the call.
            await send(s, reason.isNetwork && kind == "hangup" ? ["kind": .string(kind), "reason": "network"] : ["kind": .string(kind)])
            try? await setState(s.view.id, "ended", server)
        }
        // The caller's device writes the history line (an ordinary encrypted chat message).
        // A call the server refused before it rang (guest daily minutes) took place nowhere: no line.
        if s.caller, !s.recorded, ![.notAllowed, .microphone, .guestLimit].contains(reason) {
            s.recorded = true
            // "Started" goes first, so the lines stay in order.
            await s.startedLine?.value
            await record(s, outcome: wasActive ? "completed" : server, seconds: wasActive ? seconds : 0)
        }
        // The kept sections go into the chat, end-to-end encrypted, for everyone in the call, and
        // this device summarizes the call when it can (with any handed-over parts it received).
        if !s.transcript.isEmpty {
            let mine = CallTranscriptRecord(media: s.view.media.rawValue, sections: s.transcript, call: s.view.id)
            await recordTranscript(s)
            await summarizeCall(chatId: s.view.chatId, call: s.view.id, mine: mine)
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
                  !handled.contains(id), c["state"].string == "ringing" else { continue }
            handled.insert(id)
            if groupActive { try? await setState(id, "ended", "busy"); continue }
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
            var view = CallView(id: id, chatId: chat, personId: info.personId, title: info.title, incoming: true, phase: .incoming,
                                media: c["media"].string == "video" ? .video : .audio)
            view.videoAllowed = c["video_allowed"].bool ?? true
            view.postQuantum = core.callChatPostQuantum(chat)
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
        // Call transcription: the other side asks, answers, pauses or stops (CallTranscribe).
        if kind == "transcribe" {
            guard !own, let peer = s.peer, from == peer, let state = sig["state"].string else { return }
            if state == "cap", let level = sig["level"].int {
                await applyTranscribe(s, .cap(by: from, level: level, power: sig["power"].int ?? 1))
            } else if let section = sig["section"].string, let event = CallTranscribeEvent(state: state, by: from, section: section) {
                await applyTranscribe(s, event)
            }
            return
        }
        // The other side's microphone, camera and screen.
        if kind == "media", !own, s.peer == nil || from == s.peer {
            update(s) {
                $0.remoteMuted = sig["muted"].bool ?? false
                $0.remoteCamera = sig["camera"].bool ?? false
                $0.remoteScreen = sig["screen"].bool ?? false
            }
            return
        }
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
                await finish(s, hangupEnd(s, sig), tell: false)
            default: break
            }
            return
        }
        if own { return }
        if let to = sig["to"].string, to != s.me { return }
        switch kind {
        case "ringing":
            if s.view.phase == .calling { update(s) { $0.phase = .ringing } }
        case "accept":
            if s.peer == nil { s.peer = from }
            if s.view.phase == .calling || s.view.phase == .ringing { await connecting(s) }
        case "answer":
            if let peer = s.peer, peer != from { return }
            s.peer = from
            s.media?.setPeer(from)
            s.ringTask?.cancel()
            if s.view.phase != .active { await connecting(s) }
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
            await finish(s, hangupEnd(s, sig), tell: false)
        default: break
        }
    }

    /// What a hang up from the other side means here.
    private func hangupEnd(_ s: Session, _ sig: JSONValue) -> CallEnd {
        if s.view.phase == .active { return .completed }
        guard sig["reason"].string == "network" else { return .cancelled }
        // Their side gave up first, but this device never found a relay route: the cause is here.
        return networkEnd(s)
    }
    /// Which network reason fits a call that never connected: no relay route here, or none to them.
    private func networkEnd(_ s: Session) -> CallEnd {
        s.relayOnly && s.relayCandidates == 0 ? .networkServer : .networkPeer
    }
    /// The call was answered: it now has `CallConnect.seconds` to find a media path.
    private func connecting(_ s: Session) async {
        if s.view.phase != .active, s.view.phase != .connecting { update(s) { $0.phase = .connecting } }
        guard s.connectTask == nil, s.view.phase != .active else { return }
        let wait = connectSeconds
        s.connectTask = Task { [weak self] in
            // Real time, not the injected sleep (tests that skip waits must not fail calls).
            try? await Task.sleep(for: .seconds(wait))
            guard let self, !Task.isCancelled, self.session === s, s.view.phase == .connecting else { return }
            await self.finish(s, self.networkEnd(s), tell: true)
        }
        // Gathering already ended without any relay route: nothing will connect.
        if s.gathered, s.relayOnly, s.relayCandidates == 0 { await finish(s, .networkServer, tell: true) }
    }

    // MARK: actions

    public func start(chatId: String, media kind: CallMediaKind) async {
        if let s = session, s.view.phase != .ended { return }
        if core.callGroup(chatId) != nil { return await startGroup(chatId: chatId, media: kind) }
        guard let info = core.callChat(chatId) else { return }
        var draft = CallView(id: "pending-\(UUID().uuidString)", chatId: chatId, personId: info.personId, title: info.title,
                             incoming: false, phase: .calling, media: kind)
        draft.postQuantum = core.callChatPostQuantum(chatId)
        let s = Session(view: draft, caller: true, epoch: "", me: "", callerId: core.callSelfId ?? "", answerSent: true, recorded: true)
        show(s)
        let media = makeMedia()
        guard await media.requestMicrophone() else { return await finish(s, .microphone, tell: false) }
        let started: JSONValue
        do {
            started = try await core.callOp("call_start", ["chat_id": .string(chatId), "media": .string(kind.rawValue)])
        } catch {
            let text = String(describing: error)
            let reason: CallEnd = ["not_met", "not_connected", "account_suspended"].contains { text.contains($0) }
                ? .notAllowed : text.contains("call_in_progress") ? .busy : text.contains("guest_daily_call_limit") ? .guestLimit : .failed
            return await finish(s, reason, tell: false)
        }
        guard session === s, let id = started["id"].string else { return }
        update(s) { $0.id = id; $0.videoAllowed = started["video_allowed"].bool ?? true }
        onOutgoing?(s.view)
        s.epoch = started["epoch_id"].string ?? ""
        s.me = started["participant"].string ?? ""
        s.recorded = false
        handled.insert(id)
        do {
            attach(media, to: s)
            s.relayOnly = (started["relay_required"].bool ?? true) || alwaysRelay
            try media.prepare(iceServers: CallIceServer.list(started["ice_servers"]), relayOnly: s.relayOnly, me: s.me)
            // Our own key first, so the first frames already leave encrypted.
            if let own = try? await core.callOp("call_keys", [
                "chat_id": .string(chatId), "call_id": .string(id), "epoch_id": .string(s.epoch), "participants": [.string(s.me)],
            ]), let material = own["media"][s.me].string.flatMap({ Data(base64Encoded: $0) }) {
                media.setKey(participant: s.me, material: material, index: 0)
                s.keysFor.insert(s.me)
                let pq = own["post_quantum"] == .bool(true)
                if session === s, s.view.postQuantum != pq { update(s) { $0.postQuantum = pq } }
            }
            if kind == .video, s.view.videoAllowed { await setCamera(true) }
            let offer = try await media.offer()
            await send(s, ["kind": "offer", "sdp": .string(offer), "media": .string(kind.rawValue)])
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

    public func accept(video: Bool) async {
        if current?.group != nil { return await acceptGroup(video: video) }
        guard let s = session, !s.caller, s.view.phase == .incoming else { return }
        update(s) { $0.phase = .connecting }
        do {
            try await setState(s.view.id, "answered")
        } catch {
            let reason: CallEnd = CoreErrors.code(error) == "guest_daily_call_limit" ? .guestLimit : .answeredElsewhere
            return await finish(s, reason, tell: false)
        }
        let media = makeMedia()
        guard await media.requestMicrophone() else { return await finish(s, .microphone, tell: true) }
        // The call service didn't answer with relay details: this device can't reach it.
        guard let turn = try? await core.callOp("call_turn", ["call_id": .string(s.view.id)]) else {
            return await finish(s, .networkServer, tell: true)
        }
        update(s) { $0.videoAllowed = (turn["video_allowed"].bool ?? true) && $0.videoAllowed }
        // The offer may still be on its way.
        for _ in 0..<40 where s.offer == nil && session === s {
            await poll()
            if s.offer == nil { try? await sleep(.milliseconds(250)) }
        }
        // The caller's offer never arrived: its device can't be reached.
        guard let offer = s.offer, let peer = s.peer else { return await finish(s, .networkPeer, tell: true) }
        do {
            attach(media, to: s)
            s.relayOnly = (turn["relay_required"].bool ?? true) || alwaysRelay
            try media.prepare(iceServers: CallIceServer.list(turn["ice_servers"]), relayOnly: s.relayOnly, me: s.me)
            await connecting(s)
            media.setPeer(peer)
            await keys(s)
            await send(s, ["kind": "accept", "to": .string(peer)])
            let answer = try await media.answer(offer: offer)
            if video, s.view.media == .video, s.view.videoAllowed { await setCamera(true) }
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
        if current?.group != nil { return declineGroup() }
        guard let s = session, !s.caller, s.view.phase == .incoming else { return }
        await finish(s, .declined, tell: true)
    }
    public func hangUp() async {
        if current?.group != nil { return await hangUpGroup() }
        guard let s = session else { return }
        if s.view.phase == .ended { current = nil; return }
        if !s.caller && s.view.phase == .incoming { return await decline() }
        await finish(s, s.view.phase == .active ? .completed : .cancelled, tell: true)
    }
    public func toggleMute() {
        if current?.group != nil {
            toggleGroupMute()
            if let muted = current?.muted { onMuteChanged?(muted) }
            return
        }
        guard let s = session, s.view.phase != .ended else { return }
        update(s) { $0.muted.toggle() }
        s.media?.setMuted(s.view.muted)
        transcriber?.setMuted(s.view.muted)
        sendMedia(s)
        onMuteChanged?(s.view.muted)
    }
    public func setCamera(_ on: Bool) async {
        if current?.group != nil { return await setGroupCamera(on) }
        guard let s = session, s.view.phase != .ended, let media = s.media else { return }
        if on && !s.view.videoAllowed { return }
        let ok = await media.setCamera(on, facing: s.view.facing)
        update(s) {
            $0.camera = on && ok
            $0.canSwitch = media.canSwitchCamera
        }
        if on, ok { media.setVideoLevel(s.level) }
        mediaRevision += 1
        await sendMedia(s)?.value
    }
    public func switchCamera() async {
        if current?.group != nil { return await switchGroupCamera() }
        guard let s = session, s.view.camera, let facing = await s.media?.switchCamera() else { return }
        update(s) { $0.facing = facing }
        mediaRevision += 1
    }
    public func setScreen(_ on: Bool) async {
        guard let s = session, s.view.phase == .active, let media = s.media, s.view.videoAllowed || !on else { return }
        let ok = await media.setScreen(on)
        update(s) { $0.screen = on && ok }
        if on, ok { media.setVideoLevel(s.level) }
        mediaRevision += 1
        await sendMedia(s)?.value
    }
    // MARK: transcription (docs/specs/voice-transcription.md "D. Calls")

    public func transcribe(_ action: CallTranscribeAction) async {
        if current?.group != nil { return await transcribeGroup(action) }
        guard let s = session, s.view.phase == .active, let t = s.view.transcribe else { return }
        let section: String
        switch action {
        case .request:
            guard t.status == .off, t.canRequest || transcriber?.ready == true else { return }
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
        // Apply first: a stop takes effect at that moment on this device.
        await applyTranscribe(s, event)
        await send(s, signal)
    }

    /// One transcription event on this device; starts, pauses or ends this device's transcriber.
    private func applyTranscribe(_ s: Session, _ event: CallTranscribeEvent) async {
        let before = s.view.transcribe ?? CallTranscribe(participants: [s.me] + (s.peer.map { [$0] } ?? []))
        let step = before.step(event, me: s.me)
        update(s) { $0.transcribe = step.state; $0.canTranscribe = step.state.canRequest }
        // Asked while minimised: the call screen comes back so the prompt can be answered.
        if step.state.status == .asked, before.status != .asked { minimized = false }
        // The elected device transcribes: start, hand over or stop this device's part.
        let shouldRun = step.state.transcribing(me: s.me)
        if shouldRun, !s.transcribingNow, let transcriber {
            if s.sectionStart == nil { s.sectionStart = Date(); s.heard = [] }
            s.resumedAt = Date().timeIntervalSince(s.sectionStart ?? Date())
            s.transcribingNow = true
            transcriber.setMuted(s.view.muted)
            if !(await transcriber.start(media: s.media)) {
                // It can't (no model after all): level 0, so the next device takes over.
                s.transcribingNow = false
                if s.heard.isEmpty { s.sectionStart = nil }
                let power = s.view.transcribe?.caps[s.me]?.power ?? 1
                await applyTranscribe(s, .cap(by: s.me, level: 0, power: power))
                await send(s, ["kind": "transcribe", "state": "cap", "level": 0, "power": .number(Double(power))])
                return
            }
        } else if !shouldRun, s.transcribingNow {
            await pauseTranscriber(s)
        }
        if step.ended != nil, s.sectionStart != nil {
            await endSection(s, step.ended!)
        }
    }
    private func pauseTranscriber(_ s: Session) async {
        guard s.transcribingNow, let transcriber else { return }
        s.transcribingNow = false
        let offset = s.resumedAt
        s.heard += await transcriber.stop().map {
            CallHeardSegment(speaker: $0.speaker, text: $0.text, start: $0.start + offset, end: $0.end + offset)
        }
    }
    /// A section ended: what was heard becomes its lines, kept for the chat.
    private func endSection(_ s: Session, _ section: String) async {
        await pauseTranscriber(s)
        guard let start = s.sectionStart else { return }
        let me = core.callSelfId ?? s.me
        let peer = s.peer.map { String($0.split(separator: ":").first ?? "") } ?? ""
        s.transcript.append(CallTranscriptSection(startedAt: (start.timeIntervalSince1970 * 1000).rounded(),
                                                  seconds: Int(Date().timeIntervalSince(start).rounded()),
                                                  lines: CallTranscriptLines.lines(s.heard, local: me, remote: peer)))
        s.sectionStart = nil
        s.heard = []
    }
    /// The call's transcript message (an ordinary encrypted chat message), retried like the history line.
    private func recordTranscript(_ s: Session) async {
        let sections = s.transcript
        s.transcript = []
        for attempt in 0..<4 {
            do {
                _ = try await core.callOp("call_transcript_record", [
                    "chat_id": .string(s.view.chatId), "call_id": .string(s.view.id), "media": .string(s.view.media.rawValue),
                    "sections": CallTranscriptRecord.wire(sections),
                ])
                break
            } catch {
                try? await sleep(.milliseconds(800 * (attempt + 1)))
            }
        }
        await core.callRefreshChat(s.view.chatId)
    }
    /// The call ended on the device that transcribed it: summarize on device when it can, from its
    /// own part and any handed-over parts already in the chat (voice-transcription.md "Summaries").
    func summarizeCall(chatId: String, call: String, mine: CallTranscriptRecord) async {
        guard let summarizer, summarizer.model != nil, !core.callHasSummary(chatId, call: call) else { return }
        let others = core.callTranscripts(chatId, call: call).filter { $0.sections != mine.sections }
        await CallSummaryWriter.post(core: core, summarizer: summarizer, chatId: chatId, call: call, records: [mine] + others, sleep: sleep)
    }

    public func minimize() { if current != nil, current?.phase != .incoming { minimized = true } }
    public func restore() { minimized = false }
    public func dismiss() {
        if current?.phase == .ended { current = nil }
        minimized = false
    }
    /// The call screen or incoming sheet is up (the tab bar hides).

    public var screenOpen: Bool { current != nil && !minimized }
    /// The account's PushKit token (iOS VoIP pushes for incoming calls). False when it didn't reach
    /// the server (not signed in yet, offline): the app sends it again after each sign-in.
    @discardableResult
    public func registerVoipToken(_ token: String, environment: String) async -> Bool {
        do {
            _ = try await core.callOp("voip_token", ["token": .string(token), "platform": "ios", "environment": .string(environment)])
            return true
        } catch {
            print("calls: voip token upload failed: \(error)")
            return false
        }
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
    public func callChatPostQuantum(_ id: String) -> Bool { chat(id)?.postQuantum ?? false }
    public func callGroup(_ id: String) -> String? {
        guard let chat = chat(id), chat.group != nil else { return nil }
        return chat.title
    }
    public func callMember(_ accountId: String) -> (personId: String, name: String) {
        if accountId == status?.accountId { return ("me", "You") }
        let id = "acct:\(accountId)"
        return (id, person(id)?.name ?? L10n.Calls.someone)
    }
}

/// The demo's calls: simulated on this device (no microphone or camera, nothing sent). The person
/// "answers" after a moment; the history gets the same lines a live call writes (web
/// `frontend/src/lib/calls/demo.ts`). Video shows generated views (the app draws them for
/// `demo` calls). `-SHIncomingCall <chat id>` rings at launch (`-SHIncomingVideo`, `-SHIncomingScreen`).
@MainActor
@Observable
public final class DemoCallEngine: CallSurface {
    public internal(set) var current: CallView?
    public internal(set) var running: [String: RunningGroupCall] = [:]
    /// Group chats in the demo: title and members (GroupCalls.swift `DemoGroupCalls`).
    @ObservationIgnored public var groupChat: ((String) -> (title: String, members: [(id: String, name: String)])?)?
    @ObservationIgnored lazy var demoGroup = DemoGroupCalls(engine: self)
    public var minimized = false
    public var alwaysRelay = false
    public internal(set) var mediaRevision = 0
    public var supportsScreenShare: Bool
    @ObservationIgnored let chat: (String) -> (title: String, personId: String)?
    @ObservationIgnored let record: (CallView, CallRecord) -> Void
    @ObservationIgnored let sleep: LiveSleep
    @ObservationIgnored var run = 0
    @ObservationIgnored var remoteScreenOnConnect = false
    public static let code = CallCode(emoji: ["🐼", "🚲", "🌙", "🔑"], names: ["panda", "bicycle", "moon", "key"])
    /// Call transcription in the demo (web `demo.ts`): this device has the speech model (level 2;
    /// `-SHTranscriberNotReady`: none) and the simulated person's app has Apple Intelligence on a
    /// Mac (level 4, `peerCap`), so both elect that app. This device can start it (the simulated
    /// person allows after a moment); `peerAsks` times the simulated person asks instead
    /// (`-SHTranscribeCall <n>`, web `?transcribe=n`). A scripted conversation stands in for what
    /// was said; the kept sections and an "on device" summary go into the chat through
    /// `recordTranscript` and `recordSummary` when the call ends.
    @ObservationIgnored public var peerAsks = 0
    @ObservationIgnored public var peerCap = 4
    @ObservationIgnored public var recordSummary: ((CallView, CallSummaryRecord) -> Void)?
    /// Screenshot and UI-test state for the encryption label (`-SHPostQuantumCall`; web preview
    /// `CallScreen` default vs `variant=classical`). Demo calls aren't encrypted by an account, so
    /// the app leaves this off.
    @ObservationIgnored public var postQuantum = false
    @ObservationIgnored public var recordTranscript: ((CallView, CallTranscriptRecord) -> Void)?
    /// How the simulated person answers your call (`-SHCallAnswer never|decline|busy`, web
    /// `?callAnswer=`): "Leave a message" (LeaveMessage.swift) shows when they don't.
    /// `unreachable`: the call is answered but the devices never reach each other (network failure).
    public enum Answer: String, Sendable { case answer, never, decline, busy, unreachable }
    @ObservationIgnored public var answer: Answer = .answer
    @ObservationIgnored var asksLeft = 0
    @ObservationIgnored var demoRun: (section: String, start: Date, lines: [CallTranscriptLine], next: Int)?
    @ObservationIgnored var demoSections: [CallTranscriptSection] = []
    /// The demo's scripted conversation (web `demo.ts` SCRIPT, same text).
    public static let script: [(peer: Bool, text: String)] = [
        (true, "So, are we still on for Saturday morning?"), // i18n-ignore: demo call content
        (false, "Yes, nine o’clock at the market works for me."), // i18n-ignore: demo call content
        (true, "Great. I’ll bring the bikes if you bring coffee."), // i18n-ignore: demo call content
        (false, "Deal. Should we ask Sam to join us?"), // i18n-ignore: demo call content
        (true, "Good idea, I’ll message him tonight."), // i18n-ignore: demo call content
        (false, "Perfect, see you then."), // i18n-ignore: demo call content
    ]

    public init(chat: @escaping (String) -> (title: String, personId: String)?, record: @escaping (CallView, CallRecord) -> Void,
                supportsScreenShare: Bool = false, sleep: @escaping LiveSleep = { try await Task.sleep(for: $0) }) {
        self.chat = chat; self.record = record; self.sleep = sleep; self.supportsScreenShare = supportsScreenShare
    }
    private func later(_ ms: Int, _ body: @escaping @MainActor () -> Void) {
        let token = run
        Task { [weak self] in
            try? await self?.sleep(.milliseconds(ms))
            guard let self, self.run == token else { return }
            body()
        }
    }
    private func connect(camera: Bool) {
        guard current != nil else { return }
        current?.phase = .connecting
        later(600) { [weak self] in
            guard let self, var c = self.current, c.phase == .connecting else { return }
            c.phase = .active
            c.startedAt = Date()
            c.code = Self.code
            c.relayed = self.alwaysRelay
            if c.media == .video { c.remoteCamera = true; c.camera = camera }
            if self.remoteScreenOnConnect { c.remoteScreen = true }
            c.me = "me"
            // `-SHTranscriberNotReady`: this device can't (speech model still downloading).
            let ready = !ProcessInfo.processInfo.arguments.contains("-SHTranscriberNotReady")
            var t = CallTranscribe(participants: ["me", "peer"])
            t = t.step(.cap(by: "me", level: ready ? 2 : 0, power: 1), me: "me").state
            t = t.step(.cap(by: "peer", level: self.peerCap, power: 2), me: "me").state
            c.transcribe = t
            c.canTranscribe = t.canRequest
            self.current = c
            self.record(c, CallRecord(media: c.media.rawValue, outcome: .started, seconds: 0, outgoing: !c.incoming))
            self.asksLeft = self.peerAsks
            self.askLater()
        }
    }
    /// One transcription event as this device ("me") sees it; the simulated person ("peer") follows.
    private func apply(_ event: CallTranscribeEvent) {
        guard var c = current, let before = c.transcribe else { return }
        let step = before.step(event, me: "me")
        c.transcribe = step.state
        current = c
        if step.state.status == .asked, before.status != .asked { minimized = false }
        if let ended = step.ended, let r = demoRun, r.section == ended {
            demoSections.append(CallTranscriptSection(startedAt: (r.start.timeIntervalSince1970 * 1000).rounded(),
                                                      seconds: Int(Date().timeIntervalSince(r.start).rounded()), lines: r.lines))
            demoRun = nil
        }
        if step.state.status == .active, demoRun == nil, let section = step.state.section, step.state.transcriber != nil {
            demoRun = (section, Date(), [], 0)
            tick(section)
        }
        if step.state.status == .off, before.status != .off {
            demoRun = nil
            askLater()
        }
    }
    /// The transcribing device hears a line of the script every 1.5 s while it runs.
    private func tick(_ section: String) {
        later(1500) { [weak self] in
            guard let self, var r = self.demoRun, r.section == section, self.current?.transcribe?.status == .active,
                  let person = self.current?.personId else { return }
            let line = Self.script[r.next % Self.script.count]
            r.lines.append(CallTranscriptLine(speaker: line.peer ? person : "me", at: Int(Date().timeIntervalSince(r.start)), text: line.text))
            r.next += 1
            self.demoRun = r
            self.tick(section)
        }
    }
    private func askLater() {
        guard asksLeft > 0 else { return }
        asksLeft -= 1
        later(1200) { [weak self] in
            guard let self, self.current?.phase == .active, self.current?.transcribe?.status == .off else { return }
            self.apply(.request(by: "peer", section: CallTranscribe.newSection()))
        }
    }
    public func transcribe(_ action: CallTranscribeAction) async {
        guard current?.phase == .active, let t = current?.transcribe else { return }
        switch action {
        case .request:
            guard t.status == .off else { return }
            let section = CallTranscribe.newSection()
            apply(.request(by: "me", section: section))
            // The simulated person allows after a moment.
            later(1200) { [weak self] in self?.apply(.allow(by: "peer", section: section)) }
        case .allow:
            if t.status == .asked, let s = t.section { apply(.allow(by: "me", section: s)) }
        case .decline:
            if t.status == .asked, let s = t.section { apply(.decline(by: "me", section: s)) }
        case .stop:
            if let s = t.section { apply(.stop(by: "me", section: s)) }
        }
    }
    private func finish(_ reason: CallEnd) {
        guard current != nil, current?.phase != .ended else { return }
        // A running section ends with the call and is kept.
        if let section = current?.transcribe?.section, current?.transcribe?.recorded == true {
            apply(.stop(by: "me", section: section))
        }
        asksLeft = 0
        guard var call = current else { return }
        run += 1
        let wasActive = call.phase == .active
        let seconds = call.startedAt.map { Int(Date().timeIntervalSince($0).rounded()) } ?? 0
        call.phase = .ended
        call.ended = reason
        call.camera = false
        call.screen = false
        current = call
        let outcome = CallRecord.Outcome(rawValue: wasActive ? "completed" : reason.rawValue) ?? .missed
        record(call, CallRecord(media: call.media.rawValue, outcome: outcome, seconds: wasActive ? seconds : 0, outgoing: !call.incoming))
        if !demoSections.isEmpty {
            recordTranscript?(call, CallTranscriptRecord(media: call.media.rawValue, sections: demoSections, call: call.id))
            // The elected app summarizes on device when it can (web demo.ts, same bullets).
            if peerCap >= CallTranscribeCap.summaryLevel {
                let heard = demoSections.flatMap { $0.lines.map(\.text) }.joined(separator: " ")
                let bullets = [
                    heard.contains("bikes") || heard.contains("Saturday") ? "Saturday at nine at the market; Lena brings the bikes, you bring coffee." : nil, // i18n-ignore: sample generated summary
                    heard.contains("Sam") ? "Sam may join: Lena messages him tonight." : nil, // i18n-ignore: sample generated summary
                ].compactMap { $0 }
                if !bullets.isEmpty { recordSummary?(call, CallSummaryRecord(call: call.id, bullets: bullets, model: "gemma-4-e2b")) }
            }
            demoSections = []
        }

        later(CallEndedScreen.milliseconds) { [weak self] in
            if self?.current?.id == call.id, self?.current?.keepsEndedScreen != true { self?.current = nil }
            self?.minimized = false
        }
    }
    private func view(_ chatId: String, incoming: Bool, phase: CallPhase, media: CallMediaKind) -> CallView? {
        guard let info = chat(chatId) else { return nil }
        var view = CallView(id: "demo-call-\(UUID().uuidString)", chatId: chatId, personId: info.personId, title: info.title,
                            incoming: incoming, phase: phase, media: media)
        view.demo = true
        view.videoAllowed = true
        view.canSwitch = true
        view.postQuantum = postQuantum
        return view
    }
    public func start(chatId: String, media: CallMediaKind) async {
        if let c = current, c.phase != .ended { return }
        if groupChat?(chatId) != nil { return demoGroup.start(chatId: chatId, media: media) }
        guard var view = view(chatId, incoming: false, phase: .calling, media: media) else { return }
        run += 1
        remoteScreenOnConnect = false
        view.camera = media == .video
        current = view
        minimized = false
        later(1000) { [weak self] in if self?.current?.phase == .calling { self?.current?.phase = .ringing } }
        later(2400) { [weak self] in
            guard let self, self.current?.phase == .ringing || self.current?.phase == .calling else { return }
            switch self.answer {
            case .answer: self.connect(camera: media == .video)
            case .decline: self.finish(.declined)
            case .busy: self.finish(.busy)
            case .never: break
            case .unreachable:
                // Answered, but no media path: Connecting…, then the network reason (web demo, 6 s).
                self.current?.phase = .connecting
                self.later(6000) { [weak self] in if self?.current?.phase == .connecting { self?.finish(.networkPeer) } }
            }
        }
        // Nobody answers within the ring time: missed (the live engine's 45 seconds).
        later(45_000) { [weak self] in
            if self?.current?.phase == .ringing || self?.current?.phase == .calling { self?.finish(.missed) }
        }
    }
    /// "Leave a voice message" / "Record a video message": end the attempt (the demo has no
    /// microphone or camera to hand over; the recorder opens its own).
    public func leaveMessage() async { await hangUp() }
    public func incoming(chatId: String, video: Bool = false, screen: Bool = false) {
        if let c = current, c.phase != .ended { return }
        if groupChat?(chatId) != nil { return demoGroup.incoming(chatId: chatId, video: video) }
        guard let view = view(chatId, incoming: true, phase: .incoming, media: video ? .video : .audio) else { return }
        run += 1
        remoteScreenOnConnect = screen
        current = view
        minimized = false
        later(45_000) { [weak self] in self?.finish(.missed) }
    }
    public func join(chatId: String, media: CallMediaKind) async { demoGroup.join(chatId: chatId, media: media) }
    public func accept(video: Bool) async {
        if current?.group != nil { return demoGroup.accept(video: video) }
        guard current?.phase == .incoming else { return }
        run += 1
        connect(camera: video && current?.media == .video)
    }
    public func decline() async {
        if current?.group != nil { return demoGroup.decline() }
        if current?.phase == .incoming { finish(.declined) }
    }
    public func hangUp() async {
        if current?.group != nil { return demoGroup.hangUp() }
        guard let call = current else { return }
        if call.phase == .ended { current = nil; return }
        finish(call.phase == .active ? .completed : call.phase == .incoming ? .declined : .cancelled)
    }
    public func toggleMute() {
        if current?.group != nil { return demoGroup.toggleMute() }
        if current?.phase != .ended { current?.muted.toggle() }
    }
    public func setCamera(_ on: Bool) async {
        if current?.group != nil { demoGroup.setCamera(on); mediaRevision += 1; return }
        if current?.phase != .ended { current?.camera = on; mediaRevision += 1 }
    }
    public func switchCamera() async {
        // Read first: `current?.facing = current?.facing …` reads `current` while writing it,
        // which Swift's exclusivity check aborts on (crash on Switch camera in a demo call).
        guard current?.camera == true, let facing = current?.facing else { return }
        current?.facing = facing == .front ? .back : .front
        mediaRevision += 1
    }
    public func setScreen(_ on: Bool) async { if current?.phase == .active, supportsScreenShare { current?.screen = on } }
    public func minimize() { if current != nil, current?.phase != .incoming { minimized = true } }
    public func restore() { minimized = false }
    public func dismiss() {
        if current?.phase == .ended { current = nil }
        minimized = false
    }
}
