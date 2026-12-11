import SocialHubKit
import XCTest

final class ScrollTopTests: XCTestCase {
    func testOnlyReturningToTheTopRestoresChrome() {
        XCTAssertFalse(ScrollTop.returned(previous: 100, position: 100))
        XCTAssertFalse(ScrollTop.returned(previous: 100, position: 60))
        XCTAssertTrue(ScrollTop.returned(previous: 60, position: 1))
        XCTAssertFalse(ScrollTop.returned(previous: 0, position: 0))
    }

    func testOnlyDownwardMovementCollapsesChrome() {
        XCTAssertFalse(ScrollTop.movedDown(from: 100, to: 50))
        XCTAssertFalse(ScrollTop.movedDown(from: 100, to: 115))
        XCTAssertTrue(ScrollTop.movedDown(from: 100, to: 116))
    }
}
