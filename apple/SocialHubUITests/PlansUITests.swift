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
        let app = launch()
        openBilling(app)
        // The demo is on Plus through the launch promo (web `fixtureBilling("promo")`).
        XCTAssertEqual(app.staticTexts["plans-current"].label, "You’re on Plus")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Launch gift until'")).firstMatch.exists)
        waitFor(any(app, "plans-usage"))
        for tier in ["free", "plus", "pro", "max"] {
            XCTAssertTrue(any(app, "plans-tier-\(tier)").exists, tier)
        }
        XCTAssertTrue(app.staticTexts["1,000 a month (50 a day)"].exists)
        XCTAssertTrue(app.staticTexts["15 GB a month"].exists)
        XCTAssertTrue(app.staticTexts["Create and host"].exists)
        // Who each paid plan is for; Plus is recommended (the promo pays for nothing).
        XCTAssertEqual(any(app, "plans-for-plus").label, "For regular posting")
        XCTAssertEqual(any(app, "plans-for-pro").label, "For lots of photos and video")
        XCTAssertEqual(any(app, "plans-for-max").label, "For creators and organisers")
        XCTAssertFalse(any(app, "plans-for-free").exists)
        XCTAssertEqual(any(app, "plans-recommended-plus").label, "Recommended")
        XCTAssertFalse(any(app, "plans-recommended-pro").exists)
        XCTAssertTrue(any(app, "plans-interval").exists)
        XCTAssertTrue(app.buttons["plans-choose-pro"].exists)
        XCTAssertTrue(app.buttons["plans-restore"].exists)
        // No App Store subscription yet: nothing to manage.
        XCTAssertFalse(app.buttons["plans-manage"].exists)
        snapshot(app, "\(device)-light-settings-plan")
        app.buttons["plans-interval-year"].tap()
        XCTAssertTrue(app.buttons["plans-interval-year"].isSelected)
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
    }

    func testPaidInTheAppOffersManageSubscription() {
        let app = launch(extra: ["-SHPlanSource", "apple"])
        openBilling(app)
        waitFor(app.buttons["plans-manage"])
        XCTAssertEqual(app.buttons["plans-manage"].label, "Manage subscription")
        XCTAssertTrue(app.buttons["plans-restore"].exists)
        // Plus monthly is the subscription in force: the other tiers switch.
        XCTAssertFalse(app.buttons["plans-choose-plus"].exists)
        XCTAssertEqual(app.buttons["plans-choose-max"].label, "Switch to Max")
        // Already paying: no "Recommended" badge.
        XCTAssertFalse(any(app, "plans-recommended-plus").exists)
    }
}
