// Hardware find, result highlights and Escape. Web counterpart: frontend/tests/flows/section-search.spec.ts.
import XCTest

final class SectionSearchUITests: XCTestCase {
    func testFindShortcutFiltersPostsAndEscapeClears() {
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHSeed", "apple-reference",
                                   "-SHAppearance", appearance, "-SHSection", "posts"]
            app.launchWithWindow()
            let window = app.windows.firstMatch
            XCTAssertTrue(window.waitForExistence(timeout: 10))
            window.typeKey("f", modifierFlags: .command)
            let search = window.searchFields.firstMatch
            XCTAssertTrue(search.waitForExistence(timeout: 5))
            search.typeText("LÁMP PROTOTYPE")
            let photo = app.buttons["post-media-demo-post-folded-light"]
            XCTAssertTrue(photo.waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["post-media-demo-post-ink-in-motion"].exists)
            window.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(search.waitForNonExistence(timeout: 5))
            XCTAssertFalse(app.buttons["close-section-search"].exists)

            // Use the shared filter to capture the result after its input closes.
            app.buttons["open-filter"].click()
            let filter = app.textFields["search-posts"]
            XCTAssertTrue(filter.waitForExistence(timeout: 5))
            XCTAssertEqual(filter.value as? String ?? "", "")
            filter.click()
            filter.typeText("LÁMP PROTOTYPE")
            app.buttons["show-results"].click()
            snapshot(window, "mac-\(appearance)-posts-search-highlight")
            photo.click()
            XCTAssertTrue(app.buttons["close-media"].waitForExistence(timeout: 5))
            snapshot(app.windows.firstMatch, "mac-\(appearance)-posts-search-viewer")
            app.terminate()
        }
    }

    func testFindShortcutFiltersEventsAndSpaces() {
        let cases = [
            ("events", "CRAFTING", "event-crafting", "event-drawing-circle"),
            ("spaces", "COMMON GROUND CAFE", "space-cafe", "space-xhain"),
        ]
        for (section, query, matching, excluded) in cases {
            let app = XCUIApplication()
            app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHSeed", "apple-reference",
                                   "-SHSection", section]
            app.launchWithWindow()
            let window = app.windows.firstMatch
            XCTAssertTrue(window.waitForExistence(timeout: 10))
            window.typeKey("f", modifierFlags: .command)
            let search = window.searchFields.firstMatch
            XCTAssertTrue(search.waitForExistence(timeout: 5))
            search.typeText(query)
            XCTAssertTrue(app.buttons[matching].waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons[excluded].exists)
            window.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(search.waitForNonExistence(timeout: 5))
            XCTAssertTrue(app.buttons[excluded].waitForExistence(timeout: 5))
            app.terminate()
        }
    }

    private func snapshot(_ element: XCUIElement, _ name: String) {
        let attachment = XCTAttachment(screenshot: element.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
