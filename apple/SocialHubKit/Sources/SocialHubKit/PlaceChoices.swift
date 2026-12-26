// The one place picker for posts, chats, projects and events (docs/specs/place-picker.md).
//
// It lists what this device already holds, in sections like the "@" list: what is here now (the
// event that is on at your position, then the space you are in), Events, Spaces, "Only the city",
// and Other places (map search results) last. Nothing is preselected: one tap chooses. Your
// position is used only after permission and compared here, on the device; without it, events you
// joined that are on now come first.
//
// Web counterpart: frontend/src/lib/place-choices.ts (same order and rules).
import Foundation

/// What the picker hands back. Events and spaces also carry their place when it is known.
public enum PlaceChoice: Hashable, Sendable {
    case event(ChatMention, place: MeetingPlace?, isPublic: Bool)
    case space(ChatMention, place: MeetingPlace?, isPublic: Bool)
    case place(MeetingPlace)
    case city(MeetingPlace)
    /// Only the country, by name (posts).
    case country(MeetingPlace)

    /// The linked event or space, if the choice is one.
    public var mention: ChatMention? {
        switch self {
        case .event(let mention, _, _), .space(let mention, _, _): mention
        case .place, .city, .country: nil
        }
    }

    /// The place to store on the post (events and spaces: their venue, when known).
    public var place: MeetingPlace? {
        switch self {
        case .event(_, let place, _), .space(_, let place, _): place
        case .place(let place), .city(let place), .country(let place): place
        }
    }
}

/// `text` (use the typed words as they are, "my kitchen") is opt-in: projects ask for it.
public enum PlaceChoiceKind: String, CaseIterable, Hashable, Sendable {
    case event, space, place, city, map, text
    /// What the picker offers unless the caller says otherwise.
    public static let standard: Set<PlaceChoiceKind> = [.event, .space, .place, .city, .map]
}

/// What a post carries from the picker (`place_ref`), the input of the core's Buffer text. The
/// link is never sent by the client: the core builds it from kind and id when `isPublic` is true.
public struct PostPlaceRef: Codable, Hashable, Sendable {
    public var kind: String
    public var id: String?
    public var name: String
    public var city: String?
    public var isPublic: Bool

    enum CodingKeys: String, CodingKey { case kind, id, name, city, isPublic = "public" }

    public init(kind: String, id: String? = nil, name: String, city: String? = nil, isPublic: Bool) {
        self.kind = kind; self.id = id; self.name = name; self.city = city; self.isPublic = isPublic
    }

    public var wire: JSONValue {
        var value: [String: JSONValue] = ["kind": .string(kind), "name": .string(name), "public": .bool(isPublic)]
        if let id { value["id"] = .string(id) }
        if let city { value["city"] = .string(city) }
        return .object(value)
    }
}

public struct PlaceRow: Hashable, Identifiable, Sendable {
    public enum Icon: String, Hashable, Sendable { case event, space, city, country, place }
    public var key: String
    public var choice: PlaceChoice
    public var name: String
    public var detail: String
    /// Going, Interested, Saved, Been there, Yours.
    public var badge: String?
    /// An event that is on now.
    public var live: Bool
    public var icon: Icon
    /// The item's picture (events and spaces), else the icon on a tile.
    public var image: String?
    public var id: String { key }

