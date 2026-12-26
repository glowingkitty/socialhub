// The account dialog keeps what was entered when the keyboard leaves less room than its form needs
// (26 Dec 2026: after "Send code" the sign-up form came back empty, without its code field). Runs on
// the scripted core of SignupTestCore.swift; nothing is sent. Web counterpart: the form in
// frontend/tests/real/onboarding-daily.spec.ts.
import XCTest

final class SignupFormUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func form() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHSignupTest", "-SHReduceMotion", "-SHSeed", Self.seed, "-SHAppearance", "light",
                               "-SHLook", "refined", "-SHSection", "people"]
        app.launch()
        let open = app.buttons["guest-signup"].firstMatch
        waitFor(open, timeout: 20)
        open.tap()
        waitFor(app.textFields["signup-email"], timeout: 20)
        return app
    }

    func testTheFormKeepsTheEmailAndAsksForTheCode() {
        let app = form()
        typeText(into: app.textFields["signup-email"], "new@example.org")
        app.buttons["signup-submit"].firstMatch.tap()
        let code = app.textFields["signup-code"]
        waitFor(code, timeout: 20)
        XCTAssertEqual(app.textFields["signup-email"].value as? String, "new@example.org")
        typeText(into: code, "123456")
        typeText(into: app.textFields["signup-username"], "new_person")
        XCTAssertEqual(code.value as? String, "123456")
        snapshot(app, "\(device)-light-signup-code")
    }
}
