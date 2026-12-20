// Placement rules (owner, 20 Dec 2026; AGENTS.md "App-wide presentation rules"): the floating view
// controls (grid/list, map, filter) always sit at the bottom left, stacked, in Posts and in
// another person's profile Posts tab; the "…" of a full-screen post sits at the top right, drawn
// like the close button at the top left. Web counterpart:
// frontend/tests/components/floating-controls-placement.spec.ts.
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
import XCTest

final class ViewControlsPlacementUITests: SocialHubUITestCase {
    private let otherPost = "craft-night"

    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// Left half and lower half of the window, and (for a stack) filter below map below grid.
    private func assertBottomLeft(_ app: XCUIApplication, _ identifiers: [String], file: StaticString = #filePath, line: UInt = #line) {
        let window = app.windows.firstMatch.frame
        for id in identifiers {
            let button = app.buttons[id]
            waitFor(button)
            XCTAssertLessThan(button.frame.midX, window.midX, "\(id) is in the left half", file: file, line: line)
            XCTAssertGreaterThan(button.frame.midY, window.midY, "\(id) is in the lower half", file: file, line: line)
        }
    }

    func testPostsViewControlsSitAtTheBottomLeft() {
        let app = launch(section: "posts")
        assertBottomLeft(app, ["toggle-grid", "toggle-map", "open-filter"])
        let grid = app.buttons["toggle-grid"].frame
        let map = app.buttons["toggle-map"].frame
        let filter = app.buttons["open-filter"].frame
        if abs(grid.minX - map.minX) < 1 {
            XCTAssertLessThan(grid.maxY, map.minY + 1)
            XCTAssertLessThan(map.maxY, filter.minY + 1)
        }
        snapshot(app, "\(device)-light-posts-view-controls-bottom-left")
    }

    func testAnotherPersonsPostsTabKeepsTheControlsAtTheBottomLeft() {
        let app = launch()
        let person = app.buttons["person-marco"]
        waitFor(person)
        person.tap()
        let tab = app.buttons["profile-tab-posts"]
        waitFor(tab)
        tab.tap()
        assertBottomLeft(app, ["open-filter"])
        XCTAssertFalse(element(app, "profile-inline-view-controls").exists, "no controls inline at the top of the page")
    }

    func testFullScreenPostOptionsSitTopRightLikeTheCloseButton() {
        let app = launch(section: "posts")
        let media = app.buttons["post-media-\(otherPost)"]
        for _ in 0..<16 where !media.isHittable { app.swipeUp() }
        waitFor(media)
        media.tap()
        let close = app.buttons["close-media"]
        let options = app.buttons["post-options-\(otherPost)"]
        waitFor(close)
        waitFor(options)
        let window = app.windows.firstMatch.frame
        XCTAssertGreaterThan(options.frame.midX, window.midX, "… is on the right")
        XCTAssertLessThan(close.frame.midX, window.midX, "close is on the left")
        XCTAssertEqual(options.frame.midY, close.frame.midY, accuracy: 1, "level with the close button")
        XCTAssertEqual(options.frame.width, close.frame.width, accuracy: 1)
        XCTAssertEqual(options.frame.height, close.frame.height, accuracy: 1)
        let actions = element(app, "media-actions-\(otherPost)")
        waitFor(actions)
        XCTAssertFalse(actions.buttons["post-options-\(otherPost)"].exists, "not among the like, comment and share stack")
        XCTAssertTrue(app.buttons["media-like"].exists)
        snapshot(app, "\(device)-light-viewer-options-top-right")
    }
}
