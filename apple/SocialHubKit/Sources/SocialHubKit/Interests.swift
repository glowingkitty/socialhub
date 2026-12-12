// Interests (docs/specs/interests.md): the curated catalog, search with synonyms, custom tags,
// and the on-device comparisons (shared with you, filters, the secondary sort signal).
//
// An interest in the UI is a key: the curated id (`climbing`) or `custom:<text>` for a person's
// own tag. Everything here runs on the device; private interests never leave it unencrypted.
// The catalog comes from `demo.json` (`interestCatalog`, exported from the web's
// `lib/interests/catalog.json`); decoding the fixtures installs it (`Interests.catalog`).
//
// Web counterparts: frontend/src/lib/interests.ts (tests: frontend/tests/unit/interests.spec.ts,
// mirrored case for case in SocialHubKitTests/InterestsTests.swift),
// frontend/src/lib/backend/fixtures.ts (the demo check), frontend/src/lib/backend/errors.ts
import Foundation

// MARK: Catalog

public struct InterestCategory: Codable, Hashable, Sendable {
    public var id: String
    public var label: [String: String]
}

public struct CatalogInterest: Codable, Hashable, Sendable {
    public var id: String
    public var category: String
    public var label: [String: String]
    public var synonyms: [String: [String]]
    public var retired: Bool?
}

/// The curated catalog with its lookups (built once when decoded).
public struct InterestCatalog: Codable, Sendable {
    public var version: Int
    public var locales: [String]
    public var categories: [InterestCategory]
    public var interests: [CatalogInterest]

    let byId: [String: CatalogInterest]
    let categoryById: [String: InterestCategory]
    /// Folded label or synonym (any locale) → curated id; the first entry wins.
    let exact: [String: String]

    enum CodingKeys: String, CodingKey { case version, locales, categories, interests }

    public init(version: Int = 1, locales: [String] = ["en"], categories: [InterestCategory] = [], interests: [CatalogInterest] = []) {
        self.version = version
        self.locales = locales
        self.categories = categories
        self.interests = interests
        var byId: [String: CatalogInterest] = [:]
        for entry in interests where byId[entry.id] == nil { byId[entry.id] = entry }
        self.byId = byId
        var categoryById: [String: InterestCategory] = [:]
        for category in categories where categoryById[category.id] == nil { categoryById[category.id] = category }
        self.categoryById = categoryById
        var exact: [String: String] = [:]
        for entry in interests where entry.retired != true {
            let names = entry.label.keys.sorted().compactMap { entry.label[$0] }
                + entry.synonyms.keys.sorted().flatMap { entry.synonyms[$0] ?? [] }
            for name in names {
                let key = Interests.fold(name)
                if exact[key] == nil { exact[key] = entry.id }
            }
        }
        self.exact = exact
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(version: try container.decodeIfPresent(Int.self, forKey: .version) ?? 1,
                  locales: try container.decodeIfPresent([String].self, forKey: .locales) ?? ["en"],
                  categories: try container.decodeIfPresent([InterestCategory].self, forKey: .categories) ?? [],
                  interests: try container.decodeIfPresent([CatalogInterest].self, forKey: .interests) ?? [])
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(version, forKey: .version)
        try container.encode(locales, forKey: .locales)
        try container.encode(categories, forKey: .categories)
        try container.encode(interests, forKey: .interests)
    }
}

/// The installed catalog (set when the fixtures are decoded; empty until then).
private final class CatalogBox: @unchecked Sendable {
    let lock = NSLock()
    var catalog = InterestCatalog()
    var locale = "en"
}

// MARK: Own interests

/// Public: on the public profile for everyone. Private: in the end-to-end encrypted private
/// profile, only for people the owner has met.
public enum InterestVisibility: String, Codable, Hashable, Sendable {
    case `public`, `private`
}

/// One of your interests and who may see it (web `OwnInterest`).
public struct OwnInterest: Codable, Hashable, Sendable {
    public var key: String
    public var visibility: InterestVisibility
    public init(key: String, visibility: InterestVisibility) {
        self.key = key
        self.visibility = visibility
    }
}

/// What a viewer sees of one interest (web `visibleInterests` items).
public struct VisibleInterest: Hashable, Sendable {
    public var key: String
    public var isPrivate: Bool
    public init(key: String, isPrivate: Bool) {
        self.key = key
        self.isPrivate = isPrivate
    }
}

