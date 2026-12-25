// Web counterparts: frontend/tests/real/diagnostics.spec.ts and frontend/scripts/apple-reference.mjs.
import XCTest

final class DiagnosticsUITests: XCTestCase {
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = "mac-light-" + name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testReportAndPrivacy() {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHAppearance", "light"]
        app.launchWithWindow()
        app.buttons["open-menu"].click()
        let report = app.buttons["settings-group-report-problem"]
        XCTAssertTrue(report.waitForExistence(timeout: 5))
        report.click()
        let description = app.textViews["diagnostics-description"]
        XCTAssertTrue(description.waitForExistence(timeout: 5))
        capture(app, "diagnostics-report")
        description.click()
        description.typeText("Synthetic call connected without audio.")
        app.buttons["diagnostics-review"].click()
        let send = app.buttons["Send report"]
        XCTAssertTrue(send.waitForExistence(timeout: 5))
        capture(app, "diagnostics-review")
        send.click()
        XCTAssertTrue(app.staticTexts["diagnostics-received"].waitForExistence(timeout: 5))
        capture(app, "diagnostics-received")
        app.buttons["settings-back"].click()
        app.buttons["settings-group-privacy"].click()
        app.buttons["settings-diagnostics"].click()
        XCTAssertTrue(app.buttons["diagnostics-retention-0"].waitForExistence(timeout: 5))
        capture(app, "diagnostics-privacy")
    }
}
