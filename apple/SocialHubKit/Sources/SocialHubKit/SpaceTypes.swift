// i18n-ignore-file: the stored category values; the shown names are L10n.Spaces
// The types a space can be given (owner decision, 25 December 2026): a physical place run by a
// community, open to people, where one can drop in regularly. `rawValue` is what is stored in
// `category`; other stored types stay and are shown as they are.
// Web counterparts: frontend/src/lib/space-types.ts, space-facts.ts
import Foundation

public enum SpaceType: String, CaseIterable, Hashable, Sendable {
    case makerspace = "Makerspace"
    case communityCentre = "Community centre"
    case library = "Library"
    case communityCafe = "Community café"
    case repairCafe = "Repair café"
    case communityGarden = "Community garden"
    case youthCulture = "Youth and culture"
    case artStudio = "Art studio"

    public var icon: LucideIcon {
        switch self {
        case .makerspace: return .hammer
        case .communityCentre: return .heartHandshake
        case .library: return .library
        case .communityCafe: return .coffee
        case .repairCafe: return .wrench
        case .communityGarden: return .sprout
        case .youthCulture: return .music
        case .artStudio: return .palette
        }
    }

    public var label: String {
        switch self {
        case .makerspace: return L10n.Spaces.typeMakerspace
        case .communityCentre: return L10n.Spaces.typeCommunityCentre
        case .library: return L10n.Spaces.typeLibrary
        case .communityCafe: return L10n.Spaces.typeCommunityCafe
        case .repairCafe: return L10n.Spaces.typeRepairCafe
        case .communityGarden: return L10n.Spaces.typeCommunityGarden
        case .youthCulture: return L10n.Spaces.typeYouthCulture
        case .artStudio: return L10n.Spaces.typeArtStudio
        }
    }

    /// The type a stored spelling names ("library" → Library).
    public static func of(_ category: String) -> SpaceType? {
        let wanted = category.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return allCases.first { $0.rawValue.lowercased() == wanted }
    }

    /// A known type in the reader's language, anything else as stored.
    public static func label(_ category: String) -> String { of(category)?.label ?? category }

    /// The stored spelling of a known type.
    public static func stored(_ category: String) -> String { of(category)?.rawValue ?? category }

    /// Does a stored type belong to one of the chosen ones? Older spellings count where they mean the
    /// same ("Hackerspace" is a makerspace).
    public static func matches(_ category: String, _ types: Set<String>) -> Bool {
        if types.isEmpty { return true }
        return types.contains(known(category))
    }

    private static func known(_ category: String) -> String {
        if let type = of(category) { return type.rawValue }
        let maker = category.range(of: #"hacker|hack\s*&|maker|fab\s*-?lab"#, options: [.regularExpression, .caseInsensitive])
        return maker == nil ? category : SpaceType.makerspace.rawValue
    }
}

public enum SpaceFacts {
    /// The space's stars, when it has ratings ("4.8 · 213 ratings"); real spaces only count saves ("3 saved").
    public static func stars(_ rating: String) -> String? {
        first(#"^\d[.,]\d(?=\s*(?:·|$))"#, in: rating)
    }

    /// "2.1 km" from "2.1 km away"; nothing when only the city is known.
    public static func distance(_ distance: String) -> String? {
        first(#"^\d[\d.,]*\s?k?m\b"#, in: distance)
    }

    private static func first(_ pattern: String, in text: String) -> String? {
        text.range(of: pattern, options: .regularExpression).map { String(text[$0]) }
    }
}
