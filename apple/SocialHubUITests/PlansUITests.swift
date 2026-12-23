// Settings → Billing (docs/specs/subscriptions.md "Clients"): the plan in force, usage against the
// limits, the monthly/yearly toggle, the tiers with their App Store prices, who each paid plan is
// for and "Recommended" on Plus while the account pays for nothing, Choose/Switch, Manage
// subscription and Restore purchases; paid on the web, only "Manage on the web" as text.
// Screenshot: <device>-light-settings-plan (web state `settings-plan` in
// frontend/scripts/apple-reference.mjs). Prices come from StoreKit (the scheme's
// SocialHub.storekit when run from Xcode); without the App Store the page says so.
//
// Web counterparts: frontend/tests/flows/plans.spec.ts, frontend/src/lib/components/PlansSettings.tsx
import XCTest

final class PlansUITests: SocialHubUITestCase {
    private func openBilling(_ app: XCUIApplication) {
        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "plan")
        waitFor(app.descendants(matching: .any)["plans-current"])
    }

    private func any(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)[id].firstMatch
    }

    func testTheBillingPageShowsUsageTiersAndPurchases() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, extra: ["-SHBillingStoreUnavailable", "-SHAppSalesOpen"])
            openBilling(app)
            XCTAssertEqual(app.staticTexts["plans-current"].label, "Plus")
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Launch gift until'")).firstMatch.exists)
            waitFor(any(app, "plans-usage"))
            let proofDevice = device == "ipad" ? device : app.frame.width < 390 ? "iphone-mini"
                : app.frame.width >= 430 ? "iphone-promax" : "iphone"
            snapshot(app, "\(proofDevice)-\(appearance)-settings-billing")

            let usage = app.buttons["plans-usage-expand"]
            usage.tap()
            XCTAssertEqual(usage.label, "Show less usage")
            usage.tap()
            XCTAssertEqual(usage.label, "Show all usage")

            app.buttons["plans-interval-year"].tap()
            XCTAssertTrue(app.buttons["plans-interval-year"].isSelected)
            let retry = app.buttons["plans-store-unavailable-retry"]
            retry.tap()
            XCTAssertTrue(retry.exists)

            let free = app.buttons["plans-dot-free"]
            free.tap()
            XCTAssertTrue(free.isSelected)
            any(app, "plans-carousel").swipeLeft()
            XCTAssertTrue(app.buttons["plans-dot-plus"].isSelected)

            for tier in ["free", "plus", "pro", "max"] {
                let dot = app.buttons["plans-dot-\(tier)"]
                dot.tap()
                XCTAssertTrue(dot.isSelected, tier)
                XCTAssertTrue(any(app, "plans-tier-\(tier)").exists, tier)
            }
            XCTAssertEqual(any(app, "plans-for-max").label, "For creators and organisers")
            snapshot(app, "\(proofDevice)-\(appearance)-settings-billing-yearly")
            XCTAssertTrue(app.buttons["plans-restore"].exists)
            XCTAssertFalse(app.buttons["plans-manage"].exists)
            app.terminate()
        }
    }

    func testThePromoReminderShowsItsEnd() {
        let app = launch(extra: ["-SHPlanPromoEnding"])
        openBilling(app)
        waitFor(any(app, "plans-promo-ending"))
    }

    func testPaidOnTheWebShowsOnlyManageOnTheWeb() {
        let app = launch(extra: ["-SHPlanSource", "stripe"])
        openBilling(app)
        let note = any(app, "plans-manage-web")
        waitFor(note)
        XCTAssertEqual(note.label, "You pay for Plus on the web. Manage it there.")
        // Guideline 3.1.3: no link, no price, no purchase.
        XCTAssertFalse(any(app, "plans-interval").exists)
        XCTAssertFalse(app.buttons["plans-choose-pro"].exists)
        XCTAssertFalse(app.buttons["plans-restore"].exists)
        XCTAssertFalse(app.buttons["plans-manage"].exists)
        XCTAssertFalse(any(app, "plans-price-plus").exists)
        XCTAssertFalse(any(app, "plans-sales-closed").exists)
    }

    /// Sales closed (the default): the plan and usage as usual, one neutral line, no prices
    /// and no buttons.
    func testSalesClosedShowThePlanAndTheNeutralLine() {
        let app = launch()
        openBilling(app)
        XCTAssertEqual(app.staticTexts["plans-current"].label, "Plus")
        waitFor(any(app, "plans-usage"))
        XCTAssertEqual(any(app, "plans-sales-closed").label,
                       "Subscriptions aren't available in this app yet. They're coming soon.")
        XCTAssertFalse(any(app, "plans-interval").exists)
        XCTAssertFalse(app.buttons["plans-choose-pro"].exists)
        XCTAssertFalse(app.buttons["plans-restore"].exists)
        XCTAssertFalse(any(app, "plans-price-plus").exists)
        snapshot(app, "\(device)-light-settings-billing-sales-closed")
    }

    func testPaidInTheAppOffersManageSubscription() {
        let app = launch(extra: ["-SHPlanSource", "apple", "-SHAppSalesOpen"])
        openBilling(app)
        waitFor(app.buttons["plans-manage"])
        XCTAssertEqual(app.buttons["plans-manage"].label, "Manage subscription")
        XCTAssertTrue(app.buttons["plans-restore"].exists)
        // Plus monthly is the subscription in force: the other tiers switch.
        XCTAssertFalse(app.buttons["plans-choose-plus"].exists)
        XCTAssertEqual(app.buttons["plans-choose-max"].label, "Switch to Max")
        XCTAssertTrue(any(app, "plans-recommended-plus").exists)
    }
}
