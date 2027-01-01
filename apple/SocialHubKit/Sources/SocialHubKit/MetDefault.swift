// "Where did you meet?" (docs/specs/met-default.md): the default place, the picker's ranking and
// the links from a met place to the SocialHub event or space it is. Pure functions: the position
// is read and compared on the device by the caller and never leaves it.
//
// Default, in this order (the person can change it before saving). A place someone chose on the code
// screen comes before all of it (`OwnPick`, AppModel+MetDefault.swift):
//  1. checked in at an event or space now -> that event or space;
//  2. a joined or Interested event that is on now -> that event (its venue space as well);
//  3. an event or space named in the connection code that was scanned (a public id);
//  4. a saved space the position is near -> that space;
//  5. nothing here: the picker keeps its own behaviour (plain location, map place).
//
// Web counterpart: frontend/src/lib/met-default.ts (tests: frontend/tests/unit/met-default.spec.ts)
import Foundation

/// An event or space named in a connection code: only its public id.
public struct MetHint: Hashable, Sendable {
    public enum Kind: String, Sendable { case event, space }
    public var kind: Kind
    public var id: String
    public init(kind: Kind, id: String) { self.kind = kind; self.id = id }
}

/// Where "Met at X" leads.
public typealias MetTarget = MetHint

public enum MetReason: String, Sendable { case picked, checkin, joined, code, near }

public struct MetDefaultResult: Equatable, Sendable {
    public var place: MeetingPlace
    public var reason: MetReason
    public init(place: MeetingPlace, reason: MetReason) { self.place = place; self.reason = reason }
}

/// A SocialHub event or space in the picker.
public struct MetEntry: Equatable, Sendable {
    public var place: MeetingPlace
    public var kind: MetHint.Kind
    /// "Event · now", "Space · hackerspace"; nil for an event that is not around now (search only).
    public var label: String?
    public var distance: Double?
    /// 0 event on now · 1 space · 2 event about to start or just over · 3 other events (search only).
    public var tier: Int
}

public enum MetDefault {
    /// SocialHub entries are listed up to this far away without a search.
    public static let nearbyEntryMetres: Double = 2_000
    public static let maxEntries = 6

    public struct Input {
        public var now: Date
        public var events: [EventItem]
        public var spaces: [SpaceItem]
        public var ownEvent: Checkins.EventCheckin?
        public var ownSpace: Checkins.SpaceCheckin?
        /// The device position when location is already allowed; never asked for here.
        public var position: GeoPoint?
        public var hint: MetHint?
        public var fixtures: DemoFixtures?
        /// Lockdown (docs/specs/lockdown.md LD-5): no place is suggested or named in the own code.
        public var off = false
        public init(now: Date, events: [EventItem], spaces: [SpaceItem], ownEvent: Checkins.EventCheckin? = nil,
                    ownSpace: Checkins.SpaceCheckin? = nil, position: GeoPoint? = nil, hint: MetHint? = nil,
                    fixtures: DemoFixtures? = nil) {
            self.now = now; self.events = events; self.spaces = spaces; self.ownEvent = ownEvent
            self.ownSpace = ownSpace; self.position = position; self.hint = hint; self.fixtures = fixtures
        }
    }

