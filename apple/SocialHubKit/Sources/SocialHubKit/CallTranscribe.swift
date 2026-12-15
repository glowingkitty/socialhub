// Call transcription (docs/specs/voice-transcription.md "D. Calls"): the consent rules every
// device in a call applies to the same `transcribe` signals, the texts, and the transcript the
// transcribing device puts into the chat after the call.
//
// - Someone turns it on (`request`, a new section id). Everyone else must allow; it starts only
//   once every participant allowed (the requester counts as allowed). One decline ends the run.
// - ONE device transcribes the whole call (Marco, 12 Dec 2026): every device says what it can do
//   (`cap`: level, power) and all elect the same one (`transcriber`: level, then power, then the
//   smaller participant id). It hears its microphone and every other participant's own audio
//   stream, so each line names its speaker; if it leaves or fails, the next one takes over. At the
//   end it summarizes on device when it can (CallSummaryRecord). Only these small signals and,
//   after the call, the end-to-end encrypted transcript and summary messages leave a device.
// - Anyone can stop it at once; what was transcribed so far is kept as a section. Turning it on
//   again asks everyone again. Someone who joins mid-call pauses it until they allow.
//
// Web counterpart: frontend/src/lib/calls/transcribe.ts (same rules, same test vectors:
// frontend/tests/unit/call-transcribe.vectors.json, read by CallTranscribeTests).
import Foundation

public enum CallTranscribeStatus: String, Sendable, Equatable, Codable { case off, asking, asked, active, paused }

public struct CallTranscribeNotice: Equatable, Sendable {
    public enum Kind: String, Sendable { case declined, stopped, left }
    public var kind: Kind
    public var by: String
}

public enum CallTranscribeEvent: Equatable, Sendable {
    case request(by: String, section: String)
    case allow(by: String, section: String)
    case decline(by: String, section: String)
    case stop(by: String, section: String)
    /// The transcribing device's own view, for a device that missed the request.
    case active(by: String, section: String)
    case paused(by: String, section: String)
    case join(String)
    case leave(String)
    /// What a device can do (`cap` signal): level 0–4, power 0–2.
    case cap(by: String, level: Int, power: Int)

    /// From a `transcribe` signal's state (`request`, `allow`, `decline`, `active`, `paused`, `stop`).
    public init?(state: String, by: String, section: String) {
        switch state {
        case "request": self = .request(by: by, section: section)
        case "allow": self = .allow(by: by, section: section)
        case "decline": self = .decline(by: by, section: section)
        case "stop": self = .stop(by: by, section: section)
        case "active": self = .active(by: by, section: section)
        case "paused": self = .paused(by: by, section: section)
        default: return nil
        }
    }
    /// The test vectors' JSON form (`{"type": "allow", "by": "b", "section": "s1"}`).
    public init?(json: JSONValue) {
        switch json["type"].string {
        case "join": guard let p = json["participant"].string else { return nil }; self = .join(p)
        case "leave": guard let p = json["participant"].string else { return nil }; self = .leave(p)
        case "cap":
            guard let by = json["by"].string, let level = json["level"].int else { return nil }
            self = .cap(by: by, level: level, power: json["power"].int ?? 1)
        case let type?:
            guard let by = json["by"].string, let section = json["section"].string else { return nil }
            self.init(state: type, by: by, section: section)
        default: return nil
        }
    }
}

/// What tapping the toggle (or the prompt's buttons) means.
public enum CallTranscribeAction: String, Sendable { case request, allow, decline, stop }

public struct CallTranscribeStep: Equatable, Sendable {
    public var state: CallTranscribe
    /// A section that ended with this event (its run had been active): the transcriber keeps it.
    public var ended: String?
}

/// What a device can do for call transcription (voice-transcription.md "Which device transcribes"):
/// level 4 the app with Apple Intelligence, 3 the app with a downloaded offline summary model, 2 the
/// app with its speech model only, 1 a browser on a computer (rough), 0 none. Power: 2 a Mac or
/// charging, 1 on battery, 0 low battery or Low Power Mode.
public struct CallTranscribeCap: Equatable, Sendable, Hashable {
    public var level: Int
    public var power: Int
    public init(level: Int, power: Int) {
        self.level = min(4, max(0, level)); self.power = min(2, max(0, power))
    }
    /// From this level the device also writes the summary at the end.
    public static let summaryLevel = 3
    public static let none = CallTranscribeCap(level: 0, power: 1)
}

