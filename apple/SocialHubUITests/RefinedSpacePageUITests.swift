// An opened space in the refined design (`-SHLook refined`).
// Web counterparts: frontend/tests/components/refined-opened.spec.ts and frontend/scripts/apple-reference.mjs.
import XCTest

final class RefinedSpacePageUITests: SocialHubUITestCase {
    private func open(_ card: String, section: String, appearance: String = "light", media: String? = nil) -> XCUIApplication {
        let look = ["-SHLook", "refined"]
        let app = media.map { launch(appearance: appearance, section: section, extra: look, media: $0) }
            ?? launch(appearance: appearance, section: section, extra: look)
        let button = app.buttons[card]
        waitFor(button)
        for _ in 0..<8 where !button.isHittable { app.swipeUp(velocity: .slow) }
        button.tap()
        return app
    }

    func testASpaceIsSavedAndItsSectionsOpen() {
        let app = open("space-xhain", section: "spaces")
        let save = app.buttons["space-save"]
        waitFor(save)
        let wasSaved = save.isSelected
        save.tap()
        expectation(for: NSPredicate(format: "isSelected == %@", NSNumber(value: !wasSaved)), evaluatedWith: app.buttons["space-save"])
        waitForExpectations(timeout: 5)
        XCTAssertTrue(app.buttons["space-tab-events"].isSelected)
        app.buttons["space-tab-about"].tap()
        XCTAssertTrue(app.buttons["space-tab-about"].isSelected)
        XCTAssertTrue(app.buttons["space-place-navigate"].waitForExistence(timeout: 5))
    }

    func testScreenshots() {
        for appearance in ["light", "dark"] {
            let app = open("space-xhain", section: "spaces", appearance: appearance)
            waitFor(app.buttons["space-save"])
            Thread.sleep(forTimeInterval: 1.5)
            snapshot(app, "\(device)-\(appearance)-refined-spaces-open")
            app.terminate()
        }
    }

    func testNavigateOffersBothMapsApps() {
        let app = open("space-xhain", section: "spaces")
        waitFor(app.buttons["space-navigate"])
        app.buttons["space-navigate"].tap()
        waitFor(app.buttons["navigate-apple"])
        XCTAssertTrue(app.buttons["navigate-google"].exists)
        snapshot(app, "\(device)-light-refined-navigate")
        app.buttons["bottom-sheet-close"].tap()
        XCTAssertTrue(app.buttons["navigate-apple"].waitForNonExistence(timeout: 5))
    }
}
