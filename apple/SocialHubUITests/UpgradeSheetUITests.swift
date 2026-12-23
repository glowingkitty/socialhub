// The upgrade sheet, in context only (docs/specs/subscriptions.md "Clients"): a Free account's
// Create event, Create community and Post open it instead of the creation flow; publishing is
// part of every plan, so it offers monthly or yearly and a plan picker (Plus pre-selected and
// "Recommended", Pro and Max with who they're for, key limits and the App Store price), and
// Continue buys the selected plan. The horizon variant offers Pro and Max. Also the launch
// promo's welcome note.
// Screenshots: <device>-light-upgrade-sheet, -upgrade-sheet-yearly, -upgrade-sheet-pro,
// -billing-welcome (web states `upgrade-sheet`, `upgrade-sheet-yearly`, `upgrade-sheet-pro`,
// `billing-welcome` in frontend/scripts/apple-reference.mjs).
//
// Web counterparts: frontend/src/lib/components/UpgradeSheet.tsx, PlanWelcomeSheet.tsx,
// frontend/tests/flows/upgrade.spec.ts
import XCTest

final class UpgradeSheetUITests: SocialHubUITestCase {
    private func any(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    func testFreeAccountCreatingAnEventGetsTheUpgradeSheet() {
        let app = launch(section: "events", extra: ["-SHPlanFree", "-SHAppSalesOpen"])
        app.buttons["add-fab"].tap()
        waitFor(any(app, "upgrade-sheet"))
        XCTAssertEqual(app.staticTexts["upgrade-title"].label, "Creating events needs a subscription")
        XCTAssertFalse(any(app, "event-composer").exists)
        XCTAssertTrue(any(app, "upgrade-every-plan").exists)
        XCTAssertTrue(any(app, "upgrade-why").exists)
        XCTAssertTrue(app.buttons["upgrade-interval-month"].isSelected)
        // Plus is pre-selected and recommended; Pro and Max are offered for higher usage.
        let plus = app.buttons["upgrade-plan-plus"]
        XCTAssertTrue(plus.isSelected)
        XCTAssertTrue(plus.label.contains("Recommended"))
        XCTAssertTrue(plus.label.contains("For regular posting"))
        XCTAssertTrue(plus.label.contains("10 posts a day, 45 photo units a month (1 video counts as 5 photos)"))
        XCTAssertTrue(plus.label.contains("Events up to 3 months ahead"))
        XCTAssertFalse(app.buttons["upgrade-plan-pro"].isSelected)
        XCTAssertFalse(app.buttons["upgrade-plan-pro"].label.contains("Recommended"))
        XCTAssertTrue(app.buttons["upgrade-plan-max"].label.contains("For creators and organisers"))
        XCTAssertEqual(app.buttons["upgrade-continue"].label, "Continue with Plus")
        app.buttons["upgrade-close"].tap()
        XCTAssertTrue(any(app, "upgrade-sheet").waitForNonExistence(timeout: 3))
    }

    func testFreeAccountPostingGetsTheUpgradeSheetAndKeepsTheDraft() {
        let app = launch(section: "posts", extra: ["-SHPlanFree", "-SHPostPersistence", UUID().uuidString])
        let field = any(app, "post-text-input")
        waitFor(field)
        typeText(into: field, "Hello from Free")
        app.buttons["share-post"].firstMatch.tap()
        waitFor(any(app, "upgrade-sheet"))
        XCTAssertEqual(app.staticTexts["upgrade-title"].label, "Posting needs a subscription")
        app.buttons["upgrade-close"].tap()
        XCTAssertTrue(any(app, "upgrade-sheet").waitForNonExistence(timeout: 3))
        XCTAssertEqual(field.value as? String, "Hello from Free")
    }

    /// Sales closed (the default): one neutral line and what works without a plan; no plans,
    /// prices or Continue.
    func testSalesClosedShowOnlyTheNeutralLine() {
        let app = launch(section: "events", extra: ["-SHPlanFree"])
        app.buttons["add-fab"].tap()
        waitFor(any(app, "upgrade-sheet"))
        XCTAssertEqual(any(app, "upgrade-sales-closed").label,
                       "Subscriptions aren't available in this app yet. They're coming soon.")
        XCTAssertTrue(any(app, "upgrade-without-plan").exists)
        XCTAssertFalse(app.buttons["upgrade-continue"].exists)
        XCTAssertFalse(app.buttons["upgrade-plan-plus"].exists)
        XCTAssertFalse(any(app, "upgrade-interval").exists)
        snapshot(app, "\(device)-light-upgrade-sheet-sales-closed")
    }

    func testTheDemoOnPlusCreatesWithoutTheSheet() {
        let app = launch(section: "events")
        app.buttons["add-fab"].tap()
        waitFor(any(app, "event-composer"))
        XCTAssertFalse(any(app, "upgrade-sheet").exists)
    }

    func testUpgradeSheetStates() {
        var app = launch(extra: ["-SHUpgradeSheet", "post", "-SHAppSalesOpen"])
        waitFor(any(app, "upgrade-sheet"))
        snapshot(app, "\(device)-light-upgrade-sheet")
        app.terminate()

        app = launch(extra: ["-SHUpgradeSheet", "post,yearly", "-SHAppSalesOpen"])
        waitFor(any(app, "upgrade-sheet"))
        XCTAssertTrue(app.buttons["upgrade-interval-year"].isSelected)
        snapshot(app, "\(device)-light-upgrade-sheet-yearly")
        app.terminate()

        // Picking Pro selects it and Continue now buys Pro (the product id: BillingTests).
        app = launch(extra: ["-SHUpgradeSheet", "post", "-SHAppSalesOpen"])
        waitFor(any(app, "upgrade-sheet"))
        app.buttons["upgrade-plan-pro"].tap()
        XCTAssertTrue(app.buttons["upgrade-plan-pro"].isSelected)
        XCTAssertFalse(app.buttons["upgrade-plan-plus"].isSelected)
        XCTAssertEqual(app.buttons["upgrade-continue"].label, "Continue with Pro")
        snapshot(app, "\(device)-light-upgrade-sheet-pro")
        app.terminate()

        app = launch(extra: ["-SHUpgradeSheet", "horizon", "-SHAppSalesOpen"])
        waitFor(any(app, "upgrade-horizon"))
        XCTAssertEqual(app.staticTexts["upgrade-title"].label, "Plan further ahead with Pro")
        XCTAssertFalse(app.buttons["upgrade-plan-plus"].exists)
        XCTAssertTrue(app.buttons["upgrade-plan-pro"].isSelected)
        XCTAssertTrue(app.buttons["upgrade-plan-max"].exists)
        XCTAssertEqual(app.buttons["upgrade-continue"].label, "Continue with Pro")
        app.terminate()

        // Paid on the web: no price and no purchase in the sheet either.
        app = launch(extra: ["-SHUpgradeSheet", "community", "-SHPlanSource", "stripe"])
        waitFor(any(app, "upgrade-manage-web"))
        XCTAssertFalse(app.buttons["upgrade-continue"].exists)
        XCTAssertFalse(app.buttons["upgrade-plan-plus"].exists)
        app.terminate()
    }

    func testTheWelcomeNoteShowsOnce() {
        let args = ["-SHBillingWelcome", "-SHBillingStoreUnavailable", "-SHAppSalesOpen"]
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, extra: args)
            waitFor(any(app, "billing-welcome"))
            XCTAssertEqual(app.staticTexts["billing-welcome-title"].label, "You’re one of the first 100")
            let price = app.staticTexts["billing-welcome-price"]
            XCTAssertTrue(price.label.contains("€2.99"))
            XCTAssertTrue(price.label.contains("€29.99"))
            XCTAssertFalse(price.label.contains("…"))
            let proofDevice = device == "ipad" ? device : app.frame.width < 390 ? "iphone-mini"
                : app.frame.width >= 430 ? "iphone-promax" : "iphone"
            snapshot(app, "\(proofDevice)-\(appearance)-plan-welcome")
            if appearance == "light" {
                app.buttons["billing-welcome-ok"].tap()
            } else {
                app.buttons["billing-welcome-plans"].tap()
                waitFor(app.staticTexts["plans-current"])
            }
            XCTAssertTrue(any(app, "billing-welcome").waitForNonExistence(timeout: 3))
            app.terminate()
        }
    }
}
