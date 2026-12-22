// Decodes the demo fixtures exported from the web app (Fixtures/demo.json).
//
// Web counterparts: frontend/src/lib/fixtures.ts (incl. fixtureConnections), population.ts, stickers.ts, emoji.ts,
// places.ts (KNOWN_CITIES), interests/catalog.json (interestCatalog); exported by frontend/scripts/export-apple-fixtures.mjs.
import Foundation

public struct DemoFixtures: Codable, Sendable {
    public var people: [Person]
    public var me: Person
    public var posts: [Post]
    public var events: [EventItem]
    /// Events that are over: the demo's history behind "Past" (web fixtures.ts `pastEvents`).
    public var pastEvents: [EventItem]? = nil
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
    /// The curated interests (docs/specs/interests.md); installed as `Interests.catalog`.
    public var interestCatalog: InterestCatalog? = nil

    public static func decode(_ data: Data) throws -> DemoFixtures {
        let fixtures = try JSONDecoder().decode(DemoFixtures.self, from: data)
        if let catalog = fixtures.interestCatalog, !catalog.interests.isEmpty { Interests.catalog = catalog }
        StickerCatalog.packs = fixtures.stickerPacks
        return fixtures
    }

    /// The reference data only (interest catalog, stickers, emoji, cities, share presets, your own
    /// profile shell): no sample people, posts, events, spaces, chats, projects or population.
    /// The live app starts from this so no dummy content is ever shown (web: `DEMO_FILLER` is
    /// false in the real build).
    public func withoutSampleContent() -> DemoFixtures {
        var copy = self
        copy.people = []
        copy.posts = []
        copy.events = []
        copy.pastEvents = []
        copy.spaces = []
        copy.conversations = []
        copy.projects = []
        copy.population = []
        copy.fixtureConnections = []
        return copy
    }

    /// Loads `demo.json` from a bundle (the app's main bundle in production).
    public static func load(from bundle: Bundle, name: String = "demo") throws -> DemoFixtures {
        let url = bundle.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")
            ?? bundle.url(forResource: name, withExtension: "json")
        guard let url else { throw CocoaError(.fileNoSuchFile) }
        return try decode(Data(contentsOf: url))
    }
}
