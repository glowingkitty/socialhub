// Decodes the demo fixtures exported from the web app (Fixtures/demo.json).
//
// Web counterparts: frontend/src/lib/fixtures.ts (incl. fixtureConnections), population.ts, stickers.ts, emoji.ts,
// places.ts (KNOWN_CITIES); exported by frontend/scripts/export-apple-fixtures.mjs.
import Foundation

public struct DemoFixtures: Codable, Sendable {
    public var people: [Person]
    public var me: Person
    public var posts: [Post]
    public var events: [EventItem]
    public var spaces: [SpaceItem]
    public var conversations: [Conversation]
    public var sharePresets: [SharePreset]
    public var projects: [Project]
    /// 480 fictional people (demo filler, never connections); the demo setting shows the first 24/72/180/480.
    public var population: [Person]
    public var populationOptions: [Int]
    public var stickerPacks: [StickerPack]
    public var emojiCategories: [EmojiCategory]
    public var knownCities: [String: GeoPoint]
    /// Who the fixture people have met among themselves, one [a, b] pair each (web
    /// `fixtureConnections`; mutual connections come only from these, `Mutual.swift`).
    public var fixtureConnections: [[String]]? = nil

    public static func decode(_ data: Data) throws -> DemoFixtures {
        try JSONDecoder().decode(DemoFixtures.self, from: data)
    }

    /// Loads `demo.json` from a bundle (the app's main bundle in production).
    public static func load(from bundle: Bundle, name: String = "demo") throws -> DemoFixtures {
        let url = bundle.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")
            ?? bundle.url(forResource: name, withExtension: "json")
        guard let url else { throw CocoaError(.fileNoSuchFile) }
        return try decode(Data(contentsOf: url))
    }
}
