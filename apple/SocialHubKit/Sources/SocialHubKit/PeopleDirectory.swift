// Who the People section shows and in which groups, ported from the web demo: the widening
// circles of CircleOrder.swift (close friends nearby … everyone you haven't met, one section
// per city), saved contacts as one card per city, the filters (relationship, interests,
// search), the sort, and the map pins (only real home addresses: your own contacts' and close
// friends' shared ones). Interests: the filter and its options use what each person shows you
// (private ones only for people you've met); inside each circle section people with more
// interests in common come first (Interests.swift, on this device only).
//
// Web counterparts: frontend/src/lib/circles.ts, frontend/src/lib/circle-order.ts,
// frontend/src/lib/contact-cards.ts (contactCards), frontend/src/lib/private-messengers.ts (isProfileLink),
// frontend/src/lib/people-map.ts, frontend/src/lib/pages/PeoplePage.tsx (filtering/grouping),
// frontend/src/lib/demo.ts (contactDisplayName), frontend/src/lib/interests.ts
import Foundation

/// Relationship filter of the People filter panel (web `CircleFilter`).
public enum CircleFilter: String, Codable, Sendable, CaseIterable {
    case all, connections, close, met, following, discover

    /// Labels of the "Connections" tabs, in web order.
    public var label: String {
        switch self {
        case .all: L10n.People.filterNearby
        case .close: L10n.People.filterClose
        case .connections: L10n.People.filterConnections
        case .met: L10n.People.filterConnected
        case .following: L10n.People.filterFollowing
        case .discover: L10n.People.filterDiscover
        }
    }
}

/// One People card. A saved contact can have one card per city it belongs to, so the id
/// includes the card's city.
public struct PeopleEntry: Identifiable, Sendable {
    public var person: Person
    public init(person: Person) { self.person = person }
    public var id: String { "\(person.id)|\(person.currentCity ?? "")" }
}

/// A round photo pin on the People map (web `MapPin`): a home address (house badge) or where
/// you met (handshake badge; docs/specs/people-map.md).
public struct PeopleMapPin: Identifiable, Hashable, Sendable {
    public enum Source: String, Sendable { case contact, closeFriend = "close-friend", met, city }
    public enum Badge: String, Sendable { case home, met, current }
    /// Unique per pin: a person's where-we-met pin is `<id>#met`.
    public var id: String
    /// The person or contact the pin opens.
    public var personId: String
    public var name: String
    public var avatar: String
    public var latitude: Double
    public var longitude: Double
    public var source: Source
    public var place: String
    public var badge: Badge
    /// Where you met: the place's name and date (ISO; may be missing), shown on tap.
    public var metName: String?
    public var metDate: String?
    public var homeBadge: Bool { badge == .home }
    public var metBadge: Bool { badge == .met }
    public var currentBadge: Bool { badge == .current }
    public var point: GeoPoint { GeoPoint(latitude: latitude, longitude: longitude) }

    public init(id: String, personId: String? = nil, name: String, avatar: String, latitude: Double, longitude: Double,
                source: Source, place: String, badge: Badge = .home, metName: String? = nil, metDate: String? = nil) {
        self.id = id; self.personId = personId ?? id; self.name = name; self.avatar = avatar
        self.latitude = latitude; self.longitude = longitude; self.source = source; self.place = place
        self.badge = badge; self.metName = metName; self.metDate = metDate
    }
    /// Older call sites: a home pin.
    public init(id: String, name: String, avatar: String, latitude: Double, longitude: Double,
                source: Source, place: String, homeBadge: Bool) {
        self.init(id: id, name: name, avatar: avatar, latitude: latitude, longitude: longitude, source: source,
                  place: place, badge: homeBadge ? .home : .met)
    }
}

