import XCTest
@testable import SocialHubKit

// Web counterpart: frontend/src/lib/place-pictures.ts
final class PlacePicturesTests: XCTestCase {
    func testAKindPicksItsPictureAndAnUnknownOneIsAPoint() {
        XCTAssertEqual(PlacePictures.look("cafe").icon, .coffee)
        XCTAssertEqual(PlacePictures.look(" Tram_Stop ").icon, .trainFront)
        XCTAssertEqual(PlacePictures.look("garden").icon, .trees)
        XCTAssertEqual(PlacePictures.look("volcano").icon, .mapPin)
        XCTAssertEqual(PlacePictures.look(nil).icon, .mapPin)
    }

    func testTheStreetsMoveWithTheName() {
        XCTAssertEqual(PlacePictures.shift(""), 0)
        // "ab" is 97 + 98 = 195, "b" is 98: rest 0 and 3.
        XCTAssertEqual(PlacePictures.shift("ab"), 0)
        XCTAssertEqual(PlacePictures.shift("b"), -30)
    }

    func testTheRefinedCircleEndsBehindThePortrait() {
        XCTAssertEqual(ProfileHeaderCircle.refinedPhone.visibleHeight(topOffset: 0), 220)
        XCTAssertEqual(ProfileHeaderCircle.refinedWide.visibleHeight(topOffset: 0), 250)
    }
}
