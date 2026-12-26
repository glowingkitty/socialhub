// Creating a space in the refined design (`-SHLook refined`).
// Web counterpart: frontend/tests/components/refined-forms.spec.ts
import XCTest

final class RefinedSpaceFormUITests: SocialHubUITestCase {
    private func form(appearance: String = "light") -> XCUIApplication {
        let app = launch(appearance: appearance, section: "spaces", extra: ["-SHLook", "refined"])
        waitFor(app.buttons["add-fab"])
        app.buttons["add-fab"].tap()
        waitFor(app.textFields["space-title"])
        return app
    }

    /// "Save" on a page only goes back; nothing can be created without a name and an address.
    func testTheAddressHasItsOwnPage() {
        let app = form()
        XCTAssertFalse(app.buttons["space-submit"].isEnabled)
        app.textFields["space-title"].tap()
        app.textFields["space-title"].typeText("Garden\n")
        XCTAssertFalse(app.buttons["space-submit"].isEnabled)
        app.buttons["space-address"].tap()
        let address = app.textFields["space-location"]
        waitFor(address)
        XCTAssertFalse(app.buttons["space-find"].isEnabled)
        address.tap()
        address.typeText("Ab")
        XCTAssertFalse(app.buttons["space-find"].isEnabled)
        address.typeText("c")
        XCTAssertTrue(app.buttons["space-find"].isEnabled)
        app.buttons["space-page-save"].tap()
        waitFor(app.buttons["space-submit"])
        XCTAssertEqual(app.textFields["space-title"].value as? String, "Garden")
        XCTAssertTrue(app.buttons["space-submit"].isEnabled)
    }

    func testBackFromAPageKeepsTheForm() {
        let app = form()
        app.buttons["space-more-places"].tap()
        waitFor(app.buttons["space-page-back"])
        app.buttons["space-page-back"].tap()
        waitFor(app.textFields["space-title"])
        app.buttons["item-composer-close"].tap()
        XCTAssertTrue(app.textFields["space-title"].waitForNonExistence(timeout: 5))
    }

    func testScreenshots() {
        for appearance in ["light", "dark"] {
            let app = form(appearance: appearance)
            snapshot(app, "\(device)-\(appearance)-refined-space-form")
            app.terminate()
        }
    }
}
