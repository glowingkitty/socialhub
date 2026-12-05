// Call transcription (docs/specs/voice-transcription.md "D. Calls"): the consent rules every
// device in a call applies to the same `transcribe` signals, the texts, and the transcript the
// transcribing device puts into the chat after the call.
//
// - Someone turns it on (`request`, a new section id). Everyone else must allow; it starts only
//   once every participant allowed (the requester counts as allowed). One decline ends the run.
// - The requester's device transcribes, locally (Voz in the app). Only these small signals and,
//   after the call, the end-to-end encrypted transcript message leave a device.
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
            if p == requester { return rest.ended(CallTranscribeNotice(kind: .left, by: p)) }
            return CallTranscribeStep(state: rest.settled(me: me), ended: nil)
        }
    }

    /// This device transcribes right now (it asked, and everyone allowed).
    public func transcribing(me: String) -> Bool { status == .active && requester == me }
    /// The toggle shows on (with the glow) for everyone while transcription runs or is paused.
    public var on: Bool { status == .active || status == .paused }
    /// What tapping the toggle means for this device (nil: it can't start it here).
    public func toggleAction(canTranscribe: Bool) -> CallTranscribeAction? {
        switch status {
        case .off: return canTranscribe ? .request : nil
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
    public static let label = "Transcribe"
    public static let labelOn = "Transcribing"
    public static let prompt = "Allow this call to be transcribed on device?"
    public static let allow = "Allow"
    public static let decline = "Decline"
    /// Tapping the greyed-out toggle on the web (web `TRANSCRIBE_TEXT.unavailable`).
    public static let webOnly = "Transcription runs offline in the SocialHub app. Get the app to transcribe calls."
    /// Tapping the greyed-out toggle in the app while the speech model isn't on this device yet.
    public static let modelMissing = "Transcription runs offline on this device. The speech model is still downloading; try again once it’s ready."
    /// Either way the other person can still start it, and this device can allow it.
    /// The greyed-out toggle's accessibility label (web `TRANSCRIBE_TEXT.unavailableLabel`).
    public static let unavailableLabel = "Transcribe, not available here"
    public static let canStillAllow = "You can still allow it when someone in the call starts it."

    /// The toggle's accessibility label.
    public static func toggleLabel(_ t: CallTranscribe, canTranscribe: Bool) -> String {
        if t.on { return "Stop transcription" }
        switch t.status {
        case .asking: return "Cancel the transcription request"
        case .asked: return "Decline transcription"
        default: return canTranscribe ? "Transcribe this call" : unavailableLabel
        }
    }

    /// The line under the controls; `name` gives "You" or the person's name.
    public static func status(_ t: CallTranscribe, me: String, name: (String) -> String) -> String? {
        func who(_ p: String?) -> String { p.map(name) ?? "Someone" }
        func possessive(_ p: String?) -> String { p == me ? "your" : "\(who(p))’s" }
        switch t.status {
        case .asking:
            let waiting = t.participants.filter { !t.allowed.contains($0) }.map(who)
            return "Waiting for \(waiting.joined(separator: ", ")) to allow transcription…"
        case .asked:
            return "\(who(t.requester)) wants to transcribe this call on their device. The audio stays there; only the text is shared with this chat, end-to-end encrypted."
        case .active:
            return "Transcribing on \(possessive(t.requester)) device"
        case .paused:
            return "Transcription paused until everyone allows"
        case .off:
            guard let notice = t.notice else { return nil }
            switch notice.kind {
            case .declined: return notice.by == me ? "You declined transcription" : "\(who(notice.by)) declined transcription"
            case .left: return "Transcription stopped"
            case .stopped: return "\(notice.by == me ? "You" : who(notice.by)) stopped transcription · what was transcribed is kept"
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
public struct CallTranscriptSection: Codable, Hashable, Sendable {
    /// Milliseconds since 1970.
    public var startedAt: Double
    public var seconds: Int
    public var lines: [CallTranscriptLine]
    public init(startedAt: Double, seconds: Int, lines: [CallTranscriptLine]) {
        self.startedAt = startedAt; self.seconds = seconds; self.lines = lines
    }
}
/// A call's transcript message (`{"call_transcript": {call, media, sections, truncated?}}`, core
/// `call_transcript_ok`; web `CallTranscriptRecord`).
public struct CallTranscriptRecord: Codable, Hashable, Sendable {
    public var media: String
    public var sections: [CallTranscriptSection]
    public var truncated: Bool
    public init(media: String, sections: [CallTranscriptSection], truncated: Bool = false) {
        self.media = media; self.sections = sections; self.truncated = truncated
    }
    /// "Call transcript · 2 sections" (core `call_transcript_line`).
    public static func title(_ sections: Int) -> String {
        sections == 1 ? "Call transcript · 1 section" : "Call transcript · \(sections) sections"
    }
    public var title: String { Self.title(sections.count) }
    public var note: String { "\(media == "video" ? "Video call" : "Voice call") · transcribed on device" }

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
        return CallTranscriptRecord(media: json["media"].string ?? "audio", sections: sections, truncated: json["truncated"].bool ?? false)
    }
    /// The sections as `call_transcript_record` sends them (speakers are account ids already).
    public static func wire(_ sections: [CallTranscriptSection]) -> JSONValue {
        .array(sections.map { s in
            .object(["started_at": .number(s.startedAt.rounded()), "seconds": .number(Double(s.seconds)),
                     "lines": .array(s.lines.map { .object(["speaker": .string($0.speaker), "at": .number(Double($0.at)), "text": .string($0.text)]) })])
        })
    }
}

/// Who a recognised word came from: this device's microphone or the other side's audio.
public enum CallSpeaker: String, Sendable { case local, remote }
/// A recognised word (or phrase) with its times in seconds from the start of the section.
public struct CallHeardSegment: Equatable, Sendable {
    public var speaker: CallSpeaker
    public var text: String
    public var start: TimeInterval
    public var end: TimeInterval
    public init(speaker: CallSpeaker, text: String, start: TimeInterval, end: TimeInterval) {
        self.speaker = speaker; self.text = text; self.start = start; self.end = end
    }
}
public enum CallTranscriptLines {
    /// A pause this long (seconds) starts a new line even when the same person keeps talking.
    public static let pause: TimeInterval = 1.6
    /// Words from both audio streams merged into lines in time order: one speaker's words join
    /// into a line until the other one speaks or they pause. `local`/`remote` are the speakers' ids.
    public static func lines(_ segments: [CallHeardSegment], local: String, remote: String) -> [CallTranscriptLine] {
        var lines: [CallTranscriptLine] = []
        var last: (speaker: CallSpeaker, end: TimeInterval)?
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
                lines.append(CallTranscriptLine(speaker: segment.speaker == .local ? local : remote, at: max(0, Int(segment.start)), text: word))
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
    /// Starts listening to this device's microphone and the call's remote audio. False when it
    /// can't (no model yet).
    func start(media: CallMedia?) async -> Bool
    /// Stops and returns what was heard since `start`, times from that start.
    func stop() async -> [CallHeardSegment]
    /// While muted, the microphone's words are not transcribed.
    func setMuted(_ muted: Bool)
    /// This device can transcribe now (the speech model is on it). Read again on every tap, so
    /// the toggle turns on once a download finishes during the call.
    var ready: Bool { get }
}

public extension CallTranscriber {
    var ready: Bool { true }
}
