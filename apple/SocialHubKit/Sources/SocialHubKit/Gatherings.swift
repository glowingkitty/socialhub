// Events and spaces logic shared by the native screens: map positions, search/filter, list
// grouping per sort, "familiar faces" sentences and the "Add event"/"Add space" records.
//
// Web counterparts: frontend/src/lib/gathering-geo.ts, frontend/src/lib/pages/EventsPage.tsx,
// SpacesPage.tsx (filters, groups, attendee text), frontend/src/lib/components/GatheringCard.tsx,
// frontend/src/lib/components/AppShell.tsx (saveNew), frontend/src/lib/demo.ts (toggleGoing/toggleSpace),
// frontend/src/lib/search-text.ts (matchesGathering), frontend/src/lib/interests.ts (matchesInterests)
import Foundation

/// What events and spaces have in common on maps and cards.
public protocol GatheringRecord {
    var id: String { get }
    var title: String { get }
    var image: String { get }
    var address: String { get }
    var latitude: Double? { get }
    var longitude: Double? { get }
    var x: Double { get }
    var y: Double { get }
}

extension EventItem: GatheringRecord {}
extension SpaceItem: GatheringRecord {}

public enum GatheringKind: String, Sendable {
    case event, space
}

public enum Gatherings {
    /// Older saved demo data has only illustrative x/y (0–100 %) positions: they map onto the
    /// Friedrichshain/Kreuzberg area the illustrative map showed.
    static let north = 52.528, south = 52.478, west = 13.39, east = 13.48

    /// The map position (web `gatheringPoint`): own coordinates, else the fixture record with
    /// the same id (or, for an event, its space), else the illustrative x/y position.
    public static func point(_ item: some GatheringRecord, fixtures: DemoFixtures? = nil, spaceId: String? = nil) -> GeoPoint {
        if let latitude = item.latitude, let longitude = item.longitude { return GeoPoint(latitude: latitude, longitude: longitude) }
        if let fixtures {
            let records: [any GatheringRecord] = fixtures.spaces.map { $0 as any GatheringRecord } + fixtures.events.map { $0 as any GatheringRecord }
            var match = records.first { $0.id == item.id }
            if match == nil, let spaceId { match = fixtures.spaces.first { $0.id == spaceId } }
            if let match, let latitude = match.latitude, let longitude = match.longitude {
                return GeoPoint(latitude: latitude, longitude: longitude)
            }
        }
        return GeoPoint(latitude: north - (north - south) * item.y / 100, longitude: west + (east - west) * item.x / 100)
    }

    public static func eventPoint(_ event: EventItem, fixtures: DemoFixtures?) -> GeoPoint {
        point(event, fixtures: fixtures, spaceId: event.spaceId)
    }

    // MARK: Filters

    /// The tags' labels, searchable like the rest of the card (web `matchesGathering`).
    static func interestText(_ keys: [String]?) -> String {
        (keys ?? []).map(Interests.label).joined(separator: " ")
    }

    /// Going only, any selected interest, and the search.
    public static func filterEvents(_ events: [EventItem], search: String, goingOnly: Bool, interests: [String] = [],
                                    hostName: (String) -> String? = { _ in nil }) -> [EventItem] {
        // Without a search, the searched fields are not even put together.
        let searching = !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return events.filter { (!goingOnly || $0.going) && Interests.matches($0.interests, interests)
            && (!searching || SearchText.matches(search, $0.title, $0.venue, $0.address,
            $0.category, $0.description, $0.host, $0.hostId.flatMap(hostName), $0.listingSource?.name, interestText($0.interests))) }
    }

    /// Saved only, any selected interest, and the search.
    public static func filterSpaces(_ spaces: [SpaceItem], search: String, savedOnly: Bool, interests: [String] = [],
                                    hostName: (String) -> String? = { _ in nil }) -> [SpaceItem] {
        // Without a search, the searched fields are not even put together.
        let searching = !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return spaces.filter { (!savedOnly || $0.saved) && Interests.matches($0.interests, interests)
            && (!searching || SearchText.matches(search, $0.title, $0.city, $0.address,
            $0.category, $0.description, $0.host, $0.hostId.flatMap(hostName), $0.listingSource?.name, interestText($0.interests))) }
    }

    // MARK: Groups

    static func byTitle<T: GatheringRecord>(_ a: T, _ b: T) -> Bool {
        a.title.localizedCompare(b.title) == .orderedAscending
    }

