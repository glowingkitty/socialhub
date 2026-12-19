// An event happens at an existing space: the choices offered while creating one, the place an
// event stores for it, and the creation rule.
//
// Web counterpart: frontend/src/lib/event-space.ts
import Foundation

public enum EventSpace {
    private static func norm(_ value: String) -> String {
        value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(String.init).joined()
    }

    /// Spaces that can host an event: real places with an address.
    public static func hosting(_ spaces: [SpaceItem]) -> [SpaceItem] {
        spaces.filter { !$0.address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// The picker list: matches of the search (name, address, city), saved spaces first, then nearest.
    /// Without a search it shows the spaces nearby.
    public static func choices(_ spaces: [SpaceItem], query: String, from: GeoPoint?, limit: Int = 6) -> [SpaceItem] {
        let q = norm(query)
        let found = hosting(spaces).filter { space in
            q.isEmpty || [space.title, space.address, space.city ?? ""].contains { norm($0).contains(q) }
        }
        let ranked = Joined.savedFirst(found, from: from) { space in
            space.latitude.flatMap { lat in space.longitude.map { GeoPoint(latitude: lat, longitude: $0) } }
        }
        return Array(ranked.prefix(limit))
    }

    /// The stored place of an event at this space: the space is the link, the rest is its address.
    public static func place(at space: SpaceItem) -> EventPlace {
        EventPlace(address: space.address.trimmingCharacters(in: .whitespacesAndNewlines),
                   label: String(space.title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120)),
                   latE6: space.latitude.map { Int(($0 * 1e6).rounded()) },
                   lonE6: space.longitude.map { Int(($0 * 1e6).rounded()) },
                   spaceId: space.id)
    }

    /// The creation rule: an in-person event names an existing space; online events need none.
    public static func problem(place: EventPlace?, online: Bool, known: (String) -> Bool) -> String? {
        if online { return nil }
        guard let place else { return "address_required" }
        guard let id = place.spaceId, !id.isEmpty, known(id) else { return "space_required" }
        return nil
    }
}