/// Which pin kinds the People map shows (legend toggles, remembered on this device; web `MapLayers`).
public struct PeopleMapLayers: Codable, Hashable, Sendable {
    public var home: Bool
    public var met: Bool
    public var current: Bool
    public init(home: Bool = true, met: Bool = true, current: Bool = true) {
        self.home = home; self.met = met; self.current = current
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        home = try values.decode(Bool.self, forKey: .home)
        met = try values.decode(Bool.self, forKey: .met)
        current = try values.decodeIfPresent(Bool.self, forKey: .current) ?? true
    }
    public static let all = PeopleMapLayers()
    public static let storageKey = "socialhub.peopleMapLayers"
    public func allows(_ pin: PeopleMapPin) -> Bool {
        switch pin.badge {
        case .home: home
        case .met: met
        case .current: current
        }
    }
    /// The kinds present in a set of pins (the legend shows only these).
    public static func kinds(_ pins: [PeopleMapPin]) -> PeopleMapLayers {
        PeopleMapLayers(home: pins.contains { $0.homeBadge }, met: pins.contains { $0.metBadge },
                        current: pins.contains { $0.currentBadge })
    }
    /// Stored value: nil when all are on (nothing to remember).
    public var stored: String? {
        guard !(home && met && current), let data = try? JSONEncoder().encode(self) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }
    public static func load(_ stored: String?) -> PeopleMapLayers {
        guard let stored, let value = try? JSONDecoder().decode(PeopleMapLayers.self, from: Data(stored.utf8)) else { return .all }
        return value
    }
}

public enum PeopleDirectory {
    public static let contactPrefix = "contact:"