    /// Nearby first (by city, "Events nearby · Berlin"), Upcoming (by week) or A–Z (flat).
    public static func eventGroups(_ events: [EventItem], sort: ListSort, grouper: ListGrouper, here: String,
                                   pointOf: (EventItem) -> GeoPoint, now: Date = ListGrouper.demoToday) -> [ListGroup<EventItem>] {
        switch sort {
        case .upcoming:
            return ListGrouper.groupByUpcoming(events, dateOf: { ListGrouper.eventDate($0.date, time: $0.time, now: now) }, now: now)
        case .name:
            return ListGrouper.flatList(events, by: { byTitle($0, $1) })
        default:
            return grouper.groupByPlace(.events, items: events, placeOf: { Placed(point: pointOf($0)) }, here: here)
        }
    }

    /// Nearby first (by city) or A–Z (flat).
    public static func spaceGroups(_ spaces: [SpaceItem], sort: ListSort, grouper: ListGrouper, here: String,
                                   pointOf: (SpaceItem) -> GeoPoint) -> [ListGroup<SpaceItem>] {
        if sort == .name { return ListGrouper.flatList(spaces, by: { byTitle($0, $1) }) }
        return grouper.groupByPlace(.spaces, items: spaces, placeOf: { Placed(point: pointOf($0)) }, here: here)
    }

    // MARK: Familiar faces

    static func firstName(_ name: String) -> String { name.split(separator: " ").first.map(String.init) ?? name }

    /// Card line: "Christopher is going" / "Lena was here", or the empty-state line.
    public static func cardLabel(kind: GatheringKind, names: [String], going: Bool) -> String {
        if let first = names.first { return "\(firstName(first)) \(kind == .event ? "is going" : "was here")" }
        switch kind {
        case .event: return going ? "You’re going" : "Be the first to go"
        case .space: return "Make this your next place"
        }
    }

    /// Detail line: "Christopher and 2 others are going" / "Amina and 1 other were here".
    public static func detailLabel(kind: GatheringKind, names: [String], going: Bool) -> String {
        guard let first = names.first else {
            switch kind {
            case .event: return going ? "You’re going" : "Be the first to go"
            case .space: return "Make this your next place"
            }
        }
        var text = firstName(first)
        if names.count > 1 { text += " and \(names.count - 1) \(names.count == 2 ? "other" : "others")" }
        switch kind {
        case .event: text += names.count == 1 ? " is going" : " are going"
        case .space: text += names.count == 1 ? " was here" : " were here"
        }
        return text
    }

    // MARK: New records (the "Add event" / "Add space" dialog)

    /// "Fri, Oct 30" for a calendar day (web Intl short weekday, short month, numeric day).
    public static func eventDateLabel(_ date: Date) -> String {
        return SharedFormatters.string(date, .format("EEE, MMM d"), locale: Locale(identifier: "en_US_POSIX"),
                                       calendar: Calendar(identifier: .gregorian))
    }

    /// The dialog's default day: 30 Oct 2026, noon.
    public static var defaultNewEventDate: Date {
        var parts = DateComponents(); parts.year = 2026; parts.month = 10; parts.day = 30; parts.hour = 12
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = .current
        return calendar.date(from: parts)!
    }
    public static let defaultNewTime = "18:00–21:00"
    public static let defaultNewLocation = "xHain Hack & Makespace"

    /// A copy of `template` (the first event) as your new event: you are going, nobody else yet;
    /// its curated interest tags from the form (at most five).
    public static func newEvent(from template: EventItem, id: String, title: String, location: String, date: Date, time: String,
                                interests: [String] = []) -> EventItem {
        var event = template
        event.interests = interests
        event.id = id
        event.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        event.venue = location
        event.date = eventDateLabel(date)
        event.time = time
        event.attendees = []
        event.going = true
        event.description = "A new invitation to get together. Created in this browser demo."
        return event
    }

    /// A copy of `template` (the first space) as your new, saved space.
    public static func newSpace(from template: SpaceItem, id: String, title: String, location: String,
                                interests: [String] = []) -> SpaceItem {
        var space = template
        space.interests = interests
        space.id = id
        space.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        space.address = location
        space.visitors = []
        space.description = "A new place for people to meet. Created in this browser demo."
        space.saved = true
        return space
    }
}
