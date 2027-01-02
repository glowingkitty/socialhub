// Guest against Plus, opened from Settings → Plan with the new plans
// on. Screenshots: <device>-<appearance>-plans-overview-{plus,numbers,guest}.
//
// Web counterparts: frontend/tests/components/plans-overview.spec.ts, frontend/tests/flows/guest-plus-settings.spec.ts
import XCTest

final class PlansOverviewUITests: SocialHubUITestCase {
    private func any(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func open(_ appearance: String = "dark", _ extra: [String]) -> XCUIApplication {
        let app = launch(appearance: appearance, extra: ["-SHLook", "refined", "-SHBillingStoreUnavailable"] + extra)
        app.buttons["open-menu"].tap()
        let row = app.buttons["settings-group-plan"].firstMatch
        waitFor(row)
        row.tap()
        return app
    }

    func testTheOverviewComparesGuestAndPlus() {
        for appearance in ["dark", "light"] {
            let app = open(appearance, ["-SHPlanFree", "-SHGuestPlus", "-SHGuestPlusPrices"])
            waitFor(any(app, "plans-overview-title"))
            XCTAssertTrue(app.buttons["plans-overview-plus"].isHittable)
            snapshot(app, "\(device)-\(appearance)-plans-overview-plus")
            let page = any(app, "plans-overview"), compare = app.buttons["plans-overview-compare"]
            for _ in 0..<8 where !compare.isHittable { page.swipeUp() }
            XCTAssertEqual(any(app, "plans-number-file-time").value as? String, "Guest: 7 days. Plus: 30 days")
            XCTAssertFalse(any(app, "plans-overview-file-note").label.contains("Once everyone"))
            snapshot(app, "\(device)-\(appearance)-plans-overview-numbers")
            compare.tap()
            waitFor(any(app, "plans-number-files"))
            for _ in 0..<12 where !app.buttons["plans-overview-back"].isHittable { page.swipeDown() }
            let guest = app.buttons["plans-overview-show-guest"]
            if guest.exists {
                guest.tap()
                XCTAssertTrue(guest.isSelected)
                snapshot(app, "\(device)-\(appearance)-plans-overview-guest")
            }
            app.buttons["plans-overview-back"].tap()
            waitFor(app.buttons["settings-group-plan"])
            app.terminate()
        }
    }

    func testOffByDefaultAndNeverForWhoeverHasPlus() {
        for extra in [["-SHPlanFree"], ["-SHGuestPlus"]] {
            let app = open("dark", extra)
            waitFor(any(app, "plans-current"))
            XCTAssertFalse(any(app, "plans-overview").exists)
            app.terminate()
        }
    }
}
