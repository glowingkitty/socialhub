// Signing up for Plus: the email page a guest reaches from the keep-safe sheet, and the pages after
// the payment. No purchase is made. Screenshots: <device>-<appearance>-plus-signup-<page>.
//
// Web counterpart: frontend/tests/components/plus-signup.spec.ts
import XCTest

final class PlusSignupUITests: SocialHubUITestCase {
    private let on = ["-SHLook", "refined", "-SHGuestPlus", "-SHGuestPlusPrices"]

    private func any(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func testAGuestComesToTheEmailPage() {
        for appearance in ["dark", "light"] {
            let app = launch(appearance: appearance, extra: on + ["-SHGuestPreview", "-socialhub.keep-safe-asked", "0"])
            waitFor(app.buttons["keep-safe-plus"])
            app.buttons["keep-safe-plus"].tap()
            waitFor(any(app, "signup-email"))
            XCTAssertTrue(any(app, "plus-email-note").exists)
            XCTAssertTrue(any(app, "plus-email-pay").exists)
            XCTAssertFalse(app.buttons["account-login-tab"].exists)
            snapshot(app, "\(device)-\(appearance)-plus-signup-email")
            app.buttons["plus-have-account"].tap()
            waitFor(app.buttons["account-login-tab"])
            app.terminate()
        }
    }

    func testEveryPageAfterThePayment() {
        for (page, button) in [("done", "plus-signup-done"), ("stopped", "plus-signup-pay"), ("unconfirmed", "plus-signup-check"), ("error", "plus-signup-pay")] {
            for appearance in ["dark", "light"] {
                let app = launch(appearance: appearance, extra: on + ["-SHPlanSource", "apple", "-SHPlusSignup", page])
                waitFor(app.buttons[button])
                if page == "done" { XCTAssertTrue(any(app, "plus-signup-price").exists) }
                if page == "unconfirmed" { XCTAssertFalse(app.buttons["plus-signup-pay"].exists) }
                snapshot(app, "\(device)-\(appearance)-plus-signup-\(page)")
                let leave = app.buttons[page == "done" ? "plus-signup-done" : "plus-signup-later"]
                leave.tap()
                XCTAssertTrue(leave.waitForNonExistence(timeout: 5))
                app.terminate()
            }
        }
    }

    func testNothingShowsWithTheSwitchOff() {
        let app = launch(extra: ["-SHLook", "refined", "-SHPlusSignup", "done"])
        XCTAssertFalse(app.buttons["plus-signup-done"].waitForExistence(timeout: 5))
    }
}
