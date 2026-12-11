// Web counterpart: frontend/src/lib/tag-suggestions.ts
import Foundation

public struct TagMatcher: Sendable {
    public static let limit = 5
    public typealias DictionaryLoader = (String) -> [String: [String]]
    private let phrases: [Phrase]
    public let aliases: [String: [String]]
    private let languages: [String]
    private let active: Set<String>
    private let candidates: (@Sendable (String, String) -> [String])?

    private struct Phrase: Sendable {
        let id: String
        let language: String
        let stems: [[String]]
    }

    private static let endings = [
        "en": ["ies", "ing", "es", "s"], "de": ["ern", "en", "er", "es", "e", "n", "s"],
        "es": ["es", "s"], "fr": ["aux", "eux", "s", "x"],
    ]

    public init(preferences: [String], catalog: InterestCatalog = Interests.catalog, load: DictionaryLoader,
                candidates: (@Sendable (String, String) -> [String])? = nil) {
        var languages: [String] = []
        for preference in preferences {
            let code = preference.lowercased().split(separator: "-").first.map(String.init) ?? ""
            if Self.endings[code] != nil, !languages.contains(code) { languages.append(code) }
        }
        self.languages = languages.isEmpty ? ["en"] : languages
        self.candidates = candidates
        let entries = catalog.interests.filter { $0.retired != true }
        let active = Set(entries.map(\.id))
        self.active = active
        var aliases: [String: [String]] = [:]
        self.phrases = self.languages.flatMap { language -> [Phrase] in
            let dictionary = language == "en" ? Dictionary(uniqueKeysWithValues: entries.map { entry in
                (entry.id, [entry.label["en"] ?? ""] + (entry.synonyms["en"] ?? []))
            }) : load(language)
            return dictionary.filter { active.contains($0.key) }.flatMap { id, labels in
                if language != "en" { aliases[id, default: []].append(contentsOf: labels) }
                return labels.compactMap { label in
                    let stems = Self.words(label).map { Self.stems($0, language) }
                    return stems.isEmpty ? nil : Phrase(id: id, language: language, stems: stems)
                }
            }
        }
        self.aliases = aliases
    }

    public func exactAlias(_ value: String) -> String? {
        let key = Interests.fold(value)
        guard !key.isEmpty else { return nil }
        return aliases.keys.sorted().first { id in aliases[id]?.contains(where: { Interests.fold($0) == key }) == true }
    }

    public func matches(title: String, description: String, excluding excluded: Set<String> = []) -> [String] {
        let tokens = Dictionary(uniqueKeysWithValues: languages.map { language in
            (language, (Self.words(title).map { Self.stems($0, language) },
                        Self.words(description).map { Self.stems($0, language) }))
        })
        var scores: [String: Int] = [:]
        for id in candidates?(title, description) ?? [] where active.contains(id) { scores[id] = 1 }
        for phrase in phrases {
            guard let (title, body) = tokens[phrase.language] else { continue }
            let weight = Self.contains(title, phrase.stems) ? 100 : Self.contains(body, phrase.stems) ? 10 : 0
            if weight > 0 { scores[phrase.id] = max(scores[phrase.id, default: 0], weight + min(9, phrase.stems.count)) }
        }
        return scores.filter { !excluded.contains($0.key) }
            .sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .prefix(Self.limit).map(\.key)
    }

    private static func words(_ value: String) -> [String] {
        Interests.fold(value).split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    private static func stems(_ word: String, _ language: String) -> [String] {
        [word] + (endings[language] ?? []).compactMap { ending in
            guard word.hasSuffix(ending) else { return nil }
            let suffix = ending == "ies" ? "y" : ending == "aux" ? "al" : ending == "eux" ? "eu" : ""
            let base = String(word.dropLast(ending.count)) + suffix
            return base.count >= 4 ? base : nil
        }
    }

    private static func contains(_ words: [[String]], _ phrase: [[String]]) -> Bool {
        guard words.count >= phrase.count else { return false }
        return (0...(words.count - phrase.count)).contains { offset in
            phrase.enumerated().allSatisfy { index, stems in
                stems.contains(where: words[offset + index].contains)
            }
        }
    }
}

public struct TagDraft: Sendable {
    public var added: [String] = []
    public var removed: Set<String> = []
    public var matcher: TagMatcher?
    public init() {}

    public func suggested(title: String, description: String) -> [String] {
        let excluded = removed.union(added.map(Interests.matchKey))
        return Array((matcher?.matches(title: title, description: description) ?? [])
            .filter { !excluded.contains($0) }.prefix(max(0, TagMatcher.limit - added.count)))
    }

    public func tags(title: String, description: String) -> [String] {
        added + suggested(title: title, description: description)
    }

    public mutating func add(_ key: String) {
        added.append(key)
        removed.remove(Interests.matchKey(key))
    }

    public mutating func remove(_ key: String) {
        let match = Interests.matchKey(key)
        added.removeAll { Interests.matchKey($0) == match }
        removed.insert(match)
    }
}