    static func normalize(_ value: String?) -> String {
        (value ?? "").trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// First comma part, trimmed, lowercased (contact-cards.ts `normalize`).
    static func cityKey(_ value: String?) -> String {
        guard let value else { return "" }
        let first = value.split(separator: ",", omittingEmptySubsequences: false).first.map(String.init) ?? value
        return first.trimmingCharacters(in: .whitespaces).lowercased()
    }

    static func firstPart(_ value: String) -> String {
        (value.split(separator: ",", omittingEmptySubsequences: false).first.map(String.init) ?? value)
            .trimmingCharacters(in: .whitespaces)
    }

    public struct Context: Sendable {
        public var city: String
        public var country: String
    }

    public static func context(for me: Person) -> Context {
        // Where you are now, else your home city (web `circleContext`), else Berlin.
        let city = PeopleOrder.first(me.currentCity) ?? PeopleOrder.first(me.homeCity) ?? PeopleOrder.first(me.privateHomeCity) ?? ""
        let country = (me.country ?? "").trimmingCharacters(in: .whitespaces)
        return Context(city: city.isEmpty ? "Berlin" : city, country: country.isEmpty ? "Germany" : country)
    }

    // MARK: Circles (circles.ts)

    public static func relationMatches(_ person: Person, _ filter: CircleFilter) -> Bool {
        switch filter {
        case .all, .discover: true
        // Demo filler is never a connection (CircleOrder.relation).
        case .close: CircleOrder.relation(person) == .close
        case .met, .connections: CircleOrder.isMet(person)
        case .following: person.following
        }
    }

    // MARK: Saved contacts (contact-cards.ts)

    public static func displayName(_ contact: SavedContact) -> String {
        let name = contact.name.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty { return name }
        if let first = contact.accounts?.first(where: { $0.handle != nil || $0.phone != nil }), !first.label.isEmpty { return first.label }
        let phone = contact.phone.trimmingCharacters(in: .whitespaces)
        return phone.isEmpty ? L10n.People.unnamedContact : phone
    }

    /// "Ana Lopez" → "AL", "@mesa" → "ME" (placeholder avatar of a contact without photo).
    public static func initials(_ name: String) -> String {
        var clean = name
        if clean.hasPrefix("@") || clean.hasPrefix("+") { clean.removeFirst() }
        let parts = clean.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" }).map(String.init)
        let text: String
        if parts.count > 1, let first = parts.first?.first, let last = parts.last?.first {
            text = String(first) + String(last)
        } else {
            text = String((parts.first ?? "?").prefix(2))
        }
        return text.uppercased()
    }

    /// A saved contact's portrait and background use independent stored photos.
    public static func contactPerson(_ contact: SavedContact) -> Person {
        let name = displayName(contact)
        let city = contact.homeCities?.first.map(firstPart)
        // Where you know them from: a home city, else the city you met in (web contactPerson).
        let met = contact.meetingPlace?.city.map(firstPart)
        let known = city ?? ((met?.isEmpty ?? true) ? nil : met)
        let handle = contact.accounts?.first(where: { $0.handle != nil })?.handle ?? ""
        let tagline = contact.meetingPlace.map { L10n.People.metAt(place: $0.name) } ?? ""
        return Person(id: "\(contactPrefix)\(contact.id)", name: name, handle: handle,
                      location: city ?? contact.meetingPlace?.city ?? "", tagline: tagline, about: "",
                      avatar: ContactBook.photoPath(contact.photoId), cover: ContactBook.photoPath(contact.backgroundId),
                      connected: !ContactBook.importedWithoutMeeting(contact), following: false, mutual: 0, interests: [],
                      currentCity: known, homeCity: city, country: nil, closeFriend: contact.closeFriend == true,
                      privateName: nil, contacts: nil, homeAddress: nil, meetingPlace: nil)
    }

    public static func contactCities(_ contact: SavedContact) -> (home: [String], met: String?) {
        let home = (contact.homeCities ?? []).map(firstPart).filter { !$0.isEmpty }
        let met = contact.meetingPlace?.city.map(firstPart)
        return (home, (met?.isEmpty ?? true) ? nil : met)
    }

    /// Web `contactCards`: one card per city a contact belongs to (home cities, then where you
    /// met; no city: one card without one). Home-city cards first, then met-there, newest first
    /// in each (the circle order keeps this order within a section).
    public static func contactCards(_ contacts: [SavedContact]) -> [Person] {
        var entries: [(person: Person, rank: Int, addedAt: String, order: Int)] = []
        for contact in contacts {
            let found = contactCities(contact)
            var seen = Set<String>()
            var cities: [(String, Int)] = []
            for (city, rank) in found.home.map({ ($0, 0) }) + (found.met.map { [($0, 1)] } ?? []) where seen.insert(cityKey(city)).inserted {
                cities.append((city, rank))
            }
            let person = contactPerson(contact)
            if cities.isEmpty {
                var card = person
                card.currentCity = nil
                entries.append((card, 0, contact.addedAt ?? "", entries.count))
            }
            for (city, rank) in cities {
                var card = person
                card.currentCity = city
                entries.append((card, rank, contact.addedAt ?? "", entries.count))
            }
        }
        return entries.sorted { a, b in
            if a.rank != b.rank { return a.rank < b.rank }
            if a.addedAt != b.addedAt { return a.addedAt > b.addedAt }
            return a.order < b.order
        }.map(\.person)
    }

    /// A profile address reaches you only if its owner allows it: close friends only (the
    /// default) or everyone they've met. Never for people you haven't met (web `sharedProfileAddress`).
    public static func sharedProfileAddress(_ person: Person) -> HomeAddress? {
        guard CircleOrder.isMet(person), let address = person.homeAddress else { return nil }
        return person.homeAddressVisibility == .met || person.closeFriend == true ? address : nil
    }

    /// The shared profile address when it has a map point (web `visibleProfileAddress`).
    public static func visibleProfileAddress(_ person: Person) -> HomeAddress? {
        guard let address = sharedProfileAddress(person), address.latitude != nil, address.longitude != nil else { return nil }
        return address
    }

    /// Where you met someone you've met, with a map point: your linked private record first, else
    /// the profile's place (web `meetingPlaceOf`).
    public static func meetingPlace(of person: Person, contacts: [SavedContact]) -> MeetingPlace? {
        let place: MeetingPlace?
        if person.id.hasPrefix(contactPrefix) {
            let id = String(person.id.dropFirst(contactPrefix.count))
            place = contacts.first(where: { $0.id == id })?.meetingPlace
        } else {
            guard CircleOrder.isMet(person) else { return nil }
            if let record = PrivateMessengers.record(for: person.id, in: contacts), let own = record.meetingPlace {
                place = own
            } else {
                place = person.meetingPlace
            }
        }
        guard let place, place.latitude != nil, place.longitude != nil else { return nil }
        return place
    }

    public static func mapPins(_ people: [Person], contacts: [SavedContact], layers: PeopleMapLayers = .all,
                               cityPoint: (String) -> GeoPoint? = { _ in nil }) -> [PeopleMapPin] {
        var pins: [PeopleMapPin] = []
        var seen = Set<String>()
        for person in people where !seen.contains(person.id) {
            seen.insert(person.id)
            let isContact = person.id.hasPrefix(contactPrefix)
            let address = isContact
                ? contacts.first(where: { $0.id == String(person.id.dropFirst(contactPrefix.count)) })?.homeAddress
                : visibleProfileAddress(person)
            if layers.home, let address, let latitude = address.latitude, let longitude = address.longitude {
                pins.append(PeopleMapPin(id: person.id, name: person.name, avatar: person.avatar, latitude: latitude,
                                         longitude: longitude, source: isContact ? .contact : .closeFriend,
                                         place: address.street ?? address.label, badge: .home))
            }
            // A saved contact's grouping city can come from their home or meeting place.
            if layers.current, !isContact, CircleOrder.isMet(person),
               let city = CircleOrder.city(of: person), let point = cityPoint(city) {
                pins.append(PeopleMapPin(id: "\(person.id)#current", personId: person.id, name: person.name,
                                         avatar: person.avatar, latitude: point.latitude, longitude: point.longitude,
                                         source: .city, place: city, badge: .current))
            }
            if layers.met, let met = meetingPlace(of: person, contacts: contacts),
               let latitude = met.latitude, let longitude = met.longitude {
                let name = met.name.trimmingCharacters(in: .whitespaces).isEmpty
                    ? (met.city ?? "").trimmingCharacters(in: .whitespaces) : met.name.trimmingCharacters(in: .whitespaces)
                pins.append(PeopleMapPin(id: "\(person.id)#met", personId: person.id, name: person.name, avatar: person.avatar,
                                         latitude: latitude, longitude: longitude, source: .met, place: name,
                                         badge: .met, metName: name, metDate: met.date))
            }
        }
        return pins
    }

    /// Pins to fit on first view: those around the current city, else all of them.
    public static func initialPins(_ pins: [PeopleMapPin], center: GeoPoint?, radiusMetres: Double = 80_000) -> [PeopleMapPin] {
        guard let center else { return pins }
        let near = pins.filter { Geo.distanceMetres(center, $0.point) <= radiusMetres }
        return near.isEmpty ? pins : near
    }

    public static func meetingKind(_ person: Person, contacts: [SavedContact]) -> PeopleMeeting? {
        let record = person.id.hasPrefix(contactPrefix)
            ? contacts.first { contactPrefix + $0.id == person.id }
            : PrivateMessengers.record(for: person.id, in: contacts)
        let place = record?.meetingPlace ?? person.meetingPlace
        if normalize(place?.name) == "online" { return .online }
        if let kind = person.meetingKind { return kind }
        return !DemoFiller.isDemoFiller(person) && (person.connected || place != nil) ? .inPerson : nil
    }

    // MARK: The whole page (PeoplePage.tsx)

    public struct Query: Sendable {
        public var filter: CircleFilter = .all
        public var interests: [String] = []
        public var search: String = ""
        public var sort: ListSort = .nearby
        public var filters = PeopleFilters()
        public init(filter: CircleFilter = .all, interests: [String] = [], search: String = "", sort: ListSort = .nearby, filters: PeopleFilters = .init()) {
            self.filter = filter; self.interests = interests; self.search = search; self.sort = sort; self.filters = filters
        }
    }

    public struct Result {
        public var groups: [ListGroup<PeopleEntry>]
        public var pins: [PeopleMapPin]
        /// Every interest the available people show you, yours first, then A–Z (filter chips).
        public var interests: [String]
        /// The filler is held back until the directory's last page: show a loading row at the end.
        public var fillerPending: Bool = false
        /// The new people this visit mixed in (kept for the visit; PeopleDiscovery).
        public var discoveryMix: [String] = []
        /// The new people the list shows first, to count as seen once per visit.
        public var shownNewPeople: [String] = []
    }

    static func matchesSearch(_ search: String, person: Person, met: Bool, includeInterests: Bool) -> Bool {
        let place = person.homeCity ?? person.location
        let current = person.connected ? (person.currentCity ?? "") : ""
        let interests = includeInterests ? Interests.keys(of: person, met: met).map(Interests.label).joined(separator: " ") : ""
        return SearchText.matches(search, person.name, person.tagline, place, current, person.country, interests)
    }

    /// The People list (web PeoplePage): saved contacts as cards, the guest's live connections
    /// (`connections`, guest preview and live only) and everyone available, in the widening
    /// circles of `CircleOrder` (Nearby first), A–Z, or one search / Discover section.
    public static func build(available: [Person], contacts: [SavedContact], me: Person, query: Query, seed: String,
                             grouper: ListGrouper, guestPreview: Bool = false, connections: [Person] = [],
                             publicProfiles: [Person] = [], publicDistances: [String: Int] = [:],
                             fillerLast: Bool = false, fillerReady: Bool = true,
                             events: [EventItem] = [], spaces: [SpaceItem] = [], conversations: [Conversation] = [],
                             discovery: PeopleDiscovery.Visit? = nil) -> Result {
        let search = query.search.trimmingCharacters(in: .whitespacesAndNewlines)
        // Your interests (public and private), compared with others' on this device only.
        let mine = Interests.ownMatchKeys(me)
        // Guest preview and live accounts (`fillerLast`, web FILLER_MIXED): the demo filler follows
        // the real people in its own trailing groups and shows under Nearby and Discover only
        // (web PeoplePage `fillerMatches`).
        let fillerOf: (Person) -> Bool = { (guestPreview || fillerLast) && DemoFiller.isDemoFiller($0) }
        let ownProfile = PeopleFilterProfile.allowed(me, met: true)
        let active = query.filters.enabled(for: ownProfile, grouper: grouper)
        let sharedEvents = Set(events.flatMap { event in
            if event.live == true {
                return event.going ? event.rsvp?.connectionsGoing.map(\.id) ?? [] : []
            }
            return event.going ? event.attendees : []
        })
        let sharedCommunities = Set(spaces.filter(\.saved).flatMap(\.visitors)
                                    + conversations.filter { $0.community != nil }.flatMap(\.personIds))
        let onlineContacts = Set(conversations.compactMap { chat -> String? in
            guard chat.group == nil, chat.personIds.count == 1, let peer = chat.personIds.first else { return nil }
            let authors = Set(chat.messages.filter { $0.system == nil }.map(\.authorId))
            return authors.contains(me.id) && authors.contains(peer) ? peer : nil
        })
        func matchesProfile(_ person: Person) -> Bool {
            let meeting = meetingKind(person, contacts: contacts) ?? (onlineContacts.contains(person.id) ? .online : nil)
            let profile = PeopleFilterProfile.allowed(person, met: person.connected && meeting == .inPerson)
            return active.matches(profile: profile, own: ownProfile, grouper: grouper, meeting: meeting,
                                  sharedEvent: sharedEvents.contains(person.id), sharedCommunity: sharedCommunities.contains(person.id))
        }
        func maySeePrivate(_ person: Person) -> Bool {
            person.connected && meetingKind(person, contacts: contacts) == .inPerson
        }
        func interestsMatch(_ person: Person) -> Bool {
            let met = maySeePrivate(person)
            return Interests.matches(Interests.keys(of: person, met: met), query.interests)
        }
        let matches = available.filter { person in
            (!fillerOf(person) || query.filter == .all || query.filter == .discover)
                && relationMatches(person, query.filter)
                && matchesProfile(person) && interestsMatch(person)
                && matchesSearch(search, person: person, met: maySeePrivate(person), includeInterests: !mine.isEmpty)
        }
        // Imports appear in All until a meeting is recorded.
        let contactsShown = (query.filter == .all || query.filter == .connections || query.filter == .met) && query.interests.isEmpty
        // Private records linked to a SocialHub profile show on that person, not as their own card.
        let contactMatches: [SavedContact] = contactsShown ? PrivateMessengers.ownContacts(contacts, people: available + connections).filter { contact in
            if query.filter == .met && ContactBook.importedWithoutMeeting(contact) { return false }
            let found = contactCities(contact)
            return matchesProfile(contactPerson(contact)) && SearchText.matches(search, displayName(contact), found.home.joined(separator: " "), found.met, contact.meetingPlace?.name)
        } : []
        let context = context(for: me)
        let where_ = PeopleOrder.whereabouts(me, fallback: context.city, grouper: grouper)
        let liveConnections = connections.filter { $0.connected && relationMatches($0, query.filter) && matchesProfile($0) && interestsMatch($0) && matchesSearch(search, person: $0, met: maySeePrivate($0), includeInterests: !mine.isEmpty) }
        let ordered = CircleOrder.ordered(matches, seed: seed)
        let real = ordered.filter { !fillerOf($0) }
        let ownCards = guestPreview ? contactMatches.map(contactPerson) + liveConnections : contactCards(contactMatches)
        // Real public profiles (the directory, guests and accounts alike; web PeoplePage
        // `publicProfiles`): after your own cards and circles, before the filler, in directory
        // order; never someone already listed (a connection, someone you follow) or twice.
        var seenPublic = Set((ownCards + real + (available + connections).filter(\.connected)).map { PublicDirectory.accountId($0.id) })
        let publicShown = publicProfiles.filter { matchesProfile($0) && interestsMatch($0) && seenPublic.insert(PublicDirectory.accountId($0.id)).inserted }
        // The filler waits for the directory's last page (`fillerReady`); a loading row stands in.
        let filler = fillerReady ? ordered.filter(fillerOf) : []
        let shown = ownCards + real + publicShown + filler
        let searching = query.filter == .discover || !search.isEmpty
        let entries = shown.map { PeopleEntry(person: $0) }
        // Directory people are sorted by the server's `distance_km` from your city.
        let distanceOf: (Person) -> Int? = { publicDistances[$0.id] ?? $0.distanceKm }

        let groups: [ListGroup<PeopleEntry>]
        var discoveryMix: [String] = []
        if searching {
            let title = search.isEmpty ? L10n.People.toDiscover : L10n.People.matching(query: search)
            groups = entries.isEmpty ? [] : [ListGroup(key: "discover", heading: ListHeading(title: title), items: entries)]
        } else if query.sort == .name {
            groups = DemoFiller.trailing(entries, isFiller: { fillerOf($0.person) }) { list, _ in
                ListGrouper.flatList(list.enumerated().sorted { lhs, rhs in
                    let c = lhs.element.person.name.localizedCompare(rhs.element.person.name)
                    return c == .orderedSame ? lhs.offset < rhs.offset : c == .orderedAscending
                }.map(\.element))
            }
        } else {
            groups = DemoFiller.trailing(entries, isFiller: { fillerOf($0.person) }) { list, filler in
                let grouped = CircleOrder.group(.people, items: list, personOf: { $0.person }, here: context.city,
                                                grouper: grouper, distanceOf: distanceOf)
                guard !filler else { return grouped }
                // Inside each circle, more interests in common first (a secondary signal, on this device only).
                let ranked = grouped.map { group in
                    var group = group
                    // Saved contacts keep their place at the front (newest first); they carry no interests.
                    group.items = Interests.bySharedInterests(group.items) {
                        $0.person.id.hasPrefix(contactPrefix) ? Int.max
                            : Interests.sharedCount($0.person, mine, met: CircleOrder.isMet($0.person))
                    }
                    return group
                }
                // In town now, new people, met here, met elsewhere (PeopleOrder.swift).
                let arranged = PeopleOrder.groups(ranked, personOf: { $0.person }, where: where_, grouper: grouper)
                // Fresh faces: seen-enough profiles sink, 2–3 never-seen ones join the top of the new
                // people (new-people sections only; stable for the whole visit; PeopleDiscovery.swift).
                guard let discovery, query.filter == .all, active.count == 0, query.interests.isEmpty else { return arranged }
                let fresh = PeopleDiscovery.freshen(arranged, personOf: { $0.person }, log: discovery.log,
                                                    seed: discovery.seed, mix: discovery.mix)
                discoveryMix = fresh.mix
                return fresh.groups
            }
        }
        let pins = mapPins(shown, contacts: contacts, cityPoint: { grouper.knownCity($0) })
        let interests = Interests.options((available + connections + publicProfiles).map { Interests.keys(of: $0, met: maySeePrivate($0)) }, mine: mine)
        return Result(groups: groups, pins: pins, interests: interests,
                      fillerPending: !fillerReady && ordered.contains(where: fillerOf),
                      discoveryMix: discoveryMix,
                      shownNewPeople: discovery == nil || searching ? [] : PeopleDiscovery.shownNewPeople(groups, personOf: { $0.person }))
    }
}

public enum PeopleMapClusters {
    /// Camera math can exceed the world bounds when the pins are far apart or the viewport
    /// becomes very small during a transition. MapKit requires finite, positive spans.
    public static func cameraSpan(latitude: Double, longitude: Double) -> (latitude: Double, longitude: Double)? {
        guard latitude.isFinite, longitude.isFinite, latitude >= 0, longitude >= 0 else { return nil }
        return (min(170, max(0.000001, latitude)), min(360, max(0.000001, longitude)))
    }

