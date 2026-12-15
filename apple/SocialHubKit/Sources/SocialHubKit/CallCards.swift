// One call card per call (Marco, 13 Dec 2026; docs/specs/voice-transcription.md "The call card";
// web `frontend/src/lib/calls/call-card.ts`, same rules and shared vectors in
// frontend/tests/unit/call-card.vectors.json). A call still arrives as several end-to-end
// encrypted messages (the "started" line, the line with its length, the transcript, the AI
// summary); the chat shows them as ONE card. Missed, cancelled, declined, busy and failed calls
// keep their own compact line. Presentation only: nothing is sent or changed.
import Foundation

/// A connected call shown as one card, placed where its first message is.
public struct CallCard: Hashable, Sendable, Identifiable {
    /// Stable key: the first message's id.
    public var id: String
    public var media: String
    public var group: Bool
    /// This account called (the card sits on your side, like the call line did).
    public var outgoing: Bool
    /// When the call started, when known.
    public var startedAt: Date?
    /// The call's length, once it ended.
    public var seconds: Int?
    public var started: Message?
    public var ended: Message?
    public var transcript: Message?
    public var summary: Message?
    /// When the transcript arrived, for "Summarising…".
    public var transcriptAt: Date?

    public enum Body: String, Sendable { case summary, summarising, preview, details }

    /// How long after the transcript a summary is still expected (it usually comes within seconds).
    public static let summaryWait: TimeInterval = 120
    /// Transcript lines in the preview when no summary will come.
    public static let previewLines = 2

    /// What the card shows under its header at `now`.
    public func body(now: Date) -> Body {
        if summary != nil { return .summary }
        guard let record = transcript?.callTranscript,
              record.sections.contains(where: { $0.lines.contains { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } })
        else { return .details }
        // Made in a browser: no summary will come from this call's device.
        if !record.rough, let at = transcriptAt, now.timeIntervalSince(at) < Self.summaryWait { return .summarising }
        return .preview
    }

    /// "Voice call" / "Video call" / "Group voice call" / "Group video call".
    public var title: String {
        if group { return media == "video" ? L10n.Calls.groupVideoTitle : L10n.Calls.groupVoiceTitle }
        return media == "video" ? L10n.Calls.cardVideo : L10n.Calls.cardVoice
    }

    /// The header's parts: kind, start time (`time`, formatted by the caller) and length.
    public func headerParts(time: String?, duration: (Int) -> String = CallText.historyDuration) -> [String] {
        [title, time, seconds.map(duration)].compactMap { $0 }.filter { !$0.isEmpty }
    }
    public func header(time: String?) -> String { headerParts(time: time).joined(separator: " · ") }
}

public enum ChatEntry: Hashable, Sendable, Identifiable {
    case message(Message)
    case call(CallCard)
    public var id: String {
        switch self {
        case .message(let m): m.id
        case .call(let c): "call-card-\(c.id)"
        }
    }
}

/// Page cursors always refer to real messages, including the ones folded into a card.
/// Companions can come from outside the middle of the visible page.
public enum ChatPageProjection {
    public static func ordered(_ page: [Message], companions: [Message]) -> [Message] {
        let presented = Set(page.map(\.id))
        guard companions.contains(where: { !presented.contains($0.id) }) else { return page }
        return (page + companions.filter { !presented.contains($0.id) }).sorted {
            if let a = $0.details?.sequence, let b = $1.details?.sequence, a != b { return a < b }
            if $0.sentAt != $1.sentAt { return ($0.sentAt ?? .distantPast) < ($1.sentAt ?? .distantPast) }
            return $0.id < $1.id
        }
    }

    public static func companions(of page: [Message], in history: [Message]) -> [Message] {
        guard history.count > page.count else { return [] }
        let visible = Set(page.map(\.id))
        var matches = history.filter { $0.messageSummary.map { visible.contains($0.target) } == true }
        guard page.contains(where: { $0.call != nil || $0.callSummary != nil || $0.callTranscript != nil }) else { return matches }
        let calls = history.filter { $0.call != nil || $0.callSummary != nil || $0.callTranscript != nil }
        for case let .call(card) in CallCards.entries(calls) {
            let parts = [card.started, card.ended, card.transcript, card.summary].compactMap { $0 }
            if parts.contains(where: { visible.contains($0.id) }) {
                matches.append(contentsOf: parts.filter { !visible.contains($0.id) })
            }
        }
        return matches
    }
}

public enum CallCards {
    /// The chat's entries: messages, with each connected call's messages folded into one card.
    public static func entries(_ messages: [Message]) -> [ChatEntry] {
        // Entries refer to cards by index so cards can be filled in after they were placed.
        enum Slot { case message(Message), card(Int) }
        var slots: [Slot] = []
        var cards: [CallCard] = []
        func newCard(_ m: Message, media: String, group: Bool) -> Int {
            cards.append(CallCard(id: m.id, media: media, group: group, outgoing: m.call?.outgoing ?? false))
            slots.append(.card(cards.count - 1))
            return cards.count - 1
        }
        for m in messages {
            if let call = m.call, call.outcome == .started || call.outcome == .completed {
                let group = call.group == true
                // A call that is still open (started, not ended) of the same kind takes this line.
                let open = cards.indices.reversed().first { i in
                    cards[i].ended == nil && cards[i].media == call.media && cards[i].group == group
                        && (cards[i].started != nil || cards[i].transcript != nil)
                }
                if call.outcome == .started {
                    let i = open ?? newCard(m, media: call.media, group: group)
                    if cards[i].started == nil { cards[i].started = m }
                    if cards[i].startedAt == nil { cards[i].startedAt = m.sentAt }
                } else {
                    let i = open.flatMap { cards[$0].started != nil ? $0 : nil } ?? newCard(m, media: call.media, group: group)
                    cards[i].ended = m
                    cards[i].seconds = call.seconds
                    if cards[i].started == nil { cards[i].startedAt = m.sentAt.map { $0.addingTimeInterval(-TimeInterval(call.seconds)) } }
                }
            } else if let record = m.callTranscript {
                // The latest call of this kind without a transcript; else a card of its own.
                let i = cards.indices.reversed().first { cards[$0].transcript == nil && cards[$0].media == record.media }
                    ?? newCard(m, media: record.media, group: false)
                cards[i].transcript = m
                cards[i].transcriptAt = m.sentAt
                if cards[i].startedAt == nil, let first = record.sections.map(\.startedAt).min() {
                    cards[i].startedAt = Date(timeIntervalSince1970: first / 1000)
                }
            } else if let summary = m.callSummary {
                guard summary.model != "apple" else { continue }
                // Its call's card; a second summary of the same call (two devices raced) is not shown.
                // "Summarize again" replaces it for everyone (the latest wins).
                if let match = cards.indices.first(where: { cards[$0].transcript?.callTranscript?.call == summary.call }) {
                    if cards[match].summary == nil || summary.again { cards[match].summary = m }
                    continue
                }
                // Else the latest card with a transcript and no summary. A summary never shows on its own (Marco,
                // 14 Dec 2026): with no call to join (its transcript deleted, or an old standalone one) it is hidden.
                if let i = cards.indices.reversed().first(where: { cards[$0].summary == nil && cards[$0].transcript != nil }) {
                    cards[i].summary = m
                }
            } else if m.messageSummary != nil {
                // A shared AI summary shows on its message, never on its own.
                continue
            } else {
                slots.append(.message(m))
            }
        }
        return slots.map { slot in
            switch slot {
            case .message(let m): .message(m)
            case .card(let i): .call(cards[i])
            }
        }
    }
}
