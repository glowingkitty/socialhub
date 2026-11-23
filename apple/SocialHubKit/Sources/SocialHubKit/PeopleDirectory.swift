// Who the People section shows and in which groups, ported from the web demo: relationship
// circles (shared current city, "Location not shared", "Following"), saved contacts placed
// into the city grids, the filters (relationship, interests, search), the sort, and the map
// pins (only real home addresses: your own contacts' and close friends' shared ones).
//
// Web counterparts: frontend/src/lib/circles.ts, frontend/src/lib/contact-cards.ts,
// frontend/src/lib/people-map.ts, frontend/src/lib/pages/PeoplePage.tsx (filtering/grouping),
// frontend/src/lib/demo.ts (contactDisplayName)
import Foundation

/// Relationship filter of the People filter panel (web `CircleFilter`).
public enum CircleFilter: String, Sendable, CaseIterable {
    case all, close, met, following, discover

    /// Labels of the "Connections" tabs, in web order.
    public var label: String {
        switch self {
        case .all: "Nearby"
        case .close: "Close friends"
        case .met: "Connected people"
        case .following: "Following"
        case .discover: "Discover"
        }
    }
}

/// A relationship circle (web `PeopleCircle`).
public struct PeopleCircle: Sendable {
    public var id: String
    public var tier: Int
    public var title: String
    public var city: String?
    public var country: String?
    public var distanceKm: Double?
    public var people: [Person]
}

/// One card in the People grid: the person plus the circle it was placed in.
public struct PeopleEntry: Identifiable, Sendable {
    public var person: Person
    public var circleId: String
    public var circleTitle: String
    public var circleCity: String?
    /// Unique per grid position (a contact can appear in its home city and where you met).
    public var id: String { "\(circleId)|\(person.id)" }
}

/// A round photo pin on the People map (web `MapPin`).
public struct PeopleMapPin: Identifiable, Hashable, Sendable {
    public enum Source: String, Sendable { case contact, closeFriend = "close-friend" }
    public var id: String
    public var name: String
    public var avatar: String
    public var latitude: Double
    public var longitude: Double
    public var source: Source
    public var place: String
    /// Home address badge (house) at the pin's bottom right.
    public var homeBadge: Bool
    public var point: GeoPoint { GeoPoint(latitude: latitude, longitude: longitude) }
}

public enum PeopleDirectory {
    public static let contactPrefix = "contact:"

