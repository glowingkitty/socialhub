// i18n-ignore-file: OpenStreetMap's own values, never shown
// A place without a photo shows a coloured piece of map with an icon for its kind.
// Web counterpart: frontend/src/lib/place-pictures.ts
import Foundation

public enum PlacePictures {
    /// The piece of map; the icon stands on a light disc in the block colour.
    public struct Look: Equatable, Sendable {
        public let ground: UInt32
        public let road: UInt32
        public let block: UInt32
        public let icon: LucideIcon
    }

    private static let point = Look(ground: 0x5a4a40, road: 0x756357, block: 0x3f332b, icon: .mapPin)
    /// OpenStreetMap's own values (underscores already spaces).
    private static let looks: [(look: Look, values: [String])] = [
        (Look(ground: 0x8d4b26, road: 0xa7633a, block: 0x6d3518, icon: .coffee), ["cafe", "coffee", "coffee shop", "ice cream", "bakery"]),
        (Look(ground: 0x2f7048, road: 0x43895d, block: 0x1f5334, icon: .trees),
         ["park", "garden", "nature reserve", "playground", "wood", "forest", "beach", "viewpoint", "recreation ground"]),
        (Look(ground: 0x6c3b80, road: 0x855198, block: 0x4f2760, icon: .beer), ["bar", "pub", "biergarten", "nightclub"]),
        (Look(ground: 0x2f5a90, road: 0x4672aa, block: 0x1f406b, icon: .library), ["library", "books", "public bookcase"]),
        (Look(ground: 0x9c3f34, road: 0xb7574a, block: 0x742a22, icon: .utensils), ["restaurant", "fast food", "food court"]),
        (Look(ground: 0x80651f, road: 0x9b7e34, block: 0x5e4912, icon: .shoppingBag),
         ["shop", "supermarket", "mall", "department store", "marketplace", "convenience", "clothes", "kiosk"]),
        (Look(ground: 0x42607e, road: 0x5a7997, block: 0x2c455e, icon: .landmark),
         ["museum", "gallery", "arts centre", "theatre", "cinema", "attraction", "monument", "memorial", "castle", "townhall"]),
        (Look(ground: 0x24707a, road: 0x3a8993, block: 0x155058, icon: .trainFront),
         ["station", "halt", "tram stop", "bus stop", "bus station", "stop", "platform", "subway entrance", "ferry terminal", "aerodrome"]),
    ]

    /// An unknown kind is a point on the map.
    public static func look(_ kind: String?) -> Look {
        let value = (kind ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacingOccurrences(of: "_", with: " ")
        return looks.first { $0.values.contains(value) }?.look ?? point
    }

    /// How far the streets move, from the place's name.
    public static func shift(_ seed: String) -> Double {
        [0, -70, 55, -30, 80][seed.unicodeScalars.reduce(0) { $0 + Int($1.value) } % 5]
    }
}
