import XCTest
@testable import SocialHubKit

final class ProfilePagingTests: XCTestCase {
    func testHorizontalPanLeavesVerticalDiagonalsAndBackEdgeAvailable() {
        XCTAssertFalse(ProfilePaging.acceptsPan(startX: 8, dx: 120, dy: 2))
        XCTAssertFalse(ProfilePaging.acceptsPan(startX: 100, dx: 35, dy: 100))
        XCTAssertFalse(ProfilePaging.acceptsPan(startX: 100, dx: 64, dy: 50))
        XCTAssertTrue(ProfilePaging.acceptsPan(startX: 100, dx: -75, dy: 20))
    }

    func testPagingTracksFingerAndReleasesAtMostOneSectionAway() {
        XCTAssertEqual(ProfilePaging.page(start: 1, travel: -100, width: 400, count: 4), 1.25)
        XCTAssertEqual(ProfilePaging.page(start: 1, travel: 800, width: 400, count: 4), 0)
        XCTAssertEqual(ProfilePaging.page(start: 3, travel: -50, width: 400, count: 4), 3)
        XCTAssertEqual(ProfilePaging.destination(start: 1, travel: 35, velocity: 150, width: 400, count: 4), 1)
        XCTAssertEqual(ProfilePaging.destination(start: 1, travel: 35, velocity: 550, width: 400, count: 4), 0)
        XCTAssertEqual(ProfilePaging.destination(start: 1, travel: 35, velocity: -550, width: 400, count: 4), 1)
        XCTAssertEqual(ProfilePaging.destination(start: 1, travel: -160, velocity: 0, width: 400, count: 4), 2)
        XCTAssertEqual(ProfilePaging.destination(start: 3, travel: -160, velocity: 0, width: 400, count: 4), 3)
    }

    func testBarSelectsClosestLabelEvenWhenLabelsHaveDifferentWidths() {
        let centres: [CGFloat] = [20, 118, 258]
        XCTAssertEqual(ProfilePaging.page(at: 60, centres: centres).rounded(), 0)
        XCTAssertEqual(ProfilePaging.page(at: 80, centres: centres).rounded(), 1)
        XCTAssertEqual(ProfilePaging.page(at: 188, centres: centres), 1.5)
        XCTAssertEqual(ProfilePaging.centre(at: 1.5, centres: centres), 188)
        XCTAssertEqual(ProfilePaging.page(at: 1000, centres: centres), 2)
    }
}
