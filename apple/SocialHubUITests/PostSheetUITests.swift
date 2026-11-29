// Tapping a post pin (owner report 29 Nov 2026): on iPhone the post opens in a bottom sheet that is
// fully in view, with Close top right and swipe down to close; iPad keeps the centred card; the map
// stays behind it. Screenshot: iphone-light-post-sheet.
//
// Web counterparts: frontend/tests/flows/post-sheet.spec.ts, components/PostSheet.tsx.
// These run on simulators only on Marco's Mac, never in the cloud or on the dev server.
import XCTest

final class PostSheetUITests: SocialHubUITestCase {
    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func openPin(_ app: XCUIApplication) -> XCUIElement {
        app.buttons["toggle-map"].tap()
        waitFor(element(app, "posts-map"))
        let pin = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'map-pin-'")).firstMatch
        let cluster = app.buttons["map-cluster"].firstMatch
        if pin.waitForExistence(timeout: 3) { pin.tap() } else { cluster.tap() }
        let sheet = element(app, "post-dialog")
        waitFor(sheet)
        return sheet
    }

    func testPinOpensAFullyVisibleSheetThatCloses() {
        let app = launch(section: "posts")
        let sheet = openPin(app)
        let window = app.windows.firstMatch.frame
        XCTAssertGreaterThanOrEqual(sheet.frame.minY, window.minY)
        XCTAssertLessThanOrEqual(sheet.frame.maxY, window.maxY + 1)
        let close = app.buttons["post-dialog-close"]
        XCTAssertGreaterThan(close.frame.maxX, sheet.frame.maxX - 60)
        XCTAssertLessThan(close.frame.minY, sheet.frame.minY + 60)
        if device == "iphone" {
            XCTAssertEqual(sheet.frame.maxY, window.maxY, accuracy: 2, "a bottom sheet")
            snapshot(app, "\(device)-light-post-sheet")
        } else {
            XCTAssertEqual(sheet.frame.midX, window.midX, accuracy: 2, "a centred card")
        }
        close.tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 2))
        XCTAssertTrue(element(app, "posts-map").exists, "the map stays behind it")
    }

    func testSwipeDownClosesTheSheet() throws {
        guard device == "iphone" else { throw XCTSkip("The bottom sheet is the iPhone layout.") }
        let app = launch(section: "posts")
        let sheet = openPin(app)
        let top = sheet.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02))
        top.press(forDuration: 0.05, thenDragTo: top.withOffset(CGVector(dx: 0, dy: 260)))
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 2))
    }
}