    /// What VoiceOver reads for the row: name, detail and badges.
    public var accessibilityLabel: String {
        [name, detail, live ? L10n.Places.pickerLive : nil, badge].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

public struct PlaceSections: Hashable, Sendable {
    public var here: [PlaceRow] = []
    public var events: [PlaceRow] = []
    public var spaces: [PlaceRow] = []
    public var city: PlaceRow?
    /// "Country · Germany", right after the city: only for posts, where it reveals the least.
    public var country: PlaceRow?
    public var places: [PlaceRow] = []
    /// The typed words as they are, always last.
    public var text: PlaceRow?

    /// The rows in the order they are shown (return picks the first; tests).
    public var rows: [PlaceRow] {
        let only = [city, country].compactMap { $0 }
        return here + events + spaces + only + places + [text].compactMap { $0 }
    }
}

/// A map or search place offered under "Other places": the picker shows it as given.
public struct OtherPlace: Hashable, Identifiable, Sendable {
    public var id: String
    public var place: MeetingPlace
    public var kind: String?
    public var distance: Double?
    public init(id: String, place: MeetingPlace, kind: String? = nil, distance: Double? = nil) {
        self.id = id; self.place = place; self.kind = kind; self.distance = distance
    }
}

public enum PlaceChoices {
    /// Rows per section before anything is typed, and after.
    public static let rowsIdle = 3
    public static let rowsTyped = 6
    /// You are "in" a space within this distance.
    public static let inSpace = 120.0
    /// An event that starts within this time counts as "soon".
    public static let soon: TimeInterval = 12 * 60 * 60

    /// 0 = name starts with it, 1 = a word starts with it, 2 = the name contains it, 3 = another field does.
    public static func nameMatch(_ query: String, _ name: String, _ others: [String?] = []) -> Int? {
        ChatMentions.matchRank(query, name: name, others: others)
    }

    static func times(_ event: EventItem) -> (start: Date, end: Date)? {
        guard let start = ChatMentions.date(event.startsAt) else { return nil }
        let end = ChatMentions.date(event.endsAt).flatMap { $0 < start ? nil : $0 } ?? start.addingTimeInterval(PrivateProfile.assumedEventDuration)
        return (start, end)
    }

    /// 0 on now, 1 soon (within 12 h), 2 later, 3 ended, 4 no readable time. (`live` only says the
    /// item came from the live core, not that it is on now.)
    public static func phase(_ event: EventItem, now: Date) -> Int {
        guard let times = times(event) else { return 4 }
        if times.start <= now && now < times.end { return 0 }
        if now >= times.end { return 3 }
        return times.start.timeIntervalSince(now) <= soon ? 1 : 2
    }

    static func mine(_ event: EventItem) -> Bool {
        event.rsvp?.mine == .going || event.rsvp?.mine == .interested || event.going || event.interested || event.own == true
    }

    static func mine(_ space: SpaceItem, meId: String?) -> Bool {
        space.saved || space.own == true || (meId.map { space.visitors.contains($0) } ?? false)
    }

    static func isPublic(_ event: EventItem) -> Bool { event.audience == nil || event.audience == .everyone }

    static func badge(_ event: EventItem) -> String? {
        let status = event.rsvp?.mine ?? (event.going ? .going : event.interested ? .interested : nil)
        if status == .going { return L10n.Places.pickerGoing }
        if status == .interested { return L10n.Places.pickerInterested }
        return event.own == true ? L10n.Places.pickerYours : nil
    }

    /// Only real coordinates: a guessed position must never put you "in" a space.
    static func point(_ latitude: Double?, _ longitude: Double?) -> GeoPoint? {
        guard let latitude, let longitude else { return nil }
        return GeoPoint(latitude: latitude, longitude: longitude)
    }

    static func eventRow(_ event: EventItem, live: Bool, now: Date) -> PlaceRow {
        let mention = ChatMentions.mention(event, now: now)
        let at = point(event.latitude, event.longitude)
        let place: MeetingPlace? = event.addressHidden == true ? nil
            : MeetingPlace(name: event.venue.isEmpty ? event.title : event.venue, address: event.address.isEmpty ? nil : event.address,
                           latitude: at?.latitude, longitude: at?.longitude, source: "search", eventId: event.id)
        let fallback = [event.date, event.time.components(separatedBy: "–").first ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
        let when = live ? L10n.Places.pickerOnNow : ChatMentions.dateLabel(mention.startsAt, fallback: fallback)
        return PlaceRow(key: "e:\(event.id)", choice: .event(mention, place: place, isPublic: isPublic(event)),
                        name: mention.name, detail: [when, event.venue].filter { !$0.isEmpty }.joined(separator: " · "),
                        badge: badge(event), live: live, icon: .event, image: event.image.isEmpty ? nil : event.image)
    }

    static func spaceRow(_ space: SpaceItem, meId: String?, inside: Bool) -> PlaceRow {
        let mention = ChatMentions.mention(space)
        let at = point(space.latitude, space.longitude)
        let been = meId.map { space.visitors.contains($0) } ?? false
        let place = MeetingPlace(name: space.title, address: space.address.isEmpty ? nil : space.address, city: space.city,
                                 latitude: at?.latitude, longitude: at?.longitude, source: "search", spaceId: space.id)
        return PlaceRow(key: "s:\(space.id)", choice: .space(mention, place: place, isPublic: true), name: mention.name,
                        detail: [inside ? L10n.Places.pickerYoureHere : space.category, mention.area ?? ""].filter { !$0.isEmpty }.joined(separator: " · "),
                        badge: space.saved ? L10n.Places.pickerSaved : been ? L10n.Places.pickerBeenThere : nil,
                        live: false, icon: .space, image: space.image.isEmpty ? nil : space.image)
    }

    /// The picker's rows for a query. Order (owner, 23 Dec 2026):
    /// 1. Here now: the event on now at your position (yours first), then the space you are in.
    ///    Without your position: events you joined that are on now.
    /// 2. Events: on now (yours, then the others), then soon, then later; within each, yours first,
    ///    then by name match, distance and start. Ended events only when searched for, last.
    /// 3. Spaces: yours (saved, been there), then by name match and distance.
    /// 4. "Only the city", then only the country (posts), then Other places (map search). A space
    ///    that is also on the map is listed once, as the space.
    /// 5. With `.text` allowed: the typed words as they are, always last.
    public static func sections(_ query: String, events: [EventItem], spaces: [SpaceItem], places: [OtherPlace] = [],
                                city: MeetingPlace? = nil, country: String? = nil, here: GeoPoint? = nil, now: Date = Date(),
                                allow: Set<PlaceChoiceKind> = PlaceChoiceKind.standard, meId: String? = nil,
                                limit: Int? = nil) -> PlaceSections {
        let typed = !query.trimmingCharacters(in: .whitespaces).isEmpty
        let limit = limit ?? (typed ? rowsTyped : rowsIdle)
        func distance(_ latitude: Double?, _ longitude: Double?) -> Double {
            guard let here, let at = point(latitude, longitude) else { return .greatestFiniteMagnitude }
            return PrivateProfile.metres(here, at)
        }
        var out = PlaceSections()
        var taken = Set<String>()

        struct RankedEvent { var event: EventItem; var phase: Int; var mine: Bool; var match: Int; var distance: Double; var start: Double }
        var rankedEvents: [RankedEvent] = []
        if allow.contains(.event) {
            var seen = Set<String>()
            for event in events where event.cancelled != true && !event.title.trimmingCharacters(in: .whitespaces).isEmpty && !seen.contains(event.id) {
                seen.insert(event.id)
                guard let match = nameMatch(query, event.title, [event.venue, event.category, event.address]) else { continue }
                let eventPhase = Self.phase(event, now: now)
                if eventPhase == 3 && !typed { continue }
                rankedEvents.append(RankedEvent(event: event, phase: eventPhase, mine: Self.mine(event), match: match,
                                                distance: distance(event.latitude, event.longitude),
                                                start: times(event)?.start.timeIntervalSince1970 ?? .greatestFiniteMagnitude))
            }
            // Here now: on now at your position; without it, the ones you joined.
            let onNow = rankedEvents.filter { $0.phase == 0 && (here != nil ? $0.distance <= PrivateProfile.gatheringRadius : $0.mine) }
                .sorted { a, b in
                    if a.mine != b.mine { return a.mine }
                    if a.distance != b.distance { return a.distance < b.distance }
                    return a.match < b.match
                }
            for entry in onNow {
                out.here.append(eventRow(entry.event, live: true, now: now))
                taken.insert(entry.event.id)
            }
        }

        struct RankedSpace { var space: SpaceItem; var mine: Bool; var match: Int; var distance: Double }
        var rankedSpaces: [RankedSpace] = []
        if allow.contains(.space) {
            var seen = Set<String>()
            for space in spaces where !space.title.trimmingCharacters(in: .whitespaces).isEmpty && !seen.contains(space.id) {
                seen.insert(space.id)
                guard let match = nameMatch(query, space.title, [space.category, space.address, space.city]) else { continue }
                rankedSpaces.append(RankedSpace(space: space, mine: Self.mine(space, meId: meId), match: match,
                                                distance: distance(space.latitude, space.longitude)))
            }
            if here != nil, let inside = rankedSpaces.filter({ $0.distance <= inSpace }).min(by: { $0.distance < $1.distance }) {
                out.here.append(spaceRow(inside.space, meId: meId, inside: true))
                taken.insert(inside.space.id)
            }
        }

        out.events = rankedEvents.filter { !taken.contains($0.event.id) }
            .sorted { a, b in
                if min(a.phase, 3) != min(b.phase, 3) { return min(a.phase, 3) < min(b.phase, 3) }
                if a.mine != b.mine { return a.mine }
                if a.match != b.match { return a.match < b.match }
                if a.distance != b.distance { return a.distance < b.distance }
                if a.start != b.start { return a.start < b.start }
                return a.event.title.localizedCompare(b.event.title) == .orderedAscending
            }
            .prefix(limit).map { eventRow($0.event, live: $0.phase == 0, now: now) }
        out.spaces = rankedSpaces.filter { !taken.contains($0.space.id) }
            .sorted { a, b in
                if a.mine != b.mine { return a.mine }
                if a.match != b.match { return a.match < b.match }
                if a.distance != b.distance { return a.distance < b.distance }
                return a.space.title.localizedCompare(b.space.title) == .orderedAscending
            }
            .prefix(limit).map { spaceRow($0.space, meId: meId, inside: false) }

        if allow.contains(.city), let city, let name = city.city ?? (city.name.isEmpty ? nil : city.name),
           nameMatch(query, name, [city.country]) != nil {
            var place = city
            place.name = name
            out.city = PlaceRow(key: "city", choice: .city(place), name: L10n.Places.pickerOnlyCity(city: name),
                                detail: L10n.Places.pickerOnlyCityDetail, live: false, icon: .city)
        }

        if let country, !country.isEmpty, nameMatch(query, country) != nil {
            out.country = PlaceRow(key: "country", choice: .country(MeetingPlace(name: country, country: country, source: "typed")),
                                   name: L10n.Composer.countryNamed(country: country), detail: "", live: false, icon: .country)
        }

        let others = mergeSpaces(into: &out, places: places)
        if allow.contains(.place) {
            out.places = others.filter { nameMatch(query, $0.place.name, [$0.kind, $0.place.address, $0.place.city]) != nil }
                .prefix(limit).map { other in
                    PlaceRow(key: "p:\(other.id)", choice: .place(other.place), name: other.place.name,
                             detail: [other.kind, other.distance.map(distanceLabel) ?? other.place.address ?? other.place.city]
                                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "),
                             live: false, icon: .place)
                }
        }
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if allow.contains(.text), !words.isEmpty {
            out.text = PlaceRow(key: "text", choice: .place(MeetingPlace(name: words, source: "typed")),
                                name: L10n.Places.pickerUseText(text: words), detail: "", live: false, icon: .place)
        }
        if !typed { out.here = Array(out.here.prefix(3)) }
        return out
    }

    /// A space is often on the map under its own name too: it is listed once, as the space, with
    /// the map's address and city where the space has none. Returns the places left.
    static func mergeSpaces(into out: inout PlaceSections, places: [OtherPlace]) -> [OtherPlace] {
        var others = places
        func merge(_ row: inout PlaceRow) {
            guard case .space(let mention, let place?, let isPublic) = row.choice else { return }
            let merged = PrivateProfile.mergeGatheringVenue(place, into: others.map(\.place))
            guard let duplicate = merged.duplicate else { return }
            row.choice = .space(mention, place: merged.place, isPublic: isPublic)
            others.remove(at: duplicate)
        }
        for index in out.here.indices { merge(&out.here[index]) }
        for index in out.spaces.indices { merge(&out.spaces[index]) }
        return others
    }

    /// "85 m" (rounded to 5 m, at least 5) or "1.2 km".
    public static func distanceLabel(_ metres: Double) -> String {
        if metres < 1000 { return L10n.Places.pickerMetres(count: String(max(5, Int((metres / 5).rounded()) * 5))) }
        return L10n.Places.pickerKilometres(distance: String(format: "%.1f", metres / 1000)) // i18n-ignore: number format
    }

    /// What a post stores for the core's Buffer text (`place_ref`).
    public static func ref(_ choice: PlaceChoice) -> PostPlaceRef {
        switch choice {
        case .event(let mention, let place, let isPublic):
            PostPlaceRef(kind: "event", id: mention.id, name: mention.name, city: place?.city ?? mention.area, isPublic: isPublic)
        case .space(let mention, let place, let isPublic):
            PostPlaceRef(kind: "space", id: mention.id, name: mention.name, city: place?.city ?? mention.area, isPublic: isPublic)
        case .city(let place):
            PostPlaceRef(kind: "city", name: place.city ?? place.name, isPublic: false)
        case .country(let place):
            PostPlaceRef(kind: "place", name: place.name, isPublic: false)
        case .place(let place):
            PostPlaceRef(kind: "place", name: place.name, city: place.city, isPublic: false)
        }
    }

    /// The card under the post text: name, what it is and its icon.
    public static func card(_ choice: PlaceChoice) -> (name: String, detail: String, icon: PlaceRow.Icon) {
        switch choice {
        case .event(let mention, _, _):
            (mention.name, [L10n.Places.pickerEvent, mention.area ?? ""].filter { !$0.isEmpty }.joined(separator: " · "), .event)
        case .space(let mention, _, _):
            (mention.name, [L10n.Places.pickerSpace, mention.area ?? ""].filter { !$0.isEmpty }.joined(separator: " · "), .space)
        case .city(let place):
            (place.city ?? place.name, L10n.Places.pickerCityOnly, .city)
        case .country(let place):
            (place.name, "", .country)
        case .place(let place):
            (place.name, [place.address, place.city].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "), .place)
        }
    }
}
