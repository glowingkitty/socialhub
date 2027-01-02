// What someone likes, tapped as pictures on Home ("Find people and things to do near you") or chosen in
// Home's filter menu. Each picture stands for interests of the one catalogue (Interests.swift). Kept sealed
// on this device and never sent: the public lists arrive whole and are filtered here.
//
// Web counterpart: frontend/src/lib/home/picks.ts
import Foundation

public struct HomePick: Codable, Equatable, Sendable {
    public var category: String
    public var interests: [String]
    /// The finer topics chosen instead of the whole picture; `interests` are then exactly these.
    public var topics: [String]?
    public var tile: PictureType? { PictureType(rawValue: category) }

    public init(_ tile: PictureType, topics: [String] = []) {
        category = tile.rawValue
        interests = topics.isEmpty ? HomePicks.interests(of: tile) : topics
        self.topics = topics.isEmpty ? nil : topics
    }

    var json: JSONValue { ["category": .string(category), "interests": .array(interests.map(JSONValue.string))] }
}

public enum HomePicks {
    public static let storageKey = "socialhub-home-picks-v1"
    /// The pictures in the order of the board.
    public static let tiles: [PictureType] = [.games, .crafts, .outdoors, .music, .food, .tech, .learning, .community]
    /// The interests that say the same as their picture.
    private static let whole: Set<String> = ["crafts", "outdoors", "music", "food", "technology"]

    static func interests(of tile: PictureType) -> [String] {
        Interests.categories().filter { PictureType.of(interestCategory: $0.id) == tile }.flatMap { Interests.categoryInterests($0.id) }
    }

    /// What may stand in the row "Crafts: what exactly?"; the plan keeps those found near the city.
    public static func topicChoices() -> JSONValue {
        .array(tiles.map { tile in
            ["category": .string(tile.rawValue),
             "interests": .array(interests(of: tile).filter { !whole.contains($0) }.map(JSONValue.string))]
        })
    }

    public static func make(_ chosen: [PictureType], topics: [PictureType: [String]] = [:]) -> [HomePick] {
        tiles.filter(chosen.contains).map { HomePick($0, topics: topics[$0] ?? []) }
    }

    /// A picture counts once, or once for each finer topic chosen in it.
    public static func count(_ picks: [HomePick]) -> Int { picks.reduce(0) { $0 + max(1, $1.topics?.count ?? 0) } }
    public static func topics(_ picks: [HomePick]) -> [PictureType: [String]] {
        var out: [PictureType: [String]] = [:]
        for pick in picks { if let tile = pick.tile { out[tile] = pick.topics ?? [] } }
        return out
    }

    public static func load(_ prefs: PrivatePrefs = .shared) -> [HomePick] {
        guard let data = prefs.data(forKey: storageKey), let picks = try? JSONDecoder().decode([HomePick].self, from: data) else { return [] }
        return picks.filter { $0.tile != nil }
    }

    public static func save(_ picks: [HomePick], _ prefs: PrivatePrefs = .shared) {
        if picks.isEmpty { prefs.removeObject(forKey: storageKey) } else { prefs.set(try? JSONEncoder().encode(picks), forKey: storageKey) }
    }
}
