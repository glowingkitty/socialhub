// Unit tests of the platform-independent kit. They run
// only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
import XCTest
@testable import SocialHubKit

final class SocialHubKitTests: XCTestCase {
    static func fixtures() throws -> DemoFixtures {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("SocialHub/Resources/Fixtures/demo.json")
        return try DemoFixtures.decode(Data(contentsOf: url))
    }

    func testFixturesDecodeTheWebDemoData() throws {
        let fixtures = try Self.fixtures()
        XCTAssertEqual(fixtures.me.name, "Alex")
        XCTAssertEqual(fixtures.population.count, 480)
        XCTAssertTrue(fixtures.people.contains { $0.id == "marco" && $0.closeFriend == true })
        XCTAssertTrue(fixtures.posts.contains { $0.location?.label == "xHain Hack & Makespace" })
        XCTAssertEqual(fixtures.stickerPacks.map(\.id).sorted(), ["garden", "hello", "makers"])
    }

    /// Same values as the web `rank()` in frontend/src/lib/circles.ts (computed with node).
    func testCircleOrderMatchesTheWebHash() {
        XCTAssertEqual(CircleOrder.rank("marco", seed: "fixed-seed"), 1_820_952_161)
        XCTAssertEqual(CircleOrder.rank("example-person-1", seed: "fixed-seed"), 4_277_135_003)
        XCTAssertEqual(CircleOrder.rank("lena", seed: "2f0c"), 68_580_388)
    }

    func testPeopleGroupsSplitCitiesByRelationship() throws {
        let fixtures = try Self.fixtures()
        let grouper = ListGrouper(knownCities: fixtures.knownCities)
        let people = fixtures.people.filter { $0.connected && $0.currentCity != nil }
        let groups = grouper.groupByPlace(.people, items: people, placeOf: { Placed(city: $0.currentCity ?? nil) },
                                          here: "Berlin", tierOf: { $0.isCloseFriend ? .close : .met })
        XCTAssertEqual(groups.first?.heading, ListHeading(kicker: "Close friends nearby", title: "Berlin"))
        XCTAssertEqual(groups.dropFirst().first?.heading, ListHeading(kicker: "People you've met nearby", title: "Berlin"))
        XCTAssertEqual(groups.first(where: { $0.city == "Potsdam" })?.heading?.kicker, "Close friends around")
    }

    func testDemoDatesMatchTheWebParser() {
        let today = ListGrouper.demoToday
        XCTAssertEqual(ListGrouper.postDate("2 min ago", now: today), today.addingTimeInterval(-120))
        let event = ListGrouper.eventDate("Fri, Oct 23", time: "18:00–21:00")!
        XCTAssertEqual(Calendar(identifier: .gregorian).component(.hour, from: event), 18)
        let groups = ListGrouper.groupByUpcoming([event], dateOf: { $0 })
        XCTAssertEqual(groups.first?.heading?.title, "Today")
    }

    func testAssetNamesMatchTheExportScript() {
        XCTAssertEqual(AssetName.forWebPath("/images/marco.jpg"), "photo-marco")
        XCTAssertEqual(AssetName.forWebPath("/images/demo-posts/ink-in-motion.jpg"), "photo-demo-posts-ink-in-motion")
        XCTAssertEqual(AssetName.forWebPath("/stickers/hello/wave.svg"), "sticker-hello-wave")
        XCTAssertEqual(AssetName.forWebPath("/figma/people-imgGroup.svg"), "figma-people-imgGroup")
        XCTAssertNil(AssetName.forWebPath("/media/studio-moment.mp4"))
        XCTAssertNil(AssetName.forWebPath("/media/demo-posts/ink-in-motion.mp4"))
    }

    func testExpandedPostFixturesMergeWithSavedReactions() throws {
        let fixtures = try Self.fixtures()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = LocalFixtureRepository(fixtures: fixtures, directory: directory)
        var saved = DemoState(fixtures: fixtures)
        saved.posts.removeAll { $0.id.hasPrefix("demo-post-") }
        let index = try XCTUnwrap(saved.posts.firstIndex { $0.id == "craft-night" })
        saved.posts[index].liked = true
        saved.posts[index].likes = 99
        try repository.save(saved)

        let restored = repository.loadState()
        XCTAssertEqual(restored.posts.prefix(saved.posts.count).map(\.id), saved.posts.map(\.id))
        XCTAssertEqual(restored.posts.count, fixtures.posts.count)
        XCTAssertEqual(Set(restored.posts.map(\.id)), Set(fixtures.posts.map(\.id)))
        XCTAssertEqual(restored.posts[index], saved.posts[index])
        let demoMedia = restored.posts.filter { $0.image?.contains("demo-posts/") == true }
        XCTAssertEqual(demoMedia.count, 38)
        XCTAssertEqual(demoMedia.filter { $0.video != nil }.count, 10)
    }
}