/// A search hit; `via` is the synonym that matched when it wasn't the label.
public struct InterestMatch: Hashable, Sendable {
    public var id: String
    public var via: String?
    public init(id: String, via: String? = nil) {
        self.id = id
        self.via = via
    }
}

/// The guidelines check of a custom tag (the server asks the guidelines model; the demo uses
/// `Interests.demoTagCheck`). Web `TagCheck`.
public enum TagCheck: Equatable, Sendable {
    /// Allowed: either a curated id (the text was a curated label or synonym) or the checked tag.
    case ok(curated: String?, tag: String?)
    case rejected(reason: String, strike: Bool)
}

public enum Interests {
    public static let gatheringSuggestions = ["outdoors", "music", "design", "cycling", "gardening", "repair"]
    /// At most this many curated interests and custom tags per person (public and private together).
    public static let maxInterests = 30
    public static let maxCustomTags = 5
    /// Curated tags on one event or space.
    public static let maxGatheringInterests = 5
    public static let customPrefix = "custom:"

    private static let box = CatalogBox()

    /// The installed catalog (DemoFixtures.decode installs the exported one).
    public static var catalog: InterestCatalog {
        get { box.lock.withLock { box.catalog } }
        set { box.lock.withLock { box.catalog = newValue } }
    }

    /// The UI language for labels (English until more locales are added to the catalog).
    public static func setLocale(_ value: String) {
        let known = catalog.locales.contains(value)
        box.lock.withLock { box.locale = known ? value : "en" }
    }
    static var locale: String { box.lock.withLock { box.locale } }

    // Labels come from the message catalog (`interests.name<Id>`, `interests.category<Id>`, the same
    // keys as web `interests.ts`); the English in the catalog JSON is the source and the fallback.
    static func pascal(_ id: String) -> String {
        id.split(separator: "_").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined()
    }
    public static func messageKey(_ id: String) -> String { "interests.name" + pascal(id) }
    public static func categoryMessageKey(_ id: String) -> String { "interests.category" + pascal(id) }
    static func text(_ entry: CatalogInterest) -> String { L10n.string(messageKey(entry.id), entry.label["en"] ?? "") }
    static func text(_ category: InterestCategory) -> String { L10n.string(categoryMessageKey(category.id), category.label["en"] ?? "") }
    /// Search words: English synonyms, plus the English label when the UI shows a translation.
    static func words(_ entry: CatalogInterest) -> [String] {
        let english = entry.label["en"] ?? ""
        return (entry.synonyms["en"] ?? []) + (!english.isEmpty && english != text(entry) ? [english] : [])
    }

