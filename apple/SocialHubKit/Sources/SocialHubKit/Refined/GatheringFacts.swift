// What the refined design's card says about an event or a space: the tile, one line, who takes part.
// Web counterpart: frontend/src/lib/components/GatheringCard.tsx (the REFINED branch), list-groups.ts (`groupIcon`)
import Foundation

public struct GatheringFacts: Hashable, Sendable {
    public enum Tile: Hashable, Sendable {
        /// "Oct", "23"; `label` is the whole date for VoiceOver.
        case date(month: String, day: String, label: String)
        /// "4.7" under a star; `label` is the whole rating.
        case stars(String, label: String)
        case noDate
        case place
    }

    public var tile: Tile
    public var meta: String
    public var people: String
    public var cancelled = false

    /// `names`: people you know who go there.
    public static func event(_ event: EventItem, names: [String], timeZone: TimeZone = .current) -> GatheringFacts {
        let exact = ItemDates.date(event.startsAt)
        let start = exact ?? ListGrouper.eventDate(event.date, time: event.time)
        let cancelled = event.cancelled == true
        let people: String
        if let source = event.listingSource { people = source.name }
        else { people = who(names) ?? (event.going ? L10n.Events.youreGoing : L10n.Events.beFirst) }
        return GatheringFacts(tile: tile(start, timeZone: timeZone),
                              meta: cancelled ? L10n.Events.cancelled : timeAndPlace(event, exact: exact, timeZone: timeZone),
                              people: people, cancelled: cancelled)
    }

    public static func space(_ space: SpaceItem, names: [String]) -> GatheringFacts {
        let stars = SpaceFacts.stars(space.rating)
        let meta = [SpaceType.label(space.category), SpaceFacts.distance(space.distance) ?? space.distance]
        let people = space.listingSource != nil ? L10n.Places.spaceListing : who(names) ?? L10n.Spaces.nextPlace
        return GatheringFacts(tile: stars.map { .stars($0, label: space.rating) } ?? .place,
                              meta: meta.filter { !$0.isEmpty }.joined(separator: " · "), people: people)
    }

    /// What VoiceOver reads after the title.
    public var spoken: String {
        var parts: [String] = []
        switch tile {
        case .date(_, _, let label), .stars(_, let label): parts.append(label)
        case .noDate, .place: break
        }
        parts += [meta, people]
        return parts.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private static func tile(_ start: Date?, timeZone: TimeZone) -> Tile {
        guard let start else { return .noDate }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let day = calendar.component(.day, from: start)
        return .date(month: L10nFormat.date(start, template: "MMM", timeZone: timeZone), day: "\(day)",
                     label: L10nFormat.date(start, template: "EEEEdMMMMy", timeZone: timeZone))
    }

    /// "18:00 · c-base"; a conference's session names the conference instead of the hall.
    private static func timeAndPlace(_ event: EventItem, exact: Date?, timeZone: TimeZone) -> String {
        let written = event.time.split(separator: "–").first.map(String.init) ?? ""
        let time = exact.map { ItemDates.clock($0, timeZone) } ?? written.trimmingCharacters(in: .whitespaces)
        var place = event.venue
        if event.parentEventId != nil, let conference = event.conference { place = conference.label }
        return [time, place].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// "Lena" / "Lena +2".
    private static func who(_ names: [String]) -> String? {
        guard let first = names.first else { return nil }
        let name = Gatherings.firstName(first)
        return names.count > 1 ? "\(name) +\(names.count - 1)" : name
    }
}

extension RefinedIcons {
    /// The round icon of a group's heading: a pin for places, a globe without one, else by its kind.
    public static func groupIcon(key: String) -> LucideIcon {
        switch key {
        case "in-town": return .planeLanding
        case "mine": return .calendarCheck
        case "interested": return .star
        case "saved": return .bookmark
        case "results", "sessions": return .search
        case "discover": return .compass
        default: break
        }
        if key.hasPrefix("other:") || key.hasSuffix(":unplaced") { return .globe }
        return key.hasPrefix("time:") ? .calendar : .mapPin
    }
}
