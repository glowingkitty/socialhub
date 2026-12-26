import XCTest
@testable import SocialHubKit

final class RefinedShareLayoutTests: XCTestCase {
    func testThePhoneShowsTheCodeAsLargeAsTheBoard() {
        let layout = RefinedShareLayout(width: 390, height: 844, meeting: true)
        XCTAssertEqual(layout.square, 342)
        XCTAssertEqual(layout.above, 16)
        XCTAssertTrue(!layout.beside)
    }

    func testEverythingFitsIntoTheWindow() {
        for (width, height) in [(375.0, 667.0), (390, 844), (820, 1180), (1440, 900)] {
            for pending in [false, true] {
                let layout = RefinedShareLayout(width: width, height: height, safeTop: 20, meeting: true, pending: pending)
                let extra = 64 + layout.gap + (pending ? 44 + layout.gap : 0)
                let used = layout.above + 52 + layout.lead + layout.square + 34 + 60 + 2 * layout.gap + extra + layout.below
                XCTAssertTrue(used <= height)
            }
        }
    }

    func testAPhoneOnItsSidePutsTheCodeOnTheLeft() {
        let layout = RefinedShareLayout(width: 844, height: 390)
        XCTAssertTrue(layout.beside)
        XCTAssertEqual(layout.square, 290)
    }
}