    // Illustrative distances from the seeded Berlin context (web `berlinDistances`).
    static let berlinDistances: [String: Double] = ["Potsdam": 35, "Leipzig": 150, "Dresden": 165, "Hamburg": 255, "Hannover": 250]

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
        let city = (me.currentCity ?? "").trimmingCharacters(in: .whitespaces)
        let country = (me.country ?? "").trimmingCharacters(in: .whitespaces)
        return Context(city: city.isEmpty ? "Berlin" : city, country: country.isEmpty ? "Germany" : country)
    }

    // MARK: Circles (circles.ts)

    static func placement(_ person: Person, _ context: Context) -> PeopleCircle? {
        let city = (person.currentCity ?? "").trimmingCharacters(in: .whitespaces)
        if person.connected, !city.isEmpty {
            let local = normalize(city) == normalize(context.city)
            let distance: Double? = local ? 0 : (normalize(context.city) == "berlin" ? berlinDistances[city] : nil)
            return PeopleCircle(id: "current:\(normalize(city))", tier: local ? 1 : 2, title: city, city: city,
                                distanceKm: distance, people: [])
        }
        if person.connected { return PeopleCircle(id: "met:unknown", tier: 3, title: "Location not shared", people: []) }
        if person.following { return PeopleCircle(id: "following", tier: 4, title: "Following", people: []) }
        return nil
    }

    static func ordered(_ circles: [PeopleCircle]) -> [PeopleCircle] {
        circles.enumerated().sorted { lhs, rhs in
            let a = lhs.element, b = rhs.element
            if a.tier != b.tier { return a.tier < b.tier }
            if a.tier == 2 {
                let da = a.distanceKm ?? .infinity, db = b.distanceKm ?? .infinity
                if da != db { return da < db }
            }
            let c = (a.city ?? a.country ?? "").localizedCompare(b.city ?? b.country ?? "")
            if c != .orderedSame { return c == .orderedAscending }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    /// Shared current cities first; followed-only profiles never imply current presence.
    public static func circles(_ people: [Person], context: Context, seed: String) -> [PeopleCircle] {
        var groups: [String: PeopleCircle] = [:]
        var order: [String] = []
        var seen = Set<String>()
        for person in people where person.id != "me" && !seen.contains(person.id) {
            seen.insert(person.id)
            guard let place = placement(person, context) else { continue }
            if groups[place.id] == nil { groups[place.id] = place; order.append(place.id) }
            groups[place.id]!.people.append(person)
        }
        return ordered(order.compactMap { groups[$0] }).map { circle in
            var circle = circle
            circle.people = CircleOrder.ordered(circle.people, seed: seed)
            return circle
        }
    }

    public static func relationMatches(_ person: Person, _ filter: CircleFilter) -> Bool {
        switch filter {
        case .all, .discover: true
        case .close: person.connected && person.closeFriend == true
        case .met: person.connected
        case .following: person.following
        }
    }

    // MARK: Saved contacts (contact-cards.ts)

    public static func displayName(_ contact: SavedContact) -> String {
        let name = contact.name.trimmingCharacters(in: .whitespaces)
        if !name.isEmpty { return name }
        if let first = contact.accounts?.first(where: { $0.handle != nil || $0.phone != nil }), !first.label.isEmpty { return first.label }
        let phone = contact.phone.trimmingCharacters(in: .whitespaces)
        return phone.isEmpty ? "Unnamed contact" : phone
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

    /// Person-shaped card data so contacts reuse the profile card. Avatar and cover are the
    /// stored photo's path (`ContactBook.photoPath`), or empty for the initials placeholder.
    public static func contactPerson(_ contact: SavedContact) -> Person {
        let name = displayName(contact)
        let city = contact.homeCities?.first.map(firstPart)
        let handle = contact.accounts?.first(where: { $0.handle != nil })?.handle ?? ""
        let tagline = contact.meetingPlace.map { "Met at \($0.name)" } ?? ""
        return Person(id: "\(contactPrefix)\(contact.id)", name: name, handle: handle,
                      location: city ?? contact.meetingPlace?.city ?? "", tagline: tagline, about: "",
                      avatar: ContactBook.photoPath(contact.photoId), cover: ContactBook.photoPath(contact.photoId),
                      connected: true, following: false, mutual: 0, interests: [],
                      currentCity: city, homeCity: city, country: nil, closeFriend: contact.closeFriend == true,
                      privateName: nil, contacts: nil, homeAddress: nil, meetingPlace: nil)
    }

    public static func contactCities(_ contact: SavedContact) -> (home: [String], met: String?) {
        let home = (contact.homeCities ?? []).map(firstPart).filter { !$0.isEmpty }
        let met = contact.meetingPlace?.city.map(firstPart)
        return (home, (met?.isEmpty ?? true) ? nil : met)
    }

    static func newest(_ a: SavedContact, _ b: SavedContact) -> Bool { (b.addedAt ?? "") < (a.addedAt ?? "") }

    /// Contacts for one city: home-city matches first, then met there; newest first in each.
    public static func contactsInCity(_ contacts: [SavedContact], city: String) -> [SavedContact] {
        let key = cityKey(city)
        let home = contacts.filter { contactCities($0).home.contains { cityKey($0) == key } }.sorted(by: newest)
        let homeIds = Set(home.map(\.id))
        let met = contacts.filter { !homeIds.contains($0.id) && cityKey(contactCities($0).met) == key }.sorted(by: newest)
        return home + met
    }

    /// Insert contacts at the start of matching city grids; add grids for new cities.
    public static func placeContacts(_ circles: [PeopleCircle], contacts: [SavedContact], context: Context) -> [PeopleCircle] {
        guard !contacts.isEmpty else { return circles }
        var result = circles
        var cityOrder: [String] = []
        var cities: [String: String] = [:]
        for contact in contacts {
            let found = contactCities(contact)
            for city in found.home + (found.met.map { [$0] } ?? []) where cities[cityKey(city)] == nil {
                cities[cityKey(city)] = city
                cityOrder.append(cityKey(city))
            }
        }
        for key in cityOrder {
            guard let city = cities[key] else { continue }
            var index = result.firstIndex { $0.city != nil && cityKey($0.city) == key }
            if index == nil {
                let local = key == cityKey(context.city)
                result.append(PeopleCircle(id: "current:\(key)", tier: local ? 1 : 2, title: city, city: city,
                                           distanceKm: local ? 0 : nil, people: []))
                index = result.count - 1
            }
            result[index!].people.insert(contentsOf: contactsInCity(contacts, city: city).map(contactPerson), at: 0)
        }
        let homeless = contacts.filter { contact in
            let found = contactCities(contact)
            return found.home.isEmpty && found.met == nil
        }
        if !homeless.isEmpty {
            var index = result.firstIndex { $0.id == "met:unknown" }
            if index == nil {
                result.append(PeopleCircle(id: "met:unknown", tier: 3, title: "Location not shared", people: []))
                index = result.count - 1
            }
            result[index!].people.insert(contentsOf: homeless.sorted(by: newest).map(contactPerson), at: 0)
        }
        return ordered(result)
    }

    // MARK: Map pins (people-map.ts)

    /// Pins for the people shown in the grid; everyone without a visible address is left out.
    public static func mapPins(_ people: [Person], contacts: [SavedContact]) -> [PeopleMapPin] {
        var pins: [PeopleMapPin] = []
        var seen = Set<String>()
        for person in people where !seen.contains(person.id) {
            seen.insert(person.id)
            if person.id.hasPrefix(contactPrefix) {
                let id = String(person.id.dropFirst(contactPrefix.count))
                if let address = contacts.first(where: { $0.id == id })?.homeAddress,
                   let latitude = address.latitude, let longitude = address.longitude {
                    pins.append(PeopleMapPin(id: person.id, name: person.name, avatar: person.avatar, latitude: latitude,
                                             longitude: longitude, source: .contact, place: address.street ?? address.label, homeBadge: true))
                }
                continue
            }
            if person.closeFriend == true, let address = person.homeAddress,
               let latitude = address.latitude, let longitude = address.longitude {
                pins.append(PeopleMapPin(id: person.id, name: person.name, avatar: person.avatar, latitude: latitude,
                                         longitude: longitude, source: .closeFriend, place: address.street ?? address.label, homeBadge: true))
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

    // MARK: The whole page (PeoplePage.tsx)

    public struct Query: Sendable {
        public var filter: CircleFilter = .all
        public var interests: [String] = []
        public var search: String = ""
        public var sort: ListSort = .nearby
        public init(filter: CircleFilter = .all, interests: [String] = [], search: String = "", sort: ListSort = .nearby) {
            self.filter = filter; self.interests = interests; self.search = search; self.sort = sort
        }
    }

    public struct Result {
        public var groups: [ListGroup<PeopleEntry>]
        public var pins: [PeopleMapPin]
        /// Every interest of the available people, A–Z (filter chips).
        public var interests: [String]
    }

    static func searchText(_ person: Person) -> String {
        let place = person.homeCity ?? person.location
        let current = person.connected ? (person.currentCity ?? "") : ""
        return "\(person.name) \(person.tagline) \(place) \(current) \(person.country ?? "") \(person.interests.joined(separator: " "))".lowercased()
    }

    public static func build(available: [Person], contacts: [SavedContact], me: Person, query: Query, seed: String,
                             grouper: ListGrouper) -> Result {
        let search = query.search.trimmingCharacters(in: .whitespacesAndNewlines)
        let needle = search.lowercased()
        let matches = available.filter { person in
            relationMatches(person, query.filter)
                && (query.interests.isEmpty || query.interests.contains { person.interests.contains($0) })
                && (needle.isEmpty || searchText(person).contains(needle))
        }
        let contactsShown = (query.filter == .all || query.filter == .met) && query.interests.isEmpty
        let contactMatches: [SavedContact] = contactsShown && !needle.isEmpty ? contacts.filter { contact in
            let found = contactCities(contact)
            let text = "\(displayName(contact)) \(found.home.joined(separator: " ")) \(found.met ?? "") \(contact.meetingPlace?.name ?? "")"
            return text.lowercased().contains(needle)
        } : []
        let context = context(for: me)

        var circles: [PeopleCircle]
        if query.filter == .discover || !search.isEmpty {
            let found = contactMatches.map(contactPerson) + CircleOrder.ordered(matches, seed: seed)
            let title = search.isEmpty ? "People to discover" : "People matching \u{201C}\(search)\u{201D}"
            circles = found.isEmpty ? [] : [PeopleCircle(id: "discover", tier: 8, title: title, people: found)]
        } else {
            circles = Self.circles(matches, context: context, seed: seed)
            if contactsShown { circles = placeContacts(circles, contacts: contacts, context: context) }
        }

        var entries: [PeopleEntry] = []
        for circle in circles {
            for person in circle.people {
                entries.append(PeopleEntry(person: person, circleId: circle.id, circleTitle: circle.title, circleCity: circle.city))
            }
        }
        let groups: [ListGroup<PeopleEntry>]
        if let first = circles.first, first.id == "discover" {
            groups = [ListGroup(key: "discover", heading: ListHeading(title: first.title), items: entries)]
        } else if query.sort == .name {
            let sorted = entries.enumerated().sorted { lhs, rhs in
                let c = lhs.element.person.name.localizedCompare(rhs.element.person.name)
                return c == .orderedSame ? lhs.offset < rhs.offset : c == .orderedAscending
            }.map(\.element)
            groups = ListGrouper.flatList(sorted)
        } else {
            groups = grouper.groupByPlace(.people, items: entries,
                                          placeOf: { entry in entry.circleCity.map { Placed(city: $0) } },
                                          here: context.city,
                                          unplaced: { $0.circleTitle },
                                          tierOf: { $0.person.closeFriend == true ? .close : .met })
        }
        let pins = mapPins(circles.flatMap(\.people), contacts: contacts)
        let interests = Array(Set(available.flatMap(\.interests))).sorted { $0.localizedCompare($1) == .orderedAscending }
        return Result(groups: groups, pins: pins, interests: interests)
    }
}

/// Screen-distance clustering of People map pins, like the web's supercluster setup
/// (radius 60px at 256px tiles, no clustering above zoom 17): greedy, in pin order, in Web
/// Mercator pixels at the current zoom.
public enum PeopleMapClusters {
    public struct Cluster: Identifiable, Hashable, Sendable {
        public var pins: [PeopleMapPin]
        public var latitude: Double
        public var longitude: Double
        public var id: String { pins.map(\.id).joined(separator: "|") }
        public var isCluster: Bool { pins.count > 1 }
        public var homeBadge: Bool { pins.contains { $0.homeBadge } }
    }

    public static let radius: Double = 60
    public static let maxZoom: Double = 17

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
        guard longitudeDelta > 0, width > 0 else { return 11 }
        return log2(width * 360 / (256 * longitudeDelta))
    }

    /// Longitude span that shows `zoom` across `width` points.
    public static func longitudeDelta(zoom: Double, width: Double) -> Double {
        width * 360 / (256 * pow(2, zoom))
    }

    public static func clusters(_ pins: [PeopleMapPin], zoom: Double) -> [Cluster] {
        let level = zoom.rounded()
        if level > maxZoom { return pins.map { Cluster(pins: [$0], latitude: $0.latitude, longitude: $0.longitude) } }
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

    /// The zoom at which a cluster first splits (web `getClusterExpansionZoom`), capped at 18.
    public static func expansionZoom(_ cluster: Cluster, from zoom: Double) -> Double {
        var level = zoom.rounded() + 1
        while level <= maxZoom {
            if clusters(cluster.pins, zoom: level).count > 1 { return level }
            level += 1
        }
        return 18
    }
}
