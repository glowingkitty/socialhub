// Which drawn picture an event, space or project without one of its own shows.
// Web counterpart: frontend/src/lib/type-pictures.ts (`pictureType`)
import Foundation

extension PictureType {
    /// Interest category (interests/catalog.json) → picture.
    private static let byInterest: [String: PictureType] = [
        "crafts": .crafts, "creative": .crafts, "food": .food, "outdoors": .outdoors, "sports": .outdoors, "fitness": .outdoors,
        "music": .music, "games": .games, "tech": .tech, "learning": .learning, "culture": .learning,
    ]
    /// Behind white words: two of the colours take their picture's darker tone, for contrast.
    public var topicColour: UInt32 {
        switch self {
        case .food: 0xa94f20ff
        case .outdoors: 0x28707aff
        default: colour
        }
    }

    /// The picture a category of the interest catalogue belongs to.
    public static func of(interestCategory: String) -> PictureType { byInterest[interestCategory] ?? .community }
    /// Words in a stored type, in the order they decide: a repair café is about repairing, not coffee.
    private static let byWord: [(words: String, type: PictureType)] = [
        (#"repair|craft|\barts?\b|studio|atelier|werkstatt"#, .crafts),
        (#"maker|makespace|hack|fab\s*-?\s*lab|tech|coding"#, .tech),
        (#"garden|outdoor|\bpark\b|nature|sport|hik|climb"#, .outdoors),
        (#"music|youth|concert|dance"#, .music),
        (#"game|chess"#, .games),
        (#"caf[eé]|food|supper|kitchen|dinner|drink"#, .food),
        (#"librar|learn|book|language|school|museum"#, .learning),
    ]

    /// From the stored type's words, then from the first tag that says something.
    public static func of(category: String, interests: [String]?) -> PictureType {
        for (words, type) in byWord where category.range(of: words, options: [.regularExpression, .caseInsensitive]) != nil {
            return type
        }
        for id in interests ?? [] {
            guard let category = Interests.curatedEntry(id)?.category else { continue }
            if let type = byInterest[category] { return type }
        }
        return .community
    }
}
