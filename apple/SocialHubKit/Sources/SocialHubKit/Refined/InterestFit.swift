// Which interests fit together: once one is chosen, the filter's line shows the chosen ones first, then what
// goes with them, and leaves out the rest (all of them stay in the full list). A fixed list in the app:
// nothing about anyone's choices is used or kept.
// Web counterpart: frontend/src/lib/interest-fit.ts (the numbers are the same)
import Foundation

public enum InterestFit {
    /// The interests the list was made for; every other one follows the closest of them.
    static let anchors = [
        "climbing", "hiking", "camping", "cycling", "swimming", "gym", "outdoors", "photography", "art", "ceramics", "design", "making",
        "board_games", "reading", "cooking", "baking", "gardening", "music"
    ]
    /// fit[a][b]: how well b goes with a, 0 (not at all) to 8.
    static let fit: [[Int]] = [
        [0, 8, 6, 4, 3, 7, 5, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        [6, 0, 7, 5, 3, 0, 8, 4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        [6, 8, 0, 5, 3, 0, 7, 0, 0, 0, 0, 0, 0, 0, 4, 0, 0, 0],
        [4, 8, 5, 0, 3, 7, 6, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        [4, 5, 0, 7, 0, 8, 6, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        [8, 5, 0, 6, 7, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
        [4, 8, 7, 0, 0, 0, 0, 5, 0, 0, 0, 0, 0, 0, 0, 0, 6, 0],
        [0, 5, 0, 0, 0, 0, 7, 0, 8, 0, 6, 0, 0, 0, 0, 0, 0, 4],
        [0, 0, 0, 0, 0, 0, 0, 6, 0, 7, 8, 5, 0, 3, 0, 0, 0, 4],
        [0, 0, 0, 0, 0, 0, 0, 0, 8, 0, 6, 7, 0, 0, 0, 5, 0, 0],
        [0, 0, 0, 0, 0, 0, 0, 7, 8, 5, 0, 6, 0, 4, 0, 0, 0, 0],
        [0, 0, 0, 0, 0, 0, 0, 0, 6, 7, 8, 0, 0, 0, 0, 0, 5, 4],
        [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 5, 0, 8, 7, 0, 0, 6],
        [0, 0, 0, 0, 0, 0, 0, 0, 7, 0, 0, 0, 8, 0, 5, 0, 0, 6],
        [0, 0, 4, 0, 0, 0, 0, 0, 0, 0, 0, 0, 6, 5, 0, 8, 7, 0],
        [0, 0, 0, 0, 0, 0, 0, 0, 0, 7, 0, 0, 5, 0, 8, 0, 6, 0],
        [0, 0, 0, 0, 0, 0, 8, 0, 0, 0, 0, 5, 0, 0, 7, 6, 0, 0],
        [0, 0, 0, 0, 0, 0, 0, 7, 8, 0, 0, 0, 5, 6, 0, 0, 0, 0],
    ]
    /// Two interests of one kind that aren't on the list themselves (bouldering and climbing are).
    static let sameKind = 9
    /// Where an interest off the list belongs. Kinds without a match here only go with their own.
    private static let nearest: [String: String] = [
        "mountaineering": "climbing", "via_ferrata": "climbing", "caving": "climbing", "backpacking": "hiking", "walking": "hiking", "nordic_walking": "hiking", "bushcraft": "camping",
        "mountain_biking": "cycling", "indoor_cycling": "cycling", "triathlon": "cycling", "wild_swimming": "swimming", "scuba_diving": "swimming", "snorkelling": "swimming", "surfing": "swimming",
        "urban_gardening": "gardening", "community_gardens": "gardening", "houseplants": "gardening", "film_photography": "photography", "filmmaking": "photography",
        "graphic_design": "design", "ux_design": "design", "interior_design": "design", "illustration": "art", "bread_baking": "baking", "libraries": "reading",
    ]
    private static let kind: [String: String] = [
        "sports": "gym", "fitness": "gym", "outdoors": "outdoors", "creative": "art", "crafts": "making", "music": "music", "games": "board_games", "food": "cooking",
    ]

    private static func anchor(_ key: String) -> String {
        if anchors.contains(key) { return key }
        let category = Interests.curatedEntry(key)?.category ?? key
        return nearest[key] ?? kind[category] ?? category
    }

    /// How well `other` goes with `chosen`; 0 = not related.
    public static func score(_ chosen: String, _ other: String) -> Int {
        let a = anchor(chosen)
        let b = anchor(other)
        if a == b { return sameKind }
        guard let row = anchors.firstIndex(of: a), let column = anchors.firstIndex(of: b) else { return 0 }
        return fit[row][column]
    }

    /// Chosen first (in the order chosen), then the fitting ones, best first. Nothing chosen: all as given.
    public static func fitting(_ options: [String], chosen: [String]) -> [String] {
        if chosen.isEmpty { return options }
        var scored: [(key: String, index: Int, score: Int)] = []
        for (index, key) in options.enumerated() where !chosen.contains(key) {
            let score = chosen.reduce(0) { $0 + self.score($1, key) }
            if score > 0 { scored.append((key, index, score)) }
        }
        scored.sort { $0.score != $1.score ? $0.score > $1.score : $0.index < $1.index }
        return chosen + scored.map(\.key)
    }
}
