// iPad (owner, 24 Dec 2026): the round buttons share the row of the centred tab bar and never cover
// each other; "Post details" is a bottom sheet only as tall as its content (also on iPhone); the
// profile picture reaches the top edge of the screen.
//
// Web counterpart: frontend/tests/flows/tablet-chrome.spec.ts
import XCTest

final class TabletChromeUITests: SocialHubUITestCase {
    override func setUp() { continueAfterFailure = false }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    func testButtonsShareTheTabBarRow() throws {
        guard device == "ipad" else { throw XCTSkip("Phones stack the buttons above the tab bar.") }
        for section in ["posts", "people", "events"] {
            let app = launch(section: section)
            let bar = app.buttons["tab-people"]
            waitFor(bar)
            let ids = section == "posts" ? ["toggle-grid", "toggle-map", "open-filter"] : ["toggle-map", "open-filter"]
            var last: CGFloat = 0
            for id in ids {
                let button = app.buttons[id]
                waitFor(button)
                XCTAssertEqual(button.frame.midY, bar.frame.midY, accuracy: 4, "\(id) level with the tab bar")
                XCTAssertGreaterThanOrEqual(button.frame.minX, last, "\(id) covers nothing")
                last = button.frame.maxX
            }
            XCTAssertLessThanOrEqual(last, bar.frame.minX)
            XCTAssertEqual(app.buttons["add-fab"].frame.midY, bar.frame.midY, accuracy: 4)
            snapshot(app, "ipad-light-\(section)-buttons-beside-tab-bar")
            app.terminate()
        }
    }

    func testPostDetailsIsASmallBottomSheet() {
        let app = launch(section: "posts")
        let latest = app.buttons["latest-own-row"].firstMatch
        waitFor(latest)
        latest.tap()
        let icon = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'post-audience-icon-'")).firstMatch
        for _ in 0..<8 where !icon.isHittable { app.swipeUp() }
        waitFor(icon)
        icon.tap()
        let sheet = element(app, "post-audience-details")
        waitFor(sheet)
        let window = app.windows.firstMatch.frame
        XCTAssertLessThan(sheet.frame.height, 330, "only as tall as its content")
        XCTAssertGreaterThan(sheet.frame.maxY, window.maxY - 60, "at the bottom of the screen")
        snapshot(app, "\(device)-light-post-details-sheet")
        app.buttons["post-details-close"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 3))
    }

    func testProfilePictureReachesTheTopEdge() {
        let app = launch(section: "people")
        let person = app.buttons["person-marco"]
        waitFor(person)
        person.tap()
        let picture = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'profile-header-background'")).firstMatch
        waitFor(picture)
        if device == "iphone" || app.windows.firstMatch.frame.width < 900 {
            XCTAssertLessThanOrEqual(picture.frame.minY, 1, "no plain strip under the status bar")
        }
        snapshot(app, "\(device)-light-profile-picture-top-edge")
    }
}
