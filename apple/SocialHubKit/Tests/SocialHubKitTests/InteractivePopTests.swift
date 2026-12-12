import XCTest
@testable import SocialHubKit

/// The back swipe's geometry (web tests/unit/edge-swipe.spec.ts, same cases).
final class InteractivePopTests: XCTestCase {
    func testCommitsPastHalfOrOnAFlick() {
        XCTAssertFalse(InteractivePop.commits(translation: 150, velocity: 0, width: 400))
        XCTAssertTrue(InteractivePop.commits(translation: 201, velocity: 0, width: 400))
        XCTAssertTrue(InteractivePop.commits(translation: 60, velocity: 800, width: 400))
        XCTAssertFalse(InteractivePop.commits(translation: 300, velocity: -400, width: 400))
        XCTAssertFalse(InteractivePop.commits(translation: 0, velocity: 900, width: 400))
    }

    func testPageBehindSlidesInWithParallax() {
        XCTAssertEqual(InteractivePop.behindOffset(drag: 0, width: 400), -120, accuracy: 0.001)
        XCTAssertEqual(InteractivePop.behindOffset(drag: 200, width: 400), -60, accuracy: 0.001)
        XCTAssertEqual(InteractivePop.behindOffset(drag: 500, width: 400), 0, accuracy: 0.001)
        XCTAssertEqual(InteractivePop.progress(drag: 100, width: 400), 0.25, accuracy: 0.001)
    }
}
