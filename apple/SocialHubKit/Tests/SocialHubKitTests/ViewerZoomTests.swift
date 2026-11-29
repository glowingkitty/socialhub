// The shared viewer zoom rules (posts and chats). Web: frontend/tests/flows/chat-pinch.spec.ts
import XCTest
@testable import SocialHubKit

final class ViewerZoomTests: XCTestCase {
    func testPinchOutcomesAndDoubleTap() {
        XCTAssertEqual(ViewerZoom.afterPinch(current: 1, magnification: 0.8), .close)
        XCTAssertEqual(ViewerZoom.afterPinch(current: 2, magnification: 0.5), .zoom(1))
        XCTAssertEqual(ViewerZoom.afterPinch(current: 2, magnification: 3), .zoom(4))
        XCTAssertEqual(ViewerZoom.toggled(1), 2.5)
        XCTAssertEqual(ViewerZoom.toggled(2.5), 1)
        let b = ViewerZoom.bounded(x: 500, y: -500, scale: 2, viewport: (400, 800), fitted: (400, 300))
        XCTAssertEqual(b.x, 200)
        XCTAssertEqual(b.y, 0)
    }

    func testOpeningPinchIsHandedOverOnceAndExpires() {
        let now = Date()
        ViewerZoom.handOff(2.2, at: now)
        XCTAssertEqual(ViewerZoom.takeOpening(now: now.addingTimeInterval(0.2)), 2.2)
        XCTAssertNil(ViewerZoom.takeOpening(now: now.addingTimeInterval(0.3)))
        ViewerZoom.handOff(9, at: now)
        XCTAssertEqual(ViewerZoom.takeOpening(now: now), 4)
        ViewerZoom.handOff(2, at: now)
        XCTAssertNil(ViewerZoom.takeOpening(now: now.addingTimeInterval(3)))
    }
}
