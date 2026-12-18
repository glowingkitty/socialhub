import XCTest
@testable import SocialHubKit

final class SpotlightEntryTests: XCTestCase {
    func testNamespacedIdentifiersKeepTheWholeRecordID() throws {
        for kind in [SpotlightEntry.Kind.contact, .imported, .profile, .post, .event, .community] {
            let item = try XCTUnwrap(SpotlightEntry(kind: kind, id: "acct:demo", title: " Example "))
            let route = try XCTUnwrap(SpotlightEntry.route(for: item.identifier))
            XCTAssertEqual(route.kind, kind)
            XCTAssertEqual(route.id, "acct:demo")
            XCTAssertEqual(item.title, "Example")
        }
        XCTAssertNil(SpotlightEntry.route(for: "Chat:123"))
        XCTAssertNil(SpotlightEntry.route(for: "Post:"))
    }

    func testMetadataIsBoundedAndBlankTitlesAreOmitted() throws {
        let item = try XCTUnwrap(SpotlightEntry(kind: .post, id: "test",
                                               title: String(repeating: "🙂", count: 150),
                                               text: String(repeating: "a", count: 600)))
        XCTAssertEqual(item.title.count, 120)
        XCTAssertEqual(item.text.count, 512)
        XCTAssertNil(SpotlightEntry(kind: .profile, id: "test", title: " "))
    }
}
