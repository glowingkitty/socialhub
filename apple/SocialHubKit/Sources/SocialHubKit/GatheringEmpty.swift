// The empty text of the Events and Spaces lists (also the profile Events tab): "No … match your
// search." only while a search, an interest or a list filter is active; otherwise the plain
// "There are no … yet." (the section's + stays to create one). The maps show no message.
//
// Web counterpart: frontend/src/lib/empty-states.ts (gatheringEmptyText)
import Foundation

public enum GatheringEmpty {
    public enum Filter: Sendable { case all, going, interested, saved }

    public static func text(_ kind: GatheringKind, search: String, filter: Filter, interests: [String],
                            nothingText: String? = nil) -> String {
        switch filter {
        case .going: return L10n.Events.emptyGoing
        case .saved: return L10n.Spaces.emptySaved
        default: break
        }
        let narrowed = !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !interests.isEmpty || filter == .interested
        if narrowed { return kind == .event ? L10n.Events.emptyNoMatch : L10n.Spaces.emptyNoMatch }
        return nothingText ?? (kind == .event ? L10n.Events.emptyNone : L10n.Spaces.emptyNone)
    }
}

/// The data credit of a community listing from open directories
/// (docs/reports/community-spaces-europe.md): OpenStreetMap data needs "© OpenStreetMap
/// contributors" with its licence; other sources are named with their licence; facts the operator
/// published themselves need no extra line.
///
/// Web counterpart: frontend/src/lib/listing-attribution.ts
public enum ListingAttribution {
    static let licenceNames = ["ODbL-1.0": "ODbL", "CC0-1.0": "CC0"]

    public static func text(_ source: ListingSource) -> String {
        let all: [ListingContribution]
        if let sources = source.sources, !sources.isEmpty { all = sources }
        else if let licence = source.licence { all = [ListingContribution(name: source.name, url: source.url, licence: licence)] }
        else { all = [] }
        var parts: [String] = []
        for entry in all where entry.licence != "operator-published facts" { // i18n-ignore: data value
            let licence = licenceNames[entry.licence] ?? entry.licence
            let text = entry.name.range(of: "openstreetmap", options: .caseInsensitive) != nil
                ? "© OpenStreetMap contributors (\(licence))" : "\(entry.name) (\(licence))" // i18n-ignore: licence attribution stays as required
            if !parts.contains(text) { parts.append(text) }
        }
        return parts.isEmpty ? "" : L10n.Places.listingData(sources: parts.joined(separator: ", "))
    }
}
