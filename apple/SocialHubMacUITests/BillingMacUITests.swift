// Web counterparts: frontend/tests/flows/plans.spec.ts and upgrade-sheet.spec.ts.
// Screenshots: plan-welcome, settings-billing and settings-billing-yearly.
import XCTest

final class BillingMacUITests: XCTestCase {
    private func snapshot(_ app: XCUIApplication, appearance: String, state: String) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = "mac-\(appearance)-\(state)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testGiftAndBillingInBothAppearances() {
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            continueAfterFailure = false
            app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHAppearance",
                                   appearance, "-SHBillingWelcome", "-SHBillingStoreUnavailable"]
            app.launch()
            app.activate()
            if !app.windows.firstMatch.exists {
                app.typeKey("n", modifierFlags: .command)
            }
            XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 20))
            let plans = app.buttons["billing-welcome-plans"]
            XCTAssertTrue(plans.waitForExistence(timeout: 20))
            let price = app.staticTexts["billing-welcome-price"]
            let priceText = price.label + " " + ((price.value as? String) ?? "")
            XCTAssertTrue(priceText.contains("€2.99"))
            XCTAssertTrue(priceText.contains("€29.99"))
            XCTAssertFalse(priceText.contains("…"))
            snapshot(app, appearance: appearance, state: "plan-welcome")
            plans.click()

            XCTAssertTrue(app.staticTexts["plans-current"].waitForExistence(timeout: 10))
            snapshot(app, appearance: appearance, state: "settings-billing")
            let usage = app.buttons["plans-usage-expand"]
            usage.click()
            XCTAssertTrue(usage.label.contains("Show less usage"))
            usage.click()

            app.buttons["plans-interval-year"].click()
            app.buttons["plans-store-unavailable-retry"].click()
            let max = app.buttons["plans-dot-max"]
            max.click()
            XCTAssertTrue(app.staticTexts["plans-for-max"].waitForExistence(timeout: 5))
            snapshot(app, appearance: appearance, state: "settings-billing-yearly")
            app.terminate()
        }
    }
}