    private static func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        return value
    }

    // MARK: Places

    /// An event as the place where people met: the event's name, linked to it and its venue space.
    public static func eventPlace(_ event: EventItem, spaces: [SpaceItem], fixtures: DemoFixtures? = nil) -> MeetingPlace {
        let venue = spaces.first { $0.id == event.spaceId }
        let point = Gatherings.eventPoint(event, fixtures: fixtures)
        return MeetingPlace(name: event.title, address: nonEmpty(event.address) ?? nonEmpty(venue?.address), city: nonEmpty(venue?.city),
                            latitude: point.latitude, longitude: point.longitude, source: "nearby",
                            spaceId: nonEmpty(venue?.id) ?? nonEmpty(event.spaceId), eventId: nonEmpty(event.id))
    }

    /// A space as the place where people met.
    public static func spacePlace(_ space: SpaceItem, fixtures: DemoFixtures? = nil) -> MeetingPlace {
        let point = Gatherings.point(space, fixtures: fixtures)
        return MeetingPlace(name: space.title, address: nonEmpty(space.address), city: nonEmpty(space.city),
                            latitude: point.latitude, longitude: point.longitude, source: "nearby",
                            spaceId: nonEmpty(space.id))
    }

    // MARK: Default

    /// The default place for a new contact, or nil (the picker then behaves as before).
    public static func defaultPlace(_ input: Input) -> MetDefaultResult? {
        if input.off { return nil }
        let now = input.now, events = input.events, spaces = input.spaces, fixtures = input.fixtures
        // 1. Checked in now (an event check-in belongs to the conference, not a talk).
        if let own = input.ownEvent, own.endsAt > now, let event = events.first(where: { $0.id == own.eventId }) {
            return MetDefaultResult(place: eventPlace(Checkins.target(event, in: events), spaces: spaces, fixtures: fixtures), reason: .checkin)
        }
        if let own = input.ownSpace, own.until > now, let space = spaces.first(where: { $0.id == own.spaceId }) {
            return MetDefaultResult(place: spacePlace(space, fixtures: fixtures), reason: .checkin)
        }
        // 2. Joined or Interested, on now (the check-in window: 15 minutes before the start to the end).
        if let joined = Checkins.offered(events, now: now).first {
            return MetDefaultResult(place: eventPlace(joined, spaces: spaces, fixtures: fixtures), reason: .joined)
        }
        // 3. Named by the scanned code.
        if let hint = input.hint {
            switch hint.kind {
            case .event:
                if let event = events.first(where: { $0.id == hint.id }) {
                    return MetDefaultResult(place: eventPlace(Checkins.target(event, in: events), spaces: spaces, fixtures: fixtures), reason: .code)
                }
            case .space:
                if let space = spaces.first(where: { $0.id == hint.id }) {
                    return MetDefaultResult(place: spacePlace(space, fixtures: fixtures), reason: .code)
                }
            }
        }
        // 4. Near a saved space.
        if let near = Checkins.nearSavedSpace(spaces, at: input.position, muted: []) {
            return MetDefaultResult(place: spacePlace(near, fixtures: fixtures), reason: .near)
        }
        return nil
    }

    // MARK: Connection code hint

    private static var hintId: Regex<Substring> { /[a-zA-Z0-9_.-]{1,128}/ }

    /// `e.<id>` / `s.<id>` in the code's URL fragment (never sent to the server).
    public static func encodeHint(_ hint: MetHint?) -> String? {
        guard let hint, hint.id.wholeMatch(of: hintId) != nil else { return nil }
        return (hint.kind == .event ? "e." : "s.") + hint.id // i18n-ignore: URL
    }

    public static func parseHint(_ value: String?) -> MetHint? {
        guard let value, value.count > 2, value.dropFirst().first == "." else { return nil }
        let kind: MetHint.Kind
        switch value.first {
        case "e": kind = .event
        case "s": kind = .space
        default: return nil
        }
        let id = String(value.dropFirst(2))
        guard id.wholeMatch(of: hintId) != nil else { return nil }
        return MetHint(kind: kind, id: id)
    }

    /// What a code may name for the person who shows it: where they are checked in, else the event
    /// they joined that is on now. Only public events and spaces: the id is read by whoever scans.
    public static func hintForOwnCode(_ input: Input) -> MetHint? {
        var input = input
        input.position = nil
        input.hint = nil
        guard let found = defaultPlace(input) else { return nil }
        return publicHint(found.place, events: input.events, spaces: input.spaces)
    }

    /// The public event or space a place is, or nil: anything else never goes into a code.
    public static func publicHint(_ place: MeetingPlace, events: [EventItem], spaces: [SpaceItem]) -> MetHint? {
        if let eventId = nonEmpty(place.eventId) {
            guard let event = events.first(where: { $0.id == eventId }),
                  event.audience == nil || event.audience == .everyone else { return nil }
            return MetHint(kind: .event, id: event.id)
        }
        guard let spaceId = nonEmpty(place.spaceId), let space = spaces.first(where: { $0.id == spaceId }) else { return nil }
        return MetHint(kind: .space, id: space.id)
    }

    // MARK: Your own choice

    /// What you chose on the code screen: a place, or nil for "no place" (removed).
    public struct OwnPick: Codable, Equatable, Sendable {
        public var place: MeetingPlace?
        public var since: Date
        public var until: Date
        /// The check-in it was chosen with (`checkinKey`).
        public var checkin: String

        public init(place: MeetingPlace?, since: Date, until: Date, checkin: String) {
            self.place = place; self.since = since; self.until = until; self.checkin = checkin
        }

        /// Server and device clocks may differ a little.
        private static let clockSlack: TimeInterval = 60

        /// The chosen place for someone who connected at `date`, also when this device only hears of it later.
        public func place(forConnectionAt date: Date) -> MeetingPlace? {
            date >= since.addingTimeInterval(-Self.clockSlack) && date < until.addingTimeInterval(Self.clockSlack) ? place : nil
        }

        /// Whether the choice counts now.
        public func counts(at now: Date, checkin current: String) -> Bool { now >= since && now < until && checkin == current }
    }

    /// Which check-in counts now; a choice ends when this changes.
    public static func checkinKey(_ input: Input) -> String {
        if let event = input.ownEvent, event.endsAt > input.now { return "e." + event.eventId } // i18n-ignore: stored key
        if let space = input.ownSpace, space.until > input.now { return "s." + space.spaceId } // i18n-ignore: stored key
        return ""
    }

    /// The end of the evening: the next 4 in the morning, so a choice made before midnight lasts the night.
    public static func endOfEvening(_ now: Date, calendar: Calendar = .current) -> Date {
        calendar.nextDate(after: now, matching: DateComponents(hour: 4, minute: 0, second: 0), matchingPolicy: .nextTime)
            ?? now.addingTimeInterval(12 * 3_600)
    }

    // MARK: Linking

    /// The space a map place clearly is (same name within 30 m), if SocialHub lists it.
    public static func matchingSpace(_ place: MeetingPlace, spaces: [SpaceItem], fixtures: DemoFixtures? = nil) -> SpaceItem? {
        spaces.first { PrivateProfile.samePlace(place, spacePlace($0, fixtures: fixtures)) }
    }

    /// The place with its SocialHub link: kept when it has one, else linked to the space it clearly is
    /// (the same place by name and coordinates). Anything else stays as it is.
    public static func link(_ place: MeetingPlace, spaces: [SpaceItem], fixtures: DemoFixtures? = nil) -> MeetingPlace {
        if nonEmpty(place.spaceId) != nil || nonEmpty(place.eventId) != nil { return place }
        guard let space = matchingSpace(place, spaces: spaces, fixtures: fixtures) else { return place }
        var linked = place
        linked.spaceId = space.id
        return linked
    }

    /// Where "Met at X" leads: the event, else the space, if this device lists it.
    public static func target(_ place: MeetingPlace?, events: [EventItem], spaces: [SpaceItem], fixtures: DemoFixtures? = nil) -> MetTarget? {
        guard let place else { return nil }
        if let eventId = nonEmpty(place.eventId), events.contains(where: { $0.id == eventId }) {
            return MetTarget(kind: .event, id: eventId)
        }
        let linked = link(place, spaces: spaces, fixtures: fixtures)
        if let spaceId = nonEmpty(linked.spaceId), spaces.contains(where: { $0.id == spaceId }) {
            return MetTarget(kind: .space, id: spaceId)
        }
        return nil
    }

    // MARK: Picker ranking

    /// Lower case, without accents, everything but letters and digits as single spaces.
    static func fold(_ text: String) -> String {
        let stripped = String(String.UnicodeScalarView(text.decomposedStringWithCanonicalMapping.unicodeScalars
            .filter { !(0x300...0x36F).contains($0.value) })).lowercased()
        let mapped = String(String.UnicodeScalarView(stripped.unicodeScalars.map { scalar -> Unicode.Scalar in
            CharacterSet.letters.contains(scalar) || CharacterSet.decimalDigits.contains(scalar) ? scalar : " "
        }))
        return mapped.split(separator: " ").joined(separator: " ")
    }

    static func isOn(_ event: EventItem, now: Date) -> Bool {
        guard let start = PrivateProfile.instant(event.startsAt) else { return false }
        let end = PrivateProfile.instant(event.endsAt) ?? start.addingTimeInterval(3 * 3600)
        return now >= start && now <= end
    }

    /// 0 exact name · 1 name starts with the text · 2 every word in the name · 3 words in venue/address; nil: no match.
    static func matchRank(_ query: String, place: MeetingPlace, venue: String) -> Int? {
        let tokens = fold(query).split(separator: " ").map(String.init)
        if tokens.isEmpty { return 0 }
        let title = fold(place.name)
        let rest = fold([place.address, place.city, venue].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " "))
        guard tokens.allSatisfy({ title.contains($0) || rest.contains($0) }) else { return nil }
        let phrase = tokens.joined(separator: " ")
        if title == phrase { return 0 }
        if title.hasPrefix(phrase) { return 1 }
        return tokens.allSatisfy { title.contains($0) } ? 2 : 3
    }

    /// SocialHub's own events and spaces for the picker, best first. With a search text: those whose
    /// name, venue or address contain every word (exact name, then prefix, then the rest; then events
    /// that are on, spaces, other events; nearer first). Without: those near the position (events that
    /// are on or about to be, and spaces). The map's results come below them (`dropMapDuplicates`).
    public static func rankEntries(query: String, position: GeoPoint? = nil, now: Date, events: [EventItem], spaces: [SpaceItem],
                                   limit: Int = MetDefault.maxEntries, fixtures: DemoFixtures? = nil) -> [MetEntry] {
        let searching = !fold(query).isEmpty
        var out: [(entry: MetEntry, match: Int, index: Int)] = []
        func add(_ entry: MetEntry, venue: String) {
            if searching {
                if let match = matchRank(query, place: entry.place, venue: venue) { out.append((entry, match, out.count)) }
            } else if entry.label != nil, let distance = entry.distance, distance <= nearbyEntryMetres {
                out.append((entry, 0, out.count))
            }
        }
        for event in events where event.cancelled != true && event.parentEventId == nil {
            let place = eventPlace(event, spaces: spaces, fixtures: fixtures)
            let distance = position.flatMap { here in place.point.map { Geo.distanceMetres(here, $0) } }
            let label = PrivateProfile.gatheringLabel(.event(startsAt: event.startsAt, endsAt: event.endsAt), now: now)
            let tier = isOn(event, now: now) ? 0 : label != nil ? 2 : 3
            add(MetEntry(place: place, kind: .event, label: label, distance: distance, tier: tier), venue: event.venue)
        }
        for space in spaces {
            let place = spacePlace(space, fixtures: fixtures)
            let distance = position.flatMap { here in place.point.map { Geo.distanceMetres(here, $0) } }
            let label = PrivateProfile.gatheringLabel(.space(kind: space.category.isEmpty ? nil : space.category), now: now)
            add(MetEntry(place: place, kind: .space, label: label, distance: distance, tier: 1), venue: "")
        }
        out.sort { a, b in
            if a.match != b.match { return a.match < b.match }
            if a.entry.tier != b.entry.tier { return a.entry.tier < b.entry.tier }
            let left = a.entry.distance ?? .infinity, right = b.entry.distance ?? .infinity
            if left != right { return left < right }
            let order = a.entry.place.name.localizedCompare(b.entry.place.name)
            return order != .orderedSame ? order == .orderedAscending : a.index < b.index
        }
        return out.prefix(limit).map(\.entry)
    }

    /// Map places below SocialHub's: drop the one that is a listed space (a space is often on the map
    /// under its own name). An event at a venue keeps the venue as its own map place.
    public static func dropMapDuplicates(_ found: [MeetingPlace], entries: [MetEntry]) -> [MeetingPlace] {
        found.filter { place in
            !entries.contains { $0.kind == .space && PrivateProfile.samePlace(place, $0.place) }
        }
    }
}