    public struct Cluster: Identifiable, Hashable, Sendable {
        public var pins: [PeopleMapPin]
        public var latitude: Double
        public var longitude: Double
        public var id: String { pins.map(\.id).joined(separator: "|") }
        public var isCluster: Bool { pins.count > 1 }
        public var homeBadge: Bool { pins.contains { $0.homeBadge } }
        public var metBadge: Bool { pins.contains { $0.metBadge } }
        public var currentBadge: Bool { pins.contains { $0.currentBadge } }
    }

    public static let radius: Double = 60
    public static let maxZoom: Double = 19

    /// Web Mercator pixel position at a (fractional) zoom with 256px tiles.
    public static func project(_ point: GeoPoint, zoom: Double) -> (x: Double, y: Double) {
        let scale = 256 * pow(2, zoom)
        let x = (point.longitude + 180) / 360 * scale
        let sine = min(max(sin(point.latitude * .pi / 180), -0.9999), 0.9999)
        let y = (0.5 - 0.25 * log((1 + sine) / (1 - sine)) / .pi) * scale
        return (x, y)
    }

    /// Leaflet-style zoom for a visible longitude span across `width` points.
    public static func zoom(longitudeDelta: Double, width: Double) -> Double {
        guard longitudeDelta.isFinite, width.isFinite, longitudeDelta > 0, width > 0 else { return 11 }
        let zoom = log2(width * 360 / (256 * longitudeDelta))
        return zoom.isFinite ? min(20, max(0, zoom)) : 11
    }

