// Settings → Account in the refined design (docs/specs/account-page.md).
// Screenshots: <device>-<light|dark>-refined-account… (same state ids as frontend/scripts/apple-reference.mjs).
//
// Web counterpart: frontend/tests/flows/refined-settings/account.spec.ts
import XCTest

final class RefinedAccountUITests: SocialHubUITestCase {
    override func setUp() { continueAfterFailure = false }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func account(appearance: String = "light", extra: [String] = []) -> XCUIApplication {
        let app = launch(appearance: appearance, extra: ["-SHLook", "refined"] + extra)
        app.buttons["open-menu"].tap()
        waitFor(app.buttons["settings-group-account"])
        app.buttons["settings-group-account"].tap()
        waitFor(app.buttons["menu-export-data"])
        return app
    }

    private func open(_ app: XCUIApplication, _ row: String, _ page: String) {
        let button = app.buttons[row]
        if !button.isHittable { app.swipeUp() }
        button.tap()
        waitFor(any(app, "account-page-\(page)"))
    }

    func testEveryPageOpensAndComesBack() {
        for appearance in ["light", "dark"] {
            let app = account(appearance: appearance)
            snapshot(app, "\(device)-\(appearance)-refined-account")
            for (row, page) in [("account-username", "username"), ("account-email", "email"), ("menu-export-data", "download"), ("account-keep", "keep"),
                                ("account-allowed", "allowed"), ("account-ask", "ask"), ("menu-delete-account", "delete")] {
                open(app, row, page)
                snapshot(app, "\(device)-\(appearance)-refined-account-\(page)")
                app.buttons["settings-back"].tap()
                waitFor(any(app, "settings-page-account"))
            }
            app.terminate()
        }
    }

    func testANewUsername() {
        let app = account()
        open(app, "account-username", "username")
        XCTAssertFalse(app.buttons["username-save"].isEnabled)
        let field = app.textFields["new-username"]
        field.tap()
        field.typeText("mara_berlin")
        waitFor(any(app, "new-username-free"))
        app.buttons["username-save"].tap()
        waitFor(app.buttons["account-username"])
        XCTAssertTrue(app.buttons["account-username"].label.contains("@mara_berlin") || "\(app.buttons["account-username"].value ?? "")".contains("@mara_berlin"))
    }

    func testANewEmailAsksWhoYouAreThenForTheCode() {
        let app = account()
        open(app, "account-email", "email")
        let field = app.textFields["new-email"]
        field.tap()
        field.typeText("new@example.org")
        app.buttons["email-go-on"].tap()
        waitFor(any(app, "reauth-sheet"))
        app.buttons["reauth-send-code"].tap()
        let code = app.textFields["reauth-code"]
        code.tap()
        code.typeText("123456")
        app.buttons["reauth-confirm"].tap()
        let sent = app.textFields["email-change-code"]
        waitFor(sent)
        sent.tap()
        sent.typeText("123456")
        app.buttons["email-use"].tap()
        waitFor(app.buttons["account-email"])
    }

    func testAskingNeedsAChoiceAndASentence() {
        let app = account()
        open(app, "account-ask", "ask")
        XCTAssertFalse(app.buttons["ask-send"].isEnabled)
        app.buttons["ask-pause"].tap()
        let message = any(app, "ask-message")
        message.tap()
        message.typeText("Please pause suggestions.")
        if !app.buttons["ask-send"].isHittable { app.swipeUp() }
        app.buttons["ask-send"].tap()
        waitFor(any(app, "ask-sent"))
    }

    func testAGuestDeletesAfterTypingTheWord() {
        let app = account(extra: ["-SHGuestPreview", "-SHKeepLocalProfile", "-SHLocalProfile", "Mika"])
        XCTAssertFalse(app.buttons["account-username"].exists)
        open(app, "menu-delete-account", "delete")
        let field = app.textFields["delete-confirm-field"]
        if !field.isHittable { app.swipeUp() }
        field.tap()
        field.typeText("delete\n")
        waitFor(any(app, "delete-done-title"), timeout: 10)
        XCTAssertEqual(any(app, "delete-done-title").label, "Your data was deleted")
    }
}
