// The People page's default order ("Nearby", docs/specs/people-location.md): help people meet
// new people while staying in touch with the ones they've met.
//
//   1. In town now: people you've met who are in your city but don't live there (visiting you),
//      or, while you are away, people you've met who are in the city you are visiting.
//   2. New people you haven't met yet, nearby first (one section per city, circle e), with more
//      interests in common first inside each section.
//   3. People you've met who live where you are now.
//   4. People you've met in other cities (circles c and d).
//
// On this device only, over local data. Web counterpart: frontend/src/lib/people-order.ts (same
// cases in frontend/tests/unit/people-order.spec.ts and PeopleOrderTests.swift).
import Foundation

public enum PeopleOrder {
    public enum MetPlace: Int, Sendable { case inTown = 0, local, elsewhere }

    /// Where you are: your home city, the city you are in now, and whether that is a visit.
    public struct Whereabouts: Equatable, Sendable {
        public var home: String?
        public var here: String
        public var visiting: Bool
        public init(home: String?, here: String, visiting: Bool) {
            self.home = home; self.here = here; self.visiting = visiting
        }
    }

    static func first(_ city: String?) -> String? {
        guard let city else { return nil }
        let part = (city.split(separator: ",", omittingEmptySubsequences: false).first.map(String.init) ?? city)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return part.isEmpty ? nil : part
    }

    /// Same city, or both known and within `CircleOrder.nearbyKm` (Berlin ↔ Potsdam).
    public static func nearby(_ a: String?, _ b: String?, grouper: ListGrouper) -> Bool {
        guard let left = first(a), let right = first(b) else { return false }
        if left.lowercased() == right.lowercased() { return true }
        guard let one = grouper.knownCity(left), let two = grouper.knownCity(right) else { return false }
        return Geo.distanceKm(one, two) <= Double(CircleOrder.nearbyKm)
    }

    public static func whereabouts(_ me: Person, fallback: String = "Berlin", grouper: ListGrouper) -> Whereabouts {
        let home = first(me.homeCity) ?? first(me.privateHomeCity)
        let here = first(me.currentCity) ?? home ?? fallback
        return Whereabouts(home: home, here: here, visiting: home.map { !nearby($0, here, grouper: grouper) } ?? false)
    }

    /// A connection's home: their private home city, else their public one.
    public static func home(of person: Person) -> String? {
        first(person.privateHomeCity) ?? first(person.homeCity) ?? first(person.location)
    }

    /// Where someone you've met stands relative to you. Saved contacts share no presence: their
    /// card city is where they belong, never "in town now".
    public static func metPlace(_ person: Person, _ where_: Whereabouts, grouper: ListGrouper) -> MetPlace {
        let home = home(of: person)
        if person.id.hasPrefix(PeopleDirectory.contactPrefix) {
            return nearby(CircleOrder.city(of: person) ?? home, where_.here, grouper: grouper) ? .local : .elsewhere
        }
        let now = CircleOrder.city(of: person) ?? home
        guard nearby(now, where_.here, grouper: grouper) else { return .elsewhere }
        if where_.visiting { return .inTown }
        if let home, !nearby(home, where_.here, grouper: grouper) { return .inTown }
        return .local
    }

    /// Arrange circle sections (already ranked inside) into the default order. Each person you've
    /// met shows once, in their best place; close friends first in "In town now" and "met here".
    public static func groups<T>(_ groups: [ListGroup<T>], personOf: (T) -> Person, where where_: Whereabouts,
                                 grouper: ListGrouper) -> [ListGroup<T>] {
        let items = groups.flatMap(\.items)
        let close = items.filter { CircleOrder.relation(personOf($0)) == .close }
        let met = items.filter { CircleOrder.relation(personOf($0)) == .met }
        var best: [String: (index: Int, item: T, place: MetPlace)] = [:]
        var order: [String] = []
        for item in close + met {
            let id = personOf(item).id
            let place = metPlace(personOf(item), where_, grouper: grouper)
            if let known = best[id] {
                if place.rawValue < known.place.rawValue { best[id] = (known.index, item, place) }
            } else {
                best[id] = (order.count, item, place)
                order.append(id)
            }
        }
        let placed = order.compactMap { best[$0] }
        let inTown = placed.filter { $0.place == .inTown }.map(\.item)
        let local = placed.filter { $0.place == .local }.map(\.item)
        let elsewhereIds = Set(placed.filter { $0.place == .elsewhere }.map { "\(personOf($0.item).id)|\(personOf($0.item).currentCity ?? "")" })
        let newPeople = groups.filter { group in group.items.first.map { CircleOrder.relation(personOf($0)) == .other } ?? false }
        let elsewhere = groups.compactMap { group -> ListGroup<T>? in
            var group = group
            group.items = group.items.filter {
                CircleOrder.isMet(personOf($0)) && elsewhereIds.contains("\(personOf($0).id)|\(personOf($0).currentCity ?? "")")
            }
            return group.items.isEmpty ? nil : group
        }
        var result: [ListGroup<T>] = []
        if !inTown.isEmpty {
            let kicker = where_.visiting ? L10n.People.inTownVisiting(city: where_.here) : L10n.People.inTownVisitors(city: where_.here)
            result.append(ListGroup(key: "in-town", heading: ListHeading(kicker: kicker, title: L10n.People.inTownNow), items: inTown))
        }
        result += newPeople
        if !local.isEmpty {
            result.append(ListGroup(key: "met-local", heading: ListHeading(kicker: where_.here, title: L10n.People.metLocal), items: local))
        }
        return result + elsewhere
    }
}