    /// Longitude span that shows `zoom` across `width` points.
    public static func longitudeDelta(zoom: Double, width: Double) -> Double {
        width * 360 / (256 * pow(2, zoom))
    }

    public static func clusters(_ pins: [PeopleMapPin], zoom: Double) -> [Cluster] {
        let level = min(zoom.rounded(), maxZoom)
        let projected = pins.map { project($0.point, zoom: level) }
        var used = Array(repeating: false, count: pins.count)
        var result: [Cluster] = []
        for index in pins.indices where !used[index] {
            used[index] = true
            var members = [index]
            for other in pins.indices where !used[other] {
                let dx = projected[other].x - projected[index].x
                let dy = projected[other].y - projected[index].y
                if dx * dx + dy * dy <= radius * radius {
                    used[other] = true
                    members.append(other)
                }
            }
            let latitude = members.map { pins[$0].latitude }.reduce(0, +) / Double(members.count)
            let longitude = members.map { pins[$0].longitude }.reduce(0, +) / Double(members.count)
            result.append(Cluster(pins: members.map { pins[$0] }, latitude: latitude, longitude: longitude))
        }
        return result
    }

    /// The first zoom that can split the cluster, or one level above the supported maximum.
    public static func expansionZoom(_ cluster: Cluster, from zoom: Double) -> Double {
        var level = zoom.isFinite ? max(0, zoom.rounded() + 1) : 11
        while level <= maxZoom {
            if clusters(cluster.pins, zoom: level).count > 1 { return level }
            level += 1
        }
        return maxZoom + 1
    }
}
