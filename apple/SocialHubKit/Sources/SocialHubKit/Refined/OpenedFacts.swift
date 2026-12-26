// What the refined design's page of an opened event or space says, and which sections it has.
// Web counterparts: frontend/src/lib/components/EventOpen.tsx, SpaceOpen.tsx, frontend/src/lib/pages/EventsPage.tsx (`more`)
import Foundation

public enum EventSection: String, CaseIterable, Sendable {
    case schedule, about, people, place, pictures, more

    public var title: String {
        switch self {
        case .schedule: L10n.Events.schedule
        case .about: L10n.Events.sectionAbout
        case .people: L10n.Common.people
        case .place: L10n.Places.kindPlace
        case .pictures: L10n.Events.sectionPictures
        case .more: L10n.Events.moreEvents
        }
    }

    public var icon: LucideIcon {
        switch self {
        case .schedule: .calendarDays
        case .more: .calendar
        default: RefinedIcons.section[rawValue] ?? .sparkles
        }
    }
}

public enum SpaceSection: String, CaseIterable, Sendable {
    case events, about, people, pictures, communities

    public var title: String {
        switch self {
        case .events: L10n.Common.events
        case .about: L10n.Spaces.tabAbout
        case .people: L10n.Common.people
        case .pictures: L10n.Events.sectionPictures
        case .communities: L10n.Groups.communityTab
        }
    }

    public var icon: LucideIcon { RefinedIcons.section[rawValue] ?? .sparkles }

    public static func of(photos: Bool) -> [SpaceSection] {
        allCases.filter { $0 != .pictures || photos }
    }
}

public enum OpenedFacts {
    // MARK: Event

    /// `familiar`: people you know who go. `interested`: people you met who are interested.
    public static func sections(_ event: EventItem, familiar: [String], interested: [String],
                                sessions: Bool, photos: Bool, more: Bool) -> [EventSection] {
        let known = !familiar.isEmpty || !interested.isEmpty
        var sections: [EventSection] = sessions ? [.schedule, .about] : [.about]
        if event.listingSource == nil || event.rsvp != nil || known { sections.append(.people) }
        if event.body?.online == nil { sections.append(.place) }
        if photos { sections.append(.pictures) }
        if more { sections.append(.more) }
        return sections
    }

    /// "3 friends are going", "Lena is going", "Lena and 2 others you met are interested"; empty when nobody you know takes part.
    public static func friends(going: [String], interested: [String]) -> String {
        if let first = going.first {
            return going.count > 1 ? L10n.Events.friendsGoing(count: going.count)
                : L10n.Events.familiarGoingOne(name: Gatherings.firstName(first))
        }
        guard let first = interested.first else { return "" }
        let name = Gatherings.firstName(first)
        return interested.count > 1 ? L10n.Events.metInterestedMore(count: interested.count - 1, name: name)
            : L10n.Events.metInterestedOne(name: name)
    }

    /// "2 you know · 5 others": only the numbers the page knows anyway.
    public static func going(_ event: EventItem, familiar: Int) -> String? {
        guard let rsvp = event.rsvp else { return nil }
        if familiar == 0 { return ItemCopy.summary(rsvp) }
        let others = max(0, rsvp.going - familiar - (event.going ? 1 : 0))
        return L10n.Events.knownAndOthers(others: others, known: "\(familiar)")
    }

    /// The demo's dates are English words; a single day is shown in the reader's language.
    public static func date(_ event: EventItem) -> String {
        let written = event.date
        guard written.range(of: #"^[A-Z][a-z]{2}, [A-Z][a-z]{2} \d{1,2}$"#, options: .regularExpression) != nil,
              let day = ListGrouper.eventDate(written, time: event.time) else { return written }
        return L10nFormat.date(day, template: "EEEMMMd", timeZone: .current)
    }

    public static func time(_ event: EventItem) -> String {
        event.time.replacingOccurrences(of: #"\s*–\s*"#, with: " – ", options: .regularExpression)
    }

    /// Still to come at the same space or by the same host, soonest first.
    public static func more(_ event: EventItem, in events: [EventItem], now: Date) -> [EventItem] {
        let found = events.compactMap { item -> (start: Date, item: EventItem)? in
            guard item.id != event.id, item.parentEventId == nil else { return nil }
            let place = !event.spaceId.isEmpty && item.spaceId == event.spaceId
            let host = event.hostId != nil && item.hostId == event.hostId
            let start = ItemDates.date(item.startsAt) ?? ListGrouper.eventDate(item.date, time: item.time) ?? .distantFuture
            return (place || host) && start >= now ? (start, item) : nil
        }
        return found.sorted { $0.start < $1.start }.prefix(6).map(\.item)
    }

    // MARK: Space

    /// "Library · Berlin" beside the stars: what is written about it where nobody rated, its type, and the
    /// city when no distance is known.
    public static func about(_ space: SpaceItem) -> String {
        let rated = SpaceFacts.stars(space.rating) != nil
        let nobody = space.rating.range(of: #"^0\b"#, options: .regularExpression) != nil
        let parts = [rated || nobody ? "" : space.rating, SpaceType.label(space.category),
                     SpaceFacts.distance(space.distance) == nil ? space.city ?? "" : ""]
        return parts.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