    /// Lowercase, accents removed, whitespace collapsed: how labels, synonyms and tags are compared.
    public static func fold(_ value: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in value.decomposedStringWithCompatibilityMapping.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .nonspacingMark, .spacingMark, .enclosingMark: continue
            default: scalars.append(scalar)
            }
        }
        return String(scalars).lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    public static func isCustom(_ key: String) -> Bool { key.hasPrefix(customPrefix) }
    public static func customKey(_ tag: String) -> String { customPrefix + tag }
    public static func customText(_ key: String) -> String { String(key.dropFirst(customPrefix.count)) }
    public static func curatedEntry(_ id: String) -> CatalogInterest? { catalog.byId[id] }

    /// What a chip shows: the curated label, or the person's own tag. Unknown ids show nothing.
    public static func label(_ key: String) -> String {
        if isCustom(key) { return customText(key) }
        return catalog.byId[key].map { text($0) } ?? ""
    }

    public static func categoryLabel(_ id: String) -> String {
        catalog.categoryById[id].map { text($0) } ?? ""
    }

    /// The picker's category row, in catalog order.
    public static func categories() -> [(id: String, label: String)] {
        catalog.categories.map { ($0.id, text($0)) }
    }

    static func compare(_ a: String, _ b: String) -> ComparisonResult {
        a.compare(b, options: [], range: nil, locale: L10n.locale)
    }

    /// The pickable entries of one category, A–Z.
    public static func categoryInterests(_ category: String) -> [String] {
        catalog.interests.filter { $0.category == category && $0.retired != true }
            .map { ($0.id, text($0)) }
            .enumerated()
            .sorted { lhs, rhs in
                let order = compare(lhs.element.1, rhs.element.1)
                return order == .orderedSame ? lhs.offset < rhs.offset : order == .orderedAscending
            }
            .map(\.element.0)
    }

    /// The comparison key: curated ids as they are, custom tags by folded text.
    public static func matchKey(_ key: String) -> String {
        isCustom(key) ? customPrefix + fold(customText(key)) : key
    }

    static func splitWords(_ value: String) -> [Substring] {
        value.split(whereSeparator: { $0.isWhitespace || $0 == "-" || $0 == "/" || $0 == "&" })
    }

    /// Search the catalog by label and synonyms: exact matches first, then words starting with the
    /// query, then anywhere in a word; A–Z inside each group. Retired entries are never offered.
    public static func search(_ query: String, limit: Int = 12) -> [InterestMatch] {
        let q = fold(query)
        guard !q.isEmpty else { return [] }
        var scored: [(id: String, score: Int, via: String?, label: String, order: Int)] = []
        for entry in catalog.interests where entry.retired != true {
            let label = text(entry)
            var best: (score: Int, via: String?)?
            let names = [(label, false)] + words(entry).map { ($0, true) }
            for (name, synonym) in names {
                let folded = fold(name)
                let score: Int
                if folded == q { score = 0 }
                else if folded.hasPrefix(q) { score = 1 }
                else if splitWords(folded).contains(where: { $0.hasPrefix(q) }) { score = 2 }
                else if q.utf16.count >= 3 && folded.contains(q) { score = 3 }
                else { continue }
                // The label wins over a synonym of the same rank.
                let rank = score * 2 + (synonym ? 1 : 0)
                if best == nil || rank < best!.score { best = (rank, synonym ? name : nil) }
            }
            if let best { scored.append((entry.id, best.score, best.via, label, scored.count)) }
        }
        return scored.sorted { a, b in
            if a.score != b.score { return a.score < b.score }
            let order = compare(a.label, b.label)
            return order == .orderedSame ? a.order < b.order : order == .orderedAscending
        }.prefix(limit).map { InterestMatch(id: $0.id, via: $0.via) }
    }

    /// A typed text that is a curated label or synonym (case- and accent-insensitive).
    public static func curatedFor(_ value: String) -> String? {
        let folded = fold(value)
        if let found = catalog.exact[folded] { return found }
        // A translated label typed in the UI language.
        return catalog.interests.first { $0.retired != true && fold(text($0)) == folded }?.id
    }

    /// Trim and collapse spaces; the shape every client and the server use for a custom tag.
    public static func normalizeTag(_ value: String) -> String {
        value.precomposedStringWithCanonicalMapping.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func isLetterOrNumber(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .decimalNumber, .letterNumber, .otherNumber: true
        default: false
        }
    }

    static func isMark(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .nonspacingMark, .spacingMark, .enclosingMark: true
        default: false
        }
    }

    static let tagPunctuation: Set<Unicode.Scalar> = [" ", "&", "'", "\u{2019}", "-", "+", ".", "#", "/"]

    /// Why a custom tag can't be used as typed (before the guidelines check), or "" when it can.
    public static func tagProblem(_ value: String) -> String {
        let tag = normalizeTag(value)
        let scalars = Array(tag.unicodeScalars)
        if scalars.count < 2 { return L10n.Interests.tagTooShort }
        if scalars.count > 40 { return L10n.Interests.tagTooLong }
        let valid = isLetterOrNumber(scalars[0]) && scalars.dropFirst().allSatisfy {
            isLetterOrNumber($0) || isMark($0) || tagPunctuation.contains($0)
        }
        return valid ? "" : L10n.Interests.tagInvalidCharacters
    }

    // MARK: People

    /// Your interests (public first) from your own profile.
    public static func ownInterests(_ me: Person) -> [OwnInterest] {
        me.interests.map { OwnInterest(key: $0, visibility: .public) }
            + (me.privateInterests ?? []).map { OwnInterest(key: $0, visibility: .private) }
    }

    /// The list split back into the profile's public and private fields.
    public static func split(_ list: [OwnInterest]) -> (interests: [String], privateInterests: [String]) {
        (list.filter { $0.visibility == .public }.map(\.key), list.filter { $0.visibility == .private }.map(\.key))
    }

    /// What a viewer sees of a person's interests: their public ones and, for people the viewer has
    /// met (a connection), their private ones. Your own profile shows both unless it is the public view.
    public static func visible(_ person: Person, own: Bool = false, publicView: Bool = false, met: Bool = false) -> [VisibleInterest] {
        var out = person.interests.filter { !label($0).isEmpty }.map { VisibleInterest(key: $0, isPrivate: false) }
        if publicView || !(own || met) { return out }
        var seen = Set(out.map { matchKey($0.key) })
        for key in person.privateInterests ?? [] {
            guard !label(key).isEmpty, !seen.contains(matchKey(key)) else { continue }
            seen.insert(matchKey(key))
            out.append(VisibleInterest(key: key, isPrivate: true))
        }
        return out
    }

    /// Every interest key a person shows the viewer (for filters and comparisons).
    public static func keys(of person: Person, met: Bool) -> [String] {
        visible(person, met: met).map(\.key)
    }

    /// The viewer's own interests (public and private) as comparison keys.
    public static func ownMatchKeys(_ me: Person) -> Set<String> {
        Set(ownInterests(me).map { matchKey($0.key) })
    }

    /// Is this interest also one of yours? (Compared on this device only.)
    public static func isShared(_ key: String, _ mine: Set<String>) -> Bool {
        mine.contains(matchKey(key))
    }

    /// How many of a person's visible interests you share: the secondary sort signal.
    public static func sharedCount(_ person: Person, _ mine: Set<String>, met: Bool) -> Int {
        Set(keys(of: person, met: met).map(matchKey).filter { mine.contains($0) }).count
    }

    /// Any selected interest matches (filters in People, Events and Spaces).
    public static func matches(_ keys: [String]?, _ selected: [String]) -> Bool {
        guard !selected.isEmpty else { return true }
        let have = Set((keys ?? []).map(matchKey))
        return selected.contains { have.contains(matchKey($0)) }
    }

    /// The filter options for a list: every interest its items show, yours first, then A–Z. Custom
    /// tags with the same folded text are one option.
    public static func options(_ lists: [[String]?], mine: Set<String>) -> [String] {
        var seen = Set<String>()
        var options: [String] = []
        for key in lists.compactMap({ $0 }).flatMap({ $0 }) where !key.isEmpty && !label(key).isEmpty {
            if seen.insert(matchKey(key)).inserted { options.append(key) }
        }
        return options.enumerated().sorted { lhs, rhs in
            let a = lhs.element, b = rhs.element
            let sa = isShared(a, mine), sb = isShared(b, mine)
            if sa != sb { return sa }
            let order = compare(label(a), label(b))
            return order == .orderedSame ? lhs.offset < rhs.offset : order == .orderedAscending
        }.map(\.element)
    }

    /// Stable reorder inside one circle section: more shared interests first, ties keep the given
    /// order. Never moves items between sections (callers apply it per section).
    public static func bySharedInterests<T>(_ items: [T], score: (T) -> Int) -> [T] {
        items.enumerated().map { (item: $0.element, index: $0.offset, score: score($0.element)) }
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index }
            .map(\.item)
    }

    /// Add an interest to your list (deduplicated), or why it can't be added.
    public static func add(_ list: [OwnInterest], key: String, visibility: InterestVisibility) -> (list: [OwnInterest], problem: String?) {
        if list.contains(where: { matchKey($0.key) == matchKey(key) }) { return (list, nil) }
        if isCustom(key) && list.filter({ isCustom($0.key) }).count >= maxCustomTags {
            return (list, L10n.Interests.tooManyCustomTags(count: maxCustomTags))
        }
        if !isCustom(key) && list.filter({ !isCustom($0.key) }).count >= maxInterests {
            return (list, L10n.Interests.tooManyInterests(count: maxInterests))
        }
        return (list + [OwnInterest(key: key, visibility: visibility)], nil)
    }

    // MARK: Wire shape

    /// The wire shape (`{ids, custom}`) of a list of keys.
    public static func toWire(_ keys: [String]) -> (ids: [String], custom: [String]) {
        (keys.filter { !isCustom($0) }, keys.filter(isCustom).map(customText))
    }

    public static func wireJSON(_ keys: [String]) -> JSONValue {
        let wire = toWire(keys)
        return ["ids": .array(wire.ids.map(JSONValue.string)), "custom": .array(wire.custom.map(JSONValue.string))]
    }

    /// Keys from a `{ids, custom}` value: unknown ids and bad tags are dropped.
    public static func fromWire(_ value: JSONValue) -> [String] {
        guard value.object != nil else { return [] }
        let ids = (value["ids"].array ?? []).compactMap(\.string).filter { catalog.byId[$0] != nil }
        let custom = (value["custom"].array ?? []).compactMap(\.string).filter { tagProblem($0).isEmpty }
        return ids + custom.map(customKey)
    }

    // MARK: Filters (People, Events, Spaces)

    /// The number on the filter button: the section's own filter (relationship, Going, Saved)
    /// when it is not All, plus each selected interest (web `activeCount`).
    public static func filterCount(sectionFilterOn: Bool, interests: [String]) -> Int {
        (sectionFilterOn ? 1 : 0) + interests.count
    }

    /// Select or unselect an option (compared by match key).
    public static func toggle(_ key: String, in selected: [String]) -> [String] {
        selected.contains(where: { matchKey($0) == matchKey(key) })
            ? selected.filter { matchKey($0) != matchKey(key) }
            : selected + [key]
    }

    // MARK: The demo check

    private static let demoBlocked: [(NSRegularExpression, Int)] = [
        (#"\b(kill|murder|shoot(ing)? people|beat(ing)? up|gore|beheading)\b"#, 0),
        (#"\b(nazi|white power|subhuman|exterminat)"#, 1),
        (#"\b(child|minor|teen|underage)s?\b.*\b(sex|nude|porn)|\b(sex|nude|porn)\b.*\b(child|minor|teen|underage)s?\b"#, 2),
        (#"\b(porn|xxx|nude pics|fetish)\b"#, 3),
        (#"\b(selling|buy|dealing)\b.*\b(drugs|cocaine|meth|guns)\b"#, 4),
    ].map { (try! NSRegularExpression(pattern: $0.0, options: [.caseInsensitive]), $0.1) }

    /// Why the demo check refused a tag (web `DEMO_BLOCKED`, same messages).
    static func demoReason(_ index: Int) -> String {
        switch index {
        case 0: L10n.Interests.tagRejectedViolence
        case 1: L10n.Interests.tagRejectedHate
        case 2: L10n.Interests.tagRejectedMinors
        case 3: L10n.Interests.tagRejectedSexual
        default: L10n.Interests.tagRejectedTrade
        }
    }

    /// The fixture demo's stand-in for the server's guidelines check of a custom tag (the live
    /// build asks the server). It rejects a few test phrases so the flow can be tried offline.
    public static func demoTagCheck(_ tag: String) -> (ok: Bool, reason: String?) {
        let range = NSRange(tag.startIndex..., in: tag)
        for (pattern, why) in demoBlocked where pattern.firstMatch(in: tag, range: range) != nil {
            return (false, demoReason(why))
        }
        return (true, nil)
    }

    /// The fixture build's whole check (web fixtures.ts `interests.check`): a curated text is that
    /// interest, else the demo stand-in decides.
    public static func fixtureCheck(_ tag: String) -> TagCheck {
        if let curated = curatedFor(tag) { return .ok(curated: curated, tag: nil) }
        let result = demoTagCheck(tag)
        return result.ok ? .ok(curated: nil, tag: normalizeTag(tag)) : .rejected(reason: result.reason ?? "", strike: false)
    }

    // MARK: Errors

    /// A friendly sentence for a failed check or save (the interest codes are in `CoreErrors`,
    /// same table as web backend/errors.ts); a plain sentence thrown by the app shows as it is.
    public static func errorText(_ error: Error, fallback: String) -> String {
        if let error = error as? InterestError { return error.message }
        return CoreErrors.message(error, fallback: fallback)
    }
}

/// A sentence the app shows as it is (web `throw new Error("…")`).
public struct InterestError: Error, Equatable, Sendable {
    public var message: String
    public init(_ message: String) { self.message = message }
}
