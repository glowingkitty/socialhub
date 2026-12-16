// Every surface that slides up from the bottom is the shared BottomSheet (handle + close), and the
// Events search stays open while typing. Web counterpart: frontend/tests/flows/bottom-sheets.spec.ts.
import XCTest

final class BottomSheetUITests: SocialHubUITestCase {
    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func assertSharedSheet(_ app: XCUIApplication, close: String, _ name: String,
                                   file: StaticString = #filePath, line: UInt = #line) {
        waitFor(element(app, "bottom-sheet-handle"), file: file, line: line)
        waitFor(app.buttons[close], file: file, line: line)
        snapshot(app, "\(device)-light-sheet-\(name)")
        app.buttons[close].tap()
        XCTAssertTrue(element(app, "bottom-sheet-handle").waitForNonExistence(timeout: 5), file: file, line: line)
    }

    func testFiltersUseTheSharedSheet() {
        let cases = [("people", "filter-close"), ("posts", "close-filters"), ("events", "close-filter"),
                     ("spaces", "close-filter"), ("chats", "filter-close")]
        for (section, close) in cases {
            let app = launch(section: section)
            waitFor(app.buttons["open-filter"])
            app.buttons["open-filter"].tap()
            assertSharedSheet(app, close: close, "filter-\(section)")
            app.terminate()
        }
    }

    func testComposerSheetsUseTheSharedSheet() {
        let app = launch(section: "posts")
        for (button, name) in [("post-audience", "audience"), ("post-location", "location")] {
            waitFor(element(app, button))
            element(app, button).tap()
            assertSharedSheet(app, close: "bottom-sheet-close", name)
        }
    }

    func testEventSearchOpensAndStaysOpen() {
        let app = launch(section: "events")
        waitFor(app.buttons["open-filter"])
        app.buttons["open-filter"].tap()
        let search = app.textFields["events-search"]
        waitFor(search)
        typeText(into: search, "craft")
        // The keyboard has resized the sheet by now; it must not have closed or lost focus.
        XCTAssertFalse(search.waitForNonExistence(timeout: 2))
        XCTAssertEqual(search.value as? String, "craft")
        XCTAssertEqual(search.value(forKey: "hasKeyboardFocus") as? Bool, true)
        XCTAssertTrue(element(app, "filter-panel").exists)
        snapshot(app, "\(device)-light-events-search-open")
    }
}
