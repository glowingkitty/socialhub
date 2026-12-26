import XCTest
@testable import SocialHubKit

final class PictureTypeTests: XCTestCase {
    /// The same cases as frontend/tests/unit/type-pictures.spec.ts.
    func testAStoredTypeDecidesThePictureAlsoAnOldOne() {
        let types: [String: PictureType] = [
            "Makerspace": .tech, "Community centre": .community, "Library": .learning, "Community café": .food,
            "Repair café": .crafts, "Community garden": .outdoors, "Youth and culture": .music, "Art studio": .crafts,
            "Hackerspace": .tech, "Fab lab": .tech, "Queer centre": .community, "Party": .community,
        ]
        for (category, type) in types {
            XCTAssertEqual(PictureType.of(category: category, interests: nil), type, category)
        }
    }

    func testWithoutATellingTypeTheFirstTellingTagDecides() throws {
        _ = try SocialHubKitTests.fixtures()
        XCTAssertEqual(PictureType.of(category: "Meetup", interests: ["climbing", "board_games"]), .outdoors)
        XCTAssertEqual(PictureType.of(category: "", interests: ["custom:something"]), .community)
        XCTAssertEqual(PictureType.of(category: "", interests: nil), .community)
    }

    func testEveryPictureHasAnAssetAndAColour() {
        XCTAssertEqual(PictureType.allCases.count, 8)
        XCTAssertEqual(PictureType.food.asset, "type-food")
        XCTAssertEqual(Set(PictureType.allCases.map(\.colour)).count, 8)
    }
}
