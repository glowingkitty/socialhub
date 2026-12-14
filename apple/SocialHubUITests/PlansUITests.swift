// Settings → Plan, read-only (owner rule, 14 Dec 2026): the plan in force, the four tiers' limits
// and what is left this month; no prices and no buy, switch or manage buttons in the app until
// Apple payments are decided. Screenshot: <device>-light-settings-plan (web state
// `settings-plan` in frontend/scripts/apple-reference.mjs).
//
// Web counterparts: frontend/tests/flows/plans.spec.ts, frontend/src/lib/components/PlansSettings.tsx
import XCTest

final class PlansUITests: SocialHubUITestCase {
    func testThePlanPageShowsLimitsAndNoPurchase() {
        let app = launch()
        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "plan")
        waitFor(app.descendants(matching: .any)["plans-current"])
        XCTAssertEqual(app.staticTexts["plans-current"].label, "You’re on Free")
        for tier in ["free", "plus", "pro", "max"] {
            XCTAssertTrue(app.descendants(matching: .any)["plans-tier-\(tier)"].exists, tier)
        }
        XCTAssertTrue(app.staticTexts["1,000 a month (50 a day)"].exists)
        XCTAssertTrue(app.staticTexts["50 GB a month"].exists)
        // Nothing to buy in the app: no prices, no Checkout or portal.
        XCTAssertFalse(app.staticTexts["€2 a month"].exists)
        XCTAssertFalse(app.buttons["Choose Plus"].exists)
        XCTAssertFalse(app.buttons["Manage subscription"].exists)
        snapshot(app, "\(device)-light-settings-plan")
        app.buttons["plans-left-toggle"].tap()
        waitFor(app.descendants(matching: .any)["plans-left"])
    }
}
