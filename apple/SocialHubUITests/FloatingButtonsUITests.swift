// Floating buttons follow the bars (owner request 29 Nov 2026): above the tab bar while it shows,
// at the bottom edge while scrolling has hidden the bars, back up with them; the detail screen's
// back button hides and returns with the top bars. One shared offset (ScrollChrome.floatingBottom).
// Screenshots: iphone-light-floating-hidden-profile.
//
// Web counterparts: frontend/tests/flows/bars-offset.spec.ts, components/bars-offset.css.
// These run on simulators only on Marco's Mac, never in the cloud or on the dev server.
import XCTest

final class FloatingButtonsUITests: SocialHubUITestCase {
    private func hideBars(_ app: XCUIApplication, in scroll: XCUIElement) {
        let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: 0.6))
        start.press(forDuration: 0.06, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -200)),
                    withVelocity: .slow, thenHoldForDuration: 0.1)
        XCTAssertTrue(app.buttons["tab-people"].waitForNonExistence(timeout: 3), "bars hide while scrolling")
    }

    private func expectAboveTabBar(_ app: XCUIApplication, _ button: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let bar = app.buttons["tab-people"]
        waitFor(bar, file: file, line: line)
        XCTAssertLessThanOrEqual(button.frame.maxY, bar.frame.minY, "\(button.identifier) clears the tab bar", file: file, line: line)
    }

    private func expectAtEdge(_ app: XCUIApplication, _ button: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        let window = app.windows.firstMatch.frame
        // 10 pt above the safe-area bottom (home indicator ≈ 34 pt on iPhones without a button).
        XCTAssertGreaterThan(button.frame.maxY, window.maxY - 60, "\(button.identifier) at the bottom edge", file: file, line: line)
    }

    func testListAddButtonFollowsTheBars() throws {
        guard device == "iphone" else { throw XCTSkip("Phones: wide screens keep the controls beside the tab bar.") }
        let app = launch(section: "posts")
        let add = app.buttons["add-fab"]
        waitFor(add)
        expectAboveTabBar(app, add)
        hideBars(app, in: app.scrollViews.firstMatch)
        expectAtEdge(app, add)
    }

    func testOwnProfileWriteButtonFollowsTheBars() throws {
        guard device == "iphone" else { throw XCTSkip("Phones only.") }
        let app = launch(section: "posts")
        app.buttons["my-profile"].tap()
        let add = app.buttons["profile-post-add"]
        waitFor(add)
        expectAboveTabBar(app, add)
        hideBars(app, in: app.scrollViews.firstMatch)
        expectAtEdge(app, add)
        snapshot(app, "\(device)-light-floating-hidden-profile")
    }

    func testDetailBackButtonHidesWithTheTopBars() throws {
        guard device == "iphone" else { throw XCTSkip("Phones only.") }
        let app = launch(section: "events")
        app.buttons["event-crafting"].tap()
        let back = app.buttons["breadcrumb"]
        waitFor(back)
        XCTAssertTrue(back.isHittable)
        hideBars(app, in: app.scrollViews.firstMatch)
        XCTAssertFalse(back.isHittable, "the back button leaves with the top bars")
        let options = app.buttons["show-controls"]
        if options.exists { expectAtEdge(app, options) }
    }
}