public struct CallTranscribe: Equatable, Sendable {
    public var status: CallTranscribeStatus = .off
    /// The run's section id (nil when off).
    public var section: String?
    /// The participant whose device transcribes (who turned it on).
    public var requester: String?
    /// Everyone in the call, this device included (participant ids).
    public var participants: [String]
    /// Who allowed the current run (the requester always).
    public var allowed: [String] = []
    /// The current run was active at some point: stopping it keeps a section.
    public var recorded = false
    /// Finished sections in this call.
    public var sections = 0
    /// Why the last run ended (shown until the next one starts).
    public var notice: CallTranscribeNotice?
    /// What each device said it can do (`cap` signals), by participant id.
    public var caps: [String: CallTranscribeCap] = [:]

    public init(participants: [String]) {
        var seen = Set<String>()
        self.participants = participants.filter { seen.insert($0).inserted }
    }

    private func derived(me: String) -> CallTranscribeStatus {
        guard section != nil else { return .off }
        if participants.allSatisfy(allowed.contains) { return .active }
        if recorded { return .paused }
        return allowed.contains(me) ? .asking : .asked
    }
    private func settled(me: String) -> CallTranscribe {
        var next = self
        next.status = derived(me: me)
        next.recorded = recorded || next.status == .active
        return next
    }
    private func ended(_ notice: CallTranscribeNotice) -> CallTranscribeStep {
        let ended = recorded ? section : nil
        var next = self
        next.status = .off
        next.section = nil
        next.requester = nil
        next.allowed = []
        next.recorded = false
        next.sections += ended == nil ? 0 : 1
        next.notice = notice
        return CallTranscribeStep(state: next, ended: ended)
    }

    /// Apply one event as seen by participant `me`. Events for another section are ignored.
    public func step(_ event: CallTranscribeEvent, me: String) -> CallTranscribeStep {
        let unchanged = CallTranscribeStep(state: self, ended: nil)
        func same(_ s: String) -> Bool { section != nil && s == section }
        switch event {
        case .cap(let by, let level, let power):
            let cap = CallTranscribeCap(level: level, power: power)
            guard caps[by] != cap else { return unchanged }
            var next = self
            next.caps[by] = cap
            return CallTranscribeStep(state: next, ended: nil)
        case .request(let by, let s), .active(let by, let s), .paused(let by, let s):
            // One run at a time; a repeated request (sent again for someone who joined) changes nothing.
            guard section == nil, participants.contains(by) else { return unchanged }
            var next = self
            next.section = s
            next.requester = by
            next.allowed = [by]
            next.recorded = false
            next.notice = nil
            return CallTranscribeStep(state: next.settled(me: me), ended: nil)
        case .allow(let by, let s):
            guard same(s), participants.contains(by), !allowed.contains(by) else { return unchanged }
            var next = self
            next.allowed.append(by)
            return CallTranscribeStep(state: next.settled(me: me), ended: nil)
        case .decline(let by, let s):
            guard same(s), participants.contains(by) else { return unchanged }
            return ended(CallTranscribeNotice(kind: .declined, by: by))
        case .stop(let by, let s):
            guard same(s), participants.contains(by) else { return unchanged }
            return ended(CallTranscribeNotice(kind: .stopped, by: by))
        case .join(let p):
            guard !participants.contains(p) else { return unchanged }
            var next = self
            next.participants.append(p)
            return CallTranscribeStep(state: next.settled(me: me), ended: nil)
        case .leave(let p):
            guard participants.contains(p) else { return unchanged }
            var rest = self
            rest.participants.removeAll { $0 == p }
            rest.allowed.removeAll { $0 == p }
            // The requester going doesn't end it: the others allowed, and the next device takes over.
            // Only when nobody else is left to talk to does the run end.
            if rest.participants.count < 2, section != nil { return rest.ended(CallTranscribeNotice(kind: .left, by: p)) }
            return CallTranscribeStep(state: rest.settled(me: me), ended: nil)
        }
    }

