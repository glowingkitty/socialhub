// The one order for People and Posts ("Nearby first"): widening circles around the user.
//
//   a) Close friends nearby          (in or near the current city, nearest first)
//   b) People you've met nearby
//   c) Close friends in other cities (closest city first; "Around the world" last: somewhere, not known where)
//   d) People you've met in other cities
//   e) Everyone the user hasn’t met: followed and discovered people and the demo filler
//      (`DemoFiller.swift`), always after every real connection
//
// Every circle splits into one section per city (kicker = circle, title = city). The order of
// items inside a section is the caller’s (People: shuffled once per visit with `ordered`;
// Posts: as given). Close-friend status is private to the user: this runs on the device over
// local data only, and nothing here is sent anywhere. Events and Spaces keep their place
// grouping (`ListGrouper.groupByPlace`).
//
// Web counterparts: frontend/src/lib/circle-order.ts (tests: frontend/tests/unit/circle-order.spec.ts),
// frontend/src/lib/circles.ts (rank, orderPeople)
import Foundation

public enum CircleOrder {
    /// "Nearby": the current city and anything within this distance of it (Berlin ↔ Potsdam).
    public static let nearbyKm = 50

    /// Close friend, met, or not met (web `Relation`).
    public enum Relation: String, Sendable { case close, met, other }

    /// Whose sections these are: the kickers differ ("Posts from …").
    public enum Noun: String, Sendable { case people, posts }

    public struct Placement: Equatable, Sendable {
        /// 0–4 for the circles a–e.
        public var circle: Int
        public var relation: Relation
        public var city: String?
        /// km from the current city (0 = the current city); nil when unknown.
        public var distanceKm: Int?
        public var nearby: Bool
    }

    /// Close friend, met, or not met (filler is never a connection, whatever its data says).
    public static func relation(_ person: Person?) -> Relation {
        guard let person, !DemoFiller.isDemoFiller(person), person.connected else { return .other }
        return person.closeFriend == true ? .close : .met
    }

    /// Met or close friend (web `relationOf(person) !== "other"`).
    public static func isMet(_ person: Person?) -> Bool { relation(person) != .other }

    /// The city used for ordering. Connections share where they are now; for people the user
    /// hasn’t met only the public home city is used, so following someone never reveals their presence.
    public static func city(of person: Person) -> String? {
        let raw = relation(person) == .other ? (person.homeCity ?? person.location) : person.currentCity
        guard let raw else { return nil }
        let first = (raw.split(separator: ",", omittingEmptySubsequences: false).first.map(String.init) ?? raw)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return first.isEmpty ? nil : first
    }

