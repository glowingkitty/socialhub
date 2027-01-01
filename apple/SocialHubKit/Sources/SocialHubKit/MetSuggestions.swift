// "Where you met" on the person's page: the places offered as tiles.
// Web counterpart: frontend/src/lib/met-place.ts (metSuggestions, samePlaceAs)
import Foundation

public enum MetSuggestions {
    /// The chosen place, then where you met others most recently. `places` are those of your contacts and people.
    public static func tiles(current: MeetingPlace?, places: [MeetingPlace], limit: Int = 3) -> [MeetingPlace] {
        var out = current.map { [$0] } ?? []
        let others = places
            .filter { place in
                let name = place.name.trimmingCharacters(in: .whitespacesAndNewlines)
                return !name.isEmpty && name.lowercased() != "online" // i18n-ignore: stored value
            }
            .enumerated()
            .sorted { ($0.element.date ?? "", $1.offset) > ($1.element.date ?? "", $0.offset) }
        for (_, var place) in others where out.count < limit && !out.contains(where: { same($0, place) }) {
            place.date = nil
            out.append(place)
        }
        return out
    }

    public static func same(_ a: MeetingPlace, _ b: MeetingPlace) -> Bool {
        // A space noted before it was linked is the same place as the linked one: then the name decides.
        if let a = set(a.eventId), let b = set(b.eventId) { return a == b }
        if set(a.eventId) == nil, set(b.eventId) == nil, let a = set(a.spaceId), let b = set(b.spaceId) { return a == b }
        return a.name.trimmingCharacters(in: .whitespacesAndNewlines) == b.name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func set(_ value: String?) -> String? { value?.isEmpty == false ? value : nil }
}
