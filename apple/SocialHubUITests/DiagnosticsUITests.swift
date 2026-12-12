// Web counterparts: frontend/tests/real/diagnostics.spec.ts and frontend/scripts/apple-reference.mjs.
import XCTest

final class DiagnosticsUITests: SocialHubUITestCase {
    func testReviewAndConfirmation() {
        let app = launch()
        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "report-problem")
        let description = app.textViews["diagnostics-description"]
        waitFor(description)
        snapshot(app, "\(device)-light-diagnostics-report")
        let review = app.buttons["diagnostics-review"]
        XCTAssertFalse(review.isEnabled)
        description.tap()
        description.typeText("Synthetic call connected without audio.")
        review.tap()
        let send = app.buttons["Send report"]
        waitFor(send)
        snapshot(app, "\(device)-light-diagnostics-review")
        send.tap()
        waitFor(app.staticTexts["diagnostics-received"])
        snapshot(app, "\(device)-light-diagnostics-received")
    }

    func testPrivacySettingsCanDisableAndDeleteTheLocalLog() {
        let app = launch()
        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "privacy")
        app.buttons["settings-diagnostics"].tap()
        let retention = app.buttons["select-diagnostics-retention"]
        waitFor(retention)
        XCTAssertEqual(retention.value as? String, "30 minutes")
        snapshot(app, "\(device)-light-diagnostics-privacy")
        retention.tap()
        app.buttons["option-diagnostics-retention-Off"].tap()
        app.buttons["Delete logs"].tap()
        waitFor(app.staticTexts["diagnostics-deleted"])
        XCTAssertTrue(app.staticTexts["No recent logs."].exists)
    }
}