    static func key(_ city: String?) -> String {
        (city ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// `knownDistanceKm`: a distance someone else measured (the public directory's
    /// `distance_km` from the viewer's city); when given it wins over the known-city table.
    public static func placement(_ person: Person, here: String, grouper: ListGrouper, knownDistanceKm: Int? = nil) -> Placement {
        let relation = relation(person)
        let city = city(of: person)
        let origin = grouper.knownCity(here)
        let centre = city.flatMap { grouper.knownCity($0) }
        var distance: Int?
        if let city {
            if key(city) == key(here) { distance = 0 }
            else if let knownDistanceKm { distance = knownDistanceKm }
            else if let origin, let centre { distance = Int(Geo.distanceKm(origin, centre).rounded()) }
        }
        let nearby = distance.map { $0 <= nearbyKm } ?? false
        let circle: Int
        switch relation {
        case .other: circle = 4
        case .close: circle = nearby ? 0 : 2
        case .met: circle = nearby ? 1 : 3
        }
        return Placement(circle: circle, relation: relation, city: city, distanceKm: distance, nearby: nearby)
    }

    /// Section kickers: (placed in a city, location unknown) per circle, plus circle e nearby.
    /// Read each time (the UI language can change).
    static var kickers: [Noun: [(String, String)]] {
        [
            .people: [
                (L10n.People.circleCloseNearby, L10n.People.circleCloseNearby),
                (L10n.People.circleMetNearby, L10n.People.circleMetNearby),
                (L10n.People.circleCloseElsewhere, L10n.People.circleClose),
                (L10n.People.circleMetElsewhere, L10n.People.circleMet),
                (L10n.People.circleOther, L10n.People.circleOther),
            ],
            .posts: [
                (L10n.People.circlePostsCloseNearby, L10n.People.circlePostsCloseNearby),
                (L10n.People.circlePostsMetNearby, L10n.People.circlePostsMetNearby),
                (L10n.People.circlePostsCloseElsewhere, L10n.People.circlePostsClose),
                (L10n.People.circlePostsMetElsewhere, L10n.People.circlePostsMet),
                (L10n.People.circlePostsOther, L10n.People.circlePostsOther),
            ],
        ]
    }
    static var otherNearby: [Noun: String] { [.people: L10n.People.circleOtherNearby, .posts: L10n.People.circlePostsOtherNearby] }

    public static func heading(_ noun: Noun, _ place: Placement) -> ListHeading {
        let (placed, unplaced) = kickers[noun]![place.circle]
        let kicker = place.circle == 4 && place.nearby ? otherNearby[noun]! : (place.city != nil ? placed : unplaced)
        return ListHeading(kicker: kicker, title: place.city ?? L10n.People.aroundTheWorld)
    }

    /// The section key: "circle-a:city:berlin", "circle-c:unplaced", …
    public static func sectionKey(_ place: Placement) -> String {
        let letter = Array("abcde")[place.circle]
        return "circle-\(letter):" + (place.city.map { "city:\(key($0))" } ?? "unplaced") // i18n-ignore: group key
    }

    /// Group items (people, or posts by their author) into the circles a–e, one section per
    /// city. Inside a circle: nearby sections first, then by distance (unknown last), then A–Z.
    /// Items keep their given order inside a section; items without a person are left out.
    /// `distanceOf`: a measured distance (public directory `distance_km`), used instead of the city table.
    public static func group<T>(_ noun: Noun, items: [T], personOf: (T) -> Person?, here: String,
                                grouper: ListGrouper, distanceOf: (Person) -> Int? = { _ in nil }) -> [ListGroup<T>] {
        var sections: [String: (group: ListGroup<T>, place: Placement, order: Int)] = [:]
        for item in items {
            guard let person = personOf(item) else { continue }
            let place = placement(person, here: here, grouper: grouper, knownDistanceKm: distanceOf(person))
            let id = sectionKey(place)
            if sections[id] == nil {
                sections[id] = (ListGroup(key: id, heading: heading(noun, place), city: place.city,
                                          distanceKm: place.distanceKm, items: []), place, sections.count)
            }
            sections[id]!.group.items.append(item)
        }
        return sections.values.sorted { lhs, rhs in
            let a = lhs.place, b = rhs.place
            if a.circle != b.circle { return a.circle < b.circle }
            if a.nearby != b.nearby { return a.nearby }
            let da = a.distanceKm ?? Int.max, db = b.distanceKm ?? Int.max
            if da != db { return da < db }
            switch (a.city, b.city) {
            case let (x?, y?):
                let compared = x.compare(y, locale: Locale(identifier: "en"))
                if compared != .orderedSame { return compared == .orderedAscending }
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): break
            }
            return lhs.order < rhs.order
        }.map(\.group)
    }

    // MARK: Order inside a People section (web circles.ts `rank`, `orderPeople`)

    public static func rank(_ id: String, seed: String) -> UInt32 {
        var result: UInt32 = 2_166_136_261
        for unit in "\(seed):\(id)".utf16 { // i18n-ignore: hash input
            result ^= UInt32(unit)
            result = result &* 16_777_619
        }
        return result
    }

    public static func ordered(_ people: [Person], seed: String) -> [Person] {
        people.sorted { a, b in
            let ra = rank(a.id, seed: seed), rb = rank(b.id, seed: seed)
            return ra != rb ? ra < rb : a.id < b.id
        }
    }
}
