// Web counterparts: frontend/tests/flows/design-system.spec.ts and frontend/scripts/apple-reference.mjs.
import XCTest

final class DesignCatalogUITests: XCTestCase {
    func testCatalogFoundationsInBothAppearances() {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHAppearance", "light", "-SHDesign"]
        app.launchWithWindow()
        let appearance = app.buttons["design-appearance"]
        XCTAssertTrue(appearance.waitForExistence(timeout: 10))
        capture(app, "mac-light-design-foundations")
        appearance.click()
        XCTAssertEqual(appearance.label, "Dark")
        capture(app, "mac-dark-design-foundations")
    }

    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
