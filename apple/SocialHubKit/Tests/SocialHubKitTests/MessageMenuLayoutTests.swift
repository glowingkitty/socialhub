import Foundation
import XCTest
@testable import SocialHubKit

/// Mirrors frontend/src/lib/message-menu-layout.test.ts.
final class MessageMenuLayoutTests: XCTestCase {
    /// iPhone SE-like visible area (below the header, above the tab bar) and a 15 Pro Max-like one.
    private let small = CGRect(x: 8, y: 60, width: 359, height: 520)
    private let large = CGRect(x: 8, y: 70, width: 414, height: 720)
    private let menu = CGSize(width: 278, height: 420)

    private func assertInside(_ layout: MessageMenuLayout, _ area: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertGreaterThanOrEqual(layout.menu.minY, area.minY - 0.01, file: file, line: line)
        XCTAssertLessThanOrEqual(layout.menu.maxY, area.maxY + 0.01, file: file, line: line)
        XCTAssertGreaterThanOrEqual(layout.preview.minY, area.minY - 0.01, file: file, line: line)
        XCTAssertLessThanOrEqual(layout.preview.maxY, area.maxY + 0.01, file: file, line: line)
        XCTAssertGreaterThanOrEqual(layout.menu.minX, area.minX - 0.01, file: file, line: line)
        XCTAssertLessThanOrEqual(layout.menu.maxX, area.maxX + 0.01, file: file, line: line)
        XCTAssertFalse(layout.menu.intersects(layout.preview.insetBy(dx: 0, dy: 0.5)) && !layout.menu.isEmpty,
                       "menu covers the preview", file: file, line: line)
    }

    func testShortMessageKeepsItsPlaceWithTheMenuBelow() {
        let message = CGRect(x: 16, y: 90, width: 200, height: 44)
        let layout = MessageMenuLayout.place(message: message, menuSize: menu, in: large, own: false, media: false)
        XCTAssertEqual(layout.preview, message)
        XCTAssertFalse(layout.previewClipped)
        XCTAssertEqual(layout.menu.minY, message.maxY + MessageMenuLayout.gap)
        XCTAssertEqual(layout.menu.minX, 16)
        XCTAssertFalse(layout.menuScrolls)
        assertInside(layout, large)
    }

    func testMessageNearTheBottomPutsTheMenuAboveUnmoved() {
        let message = CGRect(x: 100, y: 700, width: 300, height: 60)
        let layout = MessageMenuLayout.place(message: message, menuSize: menu, in: large, own: true, media: false)
        XCTAssertEqual(layout.preview.minY, 700)
        XCTAssertEqual(layout.menu.maxY, 700 - MessageMenuLayout.gap)
        XCTAssertEqual(layout.menu.maxX, message.maxX, accuracy: 0.01)
        assertInside(layout, large)
    }

    func testTheWholeMenuIsVisibleAboveTheTabBar() {
        // A message whose bottom sits under the tab bar: before, the menu was pushed below it.
        let message = CGRect(x: 16, y: 540, width: 300, height: 60)
        let layout = MessageMenuLayout.place(message: message, menuSize: menu, in: small, own: false, media: false)
        XCTAssertFalse(layout.menuScrolls)
        XCTAssertEqual(layout.menu.height, menu.height)
        assertInside(layout, small)
    }

    func testVeryLongTextShowsAFadedPreviewAndTheWholeMenu() {
        let message = CGRect(x: 16, y: -900, width: 300, height: 1600)
        for area in [small, large] {
            let layout = MessageMenuLayout.place(message: message, menuSize: menu, in: area, own: false, media: false)
            XCTAssertTrue(layout.previewClipped)
            XCTAssertEqual(layout.preview.height, (area.height * 0.4).rounded(.down))
            assertInside(layout, area)
            if area == large { XCTAssertFalse(layout.menuScrolls) }
        }
    }

    func testAMenuTallerThanTheRoomScrollsAndStaysInside() {
        let tall = CGSize(width: 278, height: 700)
        let message = CGRect(x: 16, y: 200, width: 300, height: 400)
        let layout = MessageMenuLayout.place(message: message, menuSize: tall, in: small, own: false, media: false)
        XCTAssertTrue(layout.menuScrolls)
        XCTAssertEqual(layout.menu.height, small.height - layout.preview.height - MessageMenuLayout.gap, accuracy: 0.01)
        XCTAssertGreaterThan(layout.menu.height, small.height * 0.55)
        assertInside(layout, small)
    }

    func testMediaOnAWideScreenKeepsTheMenuBeside() {
        let iPad = CGRect(x: 8, y: 70, width: 800, height: 900)
        let photo = CGRect(x: 40, y: 300, width: 260, height: 300)
        let layout = MessageMenuLayout.place(message: photo, menuSize: menu, in: iPad, own: false, media: true)
        XCTAssertEqual(layout.menu.minX, photo.maxX - 10)
        XCTAssertEqual(layout.preview, photo)
        XCTAssertLessThanOrEqual(layout.menu.maxY, iPad.maxY)
    }

    func testLongMediaOnAPhoneStacksInstead() {
        let photo = CGRect(x: 40, y: 100, width: 300, height: 600)
        let layout = MessageMenuLayout.place(message: photo, menuSize: menu, in: small, own: false, media: true)
        XCTAssertTrue(layout.previewClipped)
        assertInside(layout, small)
    }
}