    /// Everyone in the call who can transcribe, best first: higher level, then more power, then the
    /// smaller participant id. Every device computes the same list from the same signals.
    public var transcriberOrder: [String] {
        participants.filter { (caps[$0]?.level ?? 0) > 0 }.sorted { a, b in
            let x = caps[a]!, y = caps[b]!
            if x.level != y.level { return x.level > y.level }
            if x.power != y.power { return x.power > y.power }
            return a < b
        }
    }
    /// The device that transcribes (and summarizes) this call, or nil when none can.
    public var transcriber: String? { transcriberOrder.first }
    /// The elected device will also write the summary when the call ends.
    public var summaryOnDevice: Bool { transcriber.map { (caps[$0]?.level ?? 0) >= CallTranscribeCap.summaryLevel } ?? false }
    /// The elected device transcribes only roughly (a browser).
    public var roughTranscriber: Bool { transcriber.map { caps[$0]?.level == 1 } ?? false }
    /// Some device in the call can transcribe, so anyone may turn it on.
    public var canRequest: Bool { transcriber != nil }

    /// This device transcribes right now (everyone allowed, and it is the elected device).
    public func transcribing(me: String) -> Bool { status == .active && transcriber == me }
    /// The toggle shows on (with the glow) for everyone while transcription runs or is paused.
    public var on: Bool { status == .active || status == .paused }
    /// What tapping the toggle means for this device (nil: nobody in the call can start it).
    public func toggleAction(canTranscribe: Bool) -> CallTranscribeAction? {
        switch status {
        case .off: return canTranscribe || canRequest ? .request : nil
        case .asked: return .decline
        default: return .stop
        }
    }
    /// A new section id: short and random (`[a-z0-9]`, ≤ 64, as the core checks).
    public static func newSection() -> String {
        "s" + UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "").prefix(16)
    }
}

/// The call screen's transcription texts (web `TRANSCRIBE_TEXT`, `transcribeStatusText`).
public enum CallTranscribeText {
    public static var label: String { L10n.Calls.transcribe }
    public static var labelOn: String { L10n.Calls.transcribing }
    public static var prompt: String { L10n.Calls.transcribePrompt }
    public static var allow: String { L10n.Calls.transcribeAllow }
    public static var decline: String { L10n.Calls.decline }
    /// Tapping the greyed-out toggle on the web (web `calls.transcribeUnavailable`, without its link).
    public static var webOnly: String { L10n.segments(L10n.Calls.transcribeUnavailable).map(\.text).joined() }
    /// Tapping the greyed-out toggle in the app while the speech model isn't on this device yet.
    public static var modelMissing: String { L10n.Calls.transcribeModelMissing }
    /// Either way the other person can still start it, and this device can allow it.
    /// The greyed-out toggle's accessibility label (web `calls.a11yTranscribeUnavailable`).
    public static var unavailableLabel: String { L10n.Calls.a11yTranscribeUnavailable }
    public static var canStillAllow: String { L10n.Calls.transcribeCanStillAllow }

    /// The toggle's accessibility label.
    public static func toggleLabel(_ t: CallTranscribe, canTranscribe: Bool) -> String {
        if t.on { return L10n.Calls.a11yStopTranscription }
        switch t.status {
        case .asking: return L10n.Calls.a11yCancelTranscription
        case .asked: return L10n.Calls.a11yDeclineTranscription
        default: return canTranscribe || t.canRequest ? L10n.Calls.a11yTranscribeCall : unavailableLabel
        }
    }

