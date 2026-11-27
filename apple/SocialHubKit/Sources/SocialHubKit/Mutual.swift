// "You've both met": the people both you and a profile's owner are actually connected with.
// Close friends and people you've met count the same here, so nothing hints at close-friend
// status (which stays private to you). Demo filler never counts.
//
// Real accounts: the profile owner's device sends you salted hashes of its connections inside
// its end-to-end encrypted peer card; your device matches them against your own connections and
// the core returns the matches (`peer_cards_sync` → `mutuals`, mapped in `LiveSession.swift`
// into `Person.mutualIds`). The server never sees either list. Fixtures: the pairs in
// `DemoFixtures.fixtureConnections`.
//
// Web counterparts: frontend/src/lib/mutual.ts, frontend/src/lib/fixtures.ts (fixtureConnections)
import Foundation

public enum MutualConnections {
    /// The other side of every fixture pair that contains `id`.
    static func fixtureIds(_ id: String, pairs: [[String]]) -> [String] {
        pairs.compactMap { pair in
            guard pair.count == 2 else { return nil }
            return pair[0] == id ? pair[1] : pair[1] == id ? pair[0] : nil
        }
    }

    /// Web `mutualConnections`: `people` in their given order, only real connections of yours.
    public static func of(_ person: Person?, people: [Person], pairs: [[String]]) -> [Person] {
        guard let person, person.id != "me", !DemoFiller.isDemoFiller(person) else { return [] }
        let ids = Set(person.mutualIds ?? fixtureIds(person.id, pairs: pairs))
        return people.filter { $0.id != person.id && ids.contains($0.id) && CircleOrder.isMet($0) }
    }
}
