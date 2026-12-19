import Foundation

/// Who is going to or interested in an event among the people you met, and who sees your own
/// marks (docs/specs/events-projects.md "Interested and who sees it"; web `lib/event-people.ts`).
/// Marks travel only inside sealed peer cards to the chosen audience; the server learns nothing.
public enum EventMarks {
    public enum Audience: String, CaseIterable, Sendable {
        case nobody, met, close
        public static let standard = Audience.met
        public var title: String {
            switch self {
            case .nobody: L10n.Events.visibilityNobody
            case .met: L10n.Events.visibilityMet
            case .close: L10n.Events.visibilityClose
            }
        }
    }

    public struct Mark: Equatable, Sendable {
        public var eventId: String
        public var interested: Bool
        public init(eventId: String, interested: Bool) { self.eventId = eventId; self.interested = interested }
    }

    /// `{"i": id, "s": "g"|"i"}` entries from a card.
    public static func parse(_ value: JSONValue) -> [Mark] {
        (value.array ?? []).compactMap { entry in
            guard let id = entry["i"].text, let state = entry["s"].string, state == "g" || state == "i" else { return nil }
            return Mark(eventId: id, interested: state == "i")
        }
    }

    /// Peers (person ids) going to / interested in the event. `attendees` are the sample's familiar faces.
    public static func going(_ event: EventItem, marks: [String: [Mark]]) -> [String] {
        var seen = Set<String>()
        let known = (event.rsvp?.connectionsGoing.map(\.id) ?? event.attendees)
        let marked = marks.sorted { $0.key < $1.key }.filter { $0.value.contains { $0.eventId == event.id && !$0.interested } }.map(\.key)
        return (known + marked).filter { seen.insert($0).inserted }
    }

    public static func interested(_ event: EventItem, marks: [String: [Mark]]) -> [String] {
        marks.sorted { $0.key < $1.key }.filter { $0.value.contains { $0.eventId == event.id && $0.interested } }.map(\.key)
    }

    /// The `.ics` for an answer: tentative and free for interested, confirmed and busy for going;
    /// the sequence goes up, so importing it again updates the same entry (same UID).
    public static func availability(_ ics: String, interested: Bool, now: Date = Date()) -> String {
        var lines = ics.components(separatedBy: "\r\n").filter { line in
            !(line.hasPrefix("STATUS:") || line.hasPrefix("TRANSP:") || line.hasPrefix("SEQUENCE:"))
        }
        guard let end = lines.firstIndex(of: "END:VEVENT") else { return ics }
        lines.insert(contentsOf: [interested ? "STATUS:TENTATIVE" : "STATUS:CONFIRMED",
                                  interested ? "TRANSP:TRANSPARENT" : "TRANSP:OPAQUE",
                                  "SEQUENCE:\(Int(now.timeIntervalSince1970 / 60))"], at: end)
        return lines.joined(separator: "\r\n")
    }
}