    /// The line under the controls; `name` gives "You" or the person's name.
    public static func status(_ t: CallTranscribe, me: String, name: (String) -> String) -> String? {
        func who(_ p: String?) -> String { p.map(name) ?? L10n.Calls.someone }
        switch t.status {
        case .asking:
            let waiting = t.participants.filter { !t.allowed.contains($0) }.map(who)
            return L10n.Calls.transcribeWaiting(names: waiting.joined(separator: ", "))
        case .asked:
            return L10n.Calls.transcribeAsked(name: who(t.requester))
        case .active:
            // Who transcribes (the elected device) and what happens with the summary.
            let by = t.transcriber
            let status = by == me ? L10n.Calls.transcribeActiveMine : L10n.Calls.transcribeActiveOther(name: who(by))
            if t.summaryOnDevice { return L10n.Calls.transcribeSummaryEnd(status: status) }
            return t.roughTranscriber ? L10n.Calls.transcribeRoughLater(status: status) : L10n.Calls.transcribeSummaryLater(status: status)
        case .paused:
            return L10n.Calls.transcribePaused
        case .off:
            guard let notice = t.notice else { return nil }
            switch notice.kind {
            case .declined: return notice.by == me ? L10n.Calls.transcribeDeclinedMine : L10n.Calls.transcribeDeclinedOther(name: who(notice.by))
            case .left: return L10n.Calls.transcribeLeft
            case .stopped: return notice.by == me ? L10n.Calls.transcribeStoppedMine : L10n.Calls.transcribeStoppedOther(name: who(notice.by))
            }
        }
    }
}

// MARK: - The transcript in the chat

/// One line of a call transcript: who spoke (an app person id, "me" for this account, in the
/// app; an account id on the wire), seconds into the section, what was said.
public struct CallTranscriptLine: Codable, Hashable, Sendable {
    public var speaker: String
    public var at: Int
    public var text: String
    public init(speaker: String, at: Int, text: String) { self.speaker = speaker; self.at = at; self.text = text }
}
/// One line of the continuous transcript: who, how far in (seconds), what.
public struct CallTranscriptEntry: Codable, Hashable, Sendable {
    public var speaker: String
    public var seconds: Int
    public var text: String
    public init(speaker: String, seconds: Int, text: String) { self.speaker = speaker; self.seconds = seconds; self.text = text }
}

/// The exported transcript file (web `transcript-view.ts`): made on this device from the decrypted
/// message, handed to the share sheet, never uploaded.
public enum CallTranscriptFile {
    /// "0:05", "12:03", "1:02:03".
    public static func clock(_ seconds: Int) -> String {
        let s = max(0, seconds), h = s / 3600, m = (s % 3600) / 60, r = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, r) : String(format: "%d:%02d", m, r)
    }
    /// A header line, a blank line, then "[0:05] Name: text" per line.
    public static func text(header: String, entries: [CallTranscriptEntry], name: (String) -> String) -> String {
        ([header, ""] + entries.map { "[\(clock($0.seconds))] \(name($0.speaker)): \($0.text)" }).joined(separator: "\n") + "\n"
    }
    /// "SocialHub call transcript 2026-12-12 14-05.txt" (local time).
    public static func name(startedAt: Double, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: Date(timeIntervalSince1970: startedAt / 1000))
        let stamp = String(format: "%04d-%02d-%02d %02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0, c.hour ?? 0, c.minute ?? 0) // i18n-ignore: file name stamp
        return "SocialHub call transcript \(stamp).txt" // i18n-ignore: generated file name
    }
}

public struct CallTranscriptSection: Codable, Hashable, Sendable {
    /// Milliseconds since 1970.
    public var startedAt: Double
    public var seconds: Int
    public var lines: [CallTranscriptLine]
    public init(startedAt: Double, seconds: Int, lines: [CallTranscriptLine]) {
        self.startedAt = startedAt; self.seconds = seconds; self.lines = lines
    }
}
/// A call's transcript message (`{"call_transcript": {call, media, sections, truncated?, rough?}}`,
/// core `call_transcript_ok`; web `CallTranscriptRecord`). `call` links its summary; `rough`: made
/// in a browser.
public struct CallTranscriptRecord: Codable, Hashable, Sendable {
    public var media: String
    public var sections: [CallTranscriptSection]
    public var truncated: Bool
    public var call: String?
    public var rough: Bool
    public init(media: String, sections: [CallTranscriptSection], truncated: Bool = false, call: String? = nil, rough: Bool = false) {
        self.media = media; self.sections = sections; self.truncated = truncated; self.call = call; self.rough = rough
    }
    /// The plain text a summary is made from: "Name: line" per line, sections in order.
    public func plainText(name: (String) -> String) -> String {
        sections.flatMap { $0.lines.map { "\(name($0.speaker)): \($0.text)" } }.joined(separator: "\n")
    }
    /// "Call transcript" (core `call_transcript_line`): one continuous transcript, no sections shown.
    public static var heading: String { L10n.Calls.transcriptHeading }
    public var title: String { Self.heading }
    /// Every line of every section in time order, `seconds` from the first section's start
    /// (web `transcriptEntries`; shared vectors frontend/tests/unit/call-transcript-file.vectors.json).
    public var entries: [CallTranscriptEntry] {
        let ordered = sections.sorted { $0.startedAt < $1.startedAt }
        let first = ordered.first?.startedAt ?? 0
        return ordered.flatMap { section -> [CallTranscriptEntry] in
            let offset = max(0, Int(((section.startedAt - first) / 1000).rounded()))
            return section.lines.compactMap { line in
                let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
                return text.isEmpty ? nil : CallTranscriptEntry(speaker: line.speaker, seconds: offset + max(0, line.at), text: text)
            }
        }
    }
    /// When transcription first started (milliseconds since 1970).
    public var startedAt: Double { sections.map(\.startedAt).min() ?? 0 }
    public var note: String { media == "video" ? L10n.Calls.transcriptNoteVideo : L10n.Calls.transcriptNoteVoice }

