import XCTest
@testable import SocialHubKit

final class InterestFitTests: XCTestCase {
    func testTheTableIsComplete() {
        XCTAssertEqual(InterestFit.fit.count, InterestFit.anchors.count)
        XCTAssertTrue(InterestFit.fit.allSatisfy { $0.count == InterestFit.anchors.count })
    }

    func testChosenFirstThenWhatFits() {
        let options = ["music", "cycling", "climbing", "hiking", "baking"]
        XCTAssertEqual(InterestFit.fitting(options, chosen: []), options)
        XCTAssertEqual(InterestFit.fitting(options, chosen: ["climbing"]), ["climbing", "hiking", "cycling"])
        XCTAssertEqual(InterestFit.score("climbing", "mountaineering"), InterestFit.sameKind)
        XCTAssertEqual(InterestFit.score("climbing", "music"), 0)
    }
}