    /// A received transcript (the core already checked it), speakers mapped to app person ids.
    public static func received(_ json: JSONValue, personId: (String) -> String) -> CallTranscriptRecord? {
        guard let list = json["sections"].array, !list.isEmpty else { return nil }
        let sections = list.map { s in
            CallTranscriptSection(startedAt: s["started_at"].double ?? 0, seconds: s["seconds"].int ?? 0,
                                  lines: (s["lines"].array ?? []).compactMap { l in
                                      guard let speaker = l["speaker"].string, let text = l["text"].string else { return nil }
                                      return CallTranscriptLine(speaker: personId(speaker), at: l["at"].int ?? 0, text: text)
                                  })
        }
        return CallTranscriptRecord(media: json["media"].string ?? "audio", sections: sections, truncated: json["truncated"].bool ?? false,
                                    call: json["call"].string, rough: json["rough"].bool ?? false)
    }
    /// The sections as `call_transcript_record` sends them (speakers are account ids already).
    public static func wire(_ sections: [CallTranscriptSection]) -> JSONValue {
        .array(sections.map { s in
            .object(["started_at": .number(s.startedAt.rounded()), "seconds": .number(Double(s.seconds)),
                     "lines": .array(s.lines.map { .object(["speaker": .string($0.speaker), "at": .number(Double($0.at)), "text": .string($0.text)]) })])
        })
    }
}

/// Who a recognised word came from: this device's microphone or the other side's audio (one-to-one).
public enum CallSpeaker: String, Sendable { case local, remote }
/// A recognised word (or phrase) with its times in seconds from the start of the section.
/// `speaker`: the stream it came from: "local" (this device's microphone), "remote" (the other side
/// of a one-to-one call) or a group participant id; the engine turns these into account ids.
public struct CallHeardSegment: Equatable, Sendable {
    public var speaker: String
    public var text: String
    public var start: TimeInterval
    public var end: TimeInterval
    public init(speaker: String, text: String, start: TimeInterval, end: TimeInterval) {
        self.speaker = speaker; self.text = text; self.start = start; self.end = end
    }
    public init(speaker: CallSpeaker, text: String, start: TimeInterval, end: TimeInterval) {
        self.init(speaker: speaker.rawValue, text: text, start: start, end: end)
    }
}
public enum CallTranscriptLines {
    /// A pause this long (seconds) starts a new line even when the same person keeps talking.
    public static let pause: TimeInterval = 1.6
    /// Words from both audio streams merged into lines in time order: one speaker's words join
    /// into a line until the other one speaks or they pause. `local`/`remote` are the speakers' ids.
    public static func lines(_ segments: [CallHeardSegment], local: String, remote: String) -> [CallTranscriptLine] {
        lines(segments) { $0 == CallSpeaker.local.rawValue ? local : remote }
    }
    /// Words from every stream merged into lines (web `transcriptLines`); `speaker` maps a stream
    /// ("local", "remote" or a participant id) to its account id.
    public static func lines(_ segments: [CallHeardSegment], speaker: (String) -> String) -> [CallTranscriptLine] {
        var lines: [CallTranscriptLine] = []
        var last: (speaker: String, end: TimeInterval)?
        let sorted = segments.enumerated().sorted { a, b in
            a.element.start == b.element.start ? a.offset < b.offset : a.element.start < b.element.start
        }.map(\.element)
        for segment in sorted {
            let word = segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !word.isEmpty else { continue }
            if let previous = last, previous.speaker == segment.speaker, segment.start - previous.end <= pause, var line = lines.popLast() {
                line.text += " " + word
                if line.text.count > 1900 { lines.append(line); last = nil; continue }
                lines.append(line)
            } else {
                lines.append(CallTranscriptLine(speaker: speaker(segment.speaker), at: max(0, Int(segment.start)), text: word))
            }
            last = (segment.speaker, segment.end)
        }
        return lines
    }
}

/// The app's on-device transcriber for calls (Voz, fed by the call's microphone and the other
/// side's audio; a fake one in UI tests). Nothing it hears or writes leaves the device.
@MainActor
public protocol CallTranscriber: AnyObject {
    /// Starts listening to this device's microphone ("local") and the call's remote audio: the
    /// other side of a one-to-one call ("remote", `CallMedia`) or each participant of a group call
    /// (by participant id, `GroupCallMedia`). False when it can't (no model yet).
    func start(media: AnyObject?) async -> Bool
    /// Stops and returns what was heard since `start`, times from that start.
    func stop() async -> [CallHeardSegment]
    /// While muted, the microphone's words are not transcribed.
    func setMuted(_ muted: Bool)
    /// This device can transcribe now (the speech model is on it). Read again on every tap, so
    /// the toggle turns on once a download finishes during the call.
    var ready: Bool { get }
    /// What this device can do (level and power) for the election; read when the call starts and
    /// on every tap.
    var capability: CallTranscribeCap { get }
    /// A group call's participants or their audio changed: hear every participant's stream now.
    func refresh(media: AnyObject?)
}

public extension CallTranscriber {
    var ready: Bool { true }
    var capability: CallTranscribeCap { ready ? CallTranscribeCap(level: 2, power: 1) : .none }
    func refresh(media: AnyObject?) {}
}

// MARK: - The summary in the chat

/// A call's AI summary message (`{"call_summary": {call, bullets, model, again?}}`, core `call_summary_ok`;
/// web `CallSummaryRecord`): made on a participant's device from the transcript. Since 14 Dec 2026 one
/// paragraph in `bullets[0]`; older ones had several bullets and show joined. `again`: made with
/// "Summarize again", it replaces the earlier summary for everyone.
public struct CallSummaryRecord: Codable, Hashable, Sendable {
    public var call: String
    public var bullets: [String]
    /// "apple" (Apple Intelligence), "offline" (a downloaded model) or "browser" (a browser's built-in model).
    public var model: String
    public var again: Bool
    public init(call: String, bullets: [String], model: String, again: Bool = false) {
        self.call = call; self.bullets = bullets; self.model = model; self.again = again
    }
    public var note: String { MessageSummaries.note(model) }
    /// The summary as one paragraph (older ones: their bullets joined).
    public var text: String { VoiceSummary.paragraph(bullets) }
    public static func received(_ json: JSONValue) -> CallSummaryRecord? {
        guard let call = json["call"].string, let bullets = json["bullets"].array?.compactMap(\.string), !bullets.isEmpty else { return nil }
        return CallSummaryRecord(call: call, bullets: bullets, model: json["model"].string ?? "apple", again: json["again"].bool == true)
    }
    /// Bullets as the core accepts them: 1–8, trimmed, at most 1200 characters, no repeats.
    public static func clean(_ bullets: [String]) -> [String] {
        var seen = Set<String>()
        return bullets.compactMap { b -> String? in
            let line = b.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !line.isEmpty, seen.insert(line).inserted else { return nil }
            return line.count <= MessageSummaries.maxCharacters ? line : nil
        }.prefix(8).map { $0 }
    }
}

/// The app's on-device summarizer (Apple Foundation Models; a fake one in UI tests). It sees only
/// the transcript text and returns bullets; nothing leaves the device.
@MainActor
public protocol CallSummarizer: AnyObject {
    /// "apple" or "offline" while this device can summarize now, else nil.
    var model: String? { get }
    func summarize(_ text: String) async throws -> [String]
}
