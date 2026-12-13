// The live login form (docs/specs/login.md) without a server: a passkey first (no email needed),
// "or", Email and Password always shown, "Log in with password", and "Forgot your password?" →
// the recovery-key form and back. The second step (email or authenticator code, "Send a new
// code", "Start over", "Lost your authenticator?") appears only after a correct password, so it
// needs the live API: `testPasswordThenSecondStep` runs with SH_LIVE_UI_TESTS=1 and an existing
// test account in SH_LIVE_LOGIN_EMAIL / SH_LIVE_LOGIN_PASSWORD. The steps' ops are covered by
// SocialHubKit AccountProtectionTests.
// Screenshots: <device>-light-account-login, -account-recover (web AccountGate states).
//
// Web counterparts: frontend/src/lib/backend/AccountGate.tsx (LogIn, Recover),
// frontend/tests/real/login.spec.ts
// These run on simulators only on Marco's Mac (apple/README.md), never in the cloud or on the dev server.
import XCTest

final class LoginFormUITests: SocialHubUITestCase {
    private func openLogIn(environment: [String: String] = [:]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHReduceMotion", "-SHSection", "people"]
        for (key, value) in environment { app.launchEnvironment[key] = value }
        app.launch()
        let settings = app.buttons["open-menu"].firstMatch
        waitFor(settings)
        settings.tap()
        tapMenuItem(app, "menu-log-in")
        return app
    }

    func testProfileImageOpensLoginAndBackKeepsDraft() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHReduceMotion", "-SHAppearance", "light", "-SHSection", "people"]
        app.launch()

        let profile = app.buttons["my-profile"].firstMatch
        waitFor(profile)
        profile.tap()
        let name = app.textFields["local-profile-name"]
        let login = app.buttons["local-profile-login"]
        let create = app.buttons["local-profile-continue"]
        waitFor(login)
        XCTAssertLessThan(create.frame.maxY, login.frame.minY)
        snapshot(app, "\(device)-light-guest-profile-choice")
        typeText(into: name, "Mika")
        let keyboard = app.keyboards.firstMatch
        let loginAvailable = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            guard login.isHittable else { return false }
            return !keyboard.exists || !login.frame.intersects(keyboard.frame)
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [loginAvailable], timeout: 8), .completed)
        login.tap()

        waitFor(app.buttons["login-passkey"])
        waitFor(app.textFields["login-email"])
        XCTAssertTrue(app.secureTextFields["login-password"].exists)
        XCTAssertFalse(name.isHittable)
        snapshot(app, "\(device)-light-guest-profile-login")

        app.buttons["profile-login-back"].tap()
        waitFor(name)
        XCTAssertEqual(name.value as? String, "Mika")
        XCTAssertFalse(app.buttons["login-passkey"].exists)
        XCTAssertTrue(app.buttons["local-profile-consent"].exists)
        app.buttons["local-profile-cancel"].tap()
        XCTAssertTrue(login.waitForNonExistence(timeout: 5))
    }

    func testPasskeyFirstThenEmailAndPasswordAlwaysShown() {
        let app = openLogIn()
        let passkey = app.buttons["login-passkey"], email = app.textFields["login-email"]
        let password = app.secureTextFields["login-password"], submit = app.buttons["login-submit"]
        for item in [passkey, email, password, submit] { waitFor(item) }
        XCTAssertTrue(passkey.isEnabled, "a passkey needs no email")
        XCTAssertLessThan(passkey.frame.minY, email.frame.minY)
        XCTAssertLessThan(email.frame.minY, password.frame.minY)
        XCTAssertEqual(submit.label, "Log in with password")
        XCTAssertFalse(submit.isEnabled)
        XCTAssertFalse(app.textFields["login-code"].exists, "no second step before a correct password")
        snapshot(app, "\(device)-light-account-login")
        typeText(into: email, "ari@example")
        typeText(into: password, "correct horse battery")
        submit.tap()
        waitFor(app.staticTexts["Enter a valid email address."])
    }

    func testForgotPasswordOpensRecoveryAndBack() {
        let app = openLogIn()
        waitFor(app.textFields["login-email"])
        typeText(into: app.textFields["login-email"], "ari@example.org")
        app.buttons["login-forgot"].tap()
        waitFor(app.descendants(matching: .any)["recover-form"])
        waitFor(app.staticTexts["Use the recovery key you saved to get back in and choose a new password."])
        XCTAssertEqual(app.textFields["recover-email"].value as? String, "ari@example.org")
        waitFor(app.buttons["recover-send-code"])
        snapshot(app, "\(device)-light-account-recover")
        app.buttons["recover-back"].tap()
        waitFor(app.buttons["login-passkey"])
    }

    func testStagingReviewerSignsInWithoutACodeAndSeesTheDemoContact() throws {
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["SH_REVIEW_UI_TEST"] == "1", "Staging reviewer UI check is disabled.")
        let address = try XCTUnwrap(env["SH_REVIEW_EMAIL"])
        let secret = try XCTUnwrap(env["SH_REVIEW_PASSWORD"])
        continueAfterFailure = false
        let app = openLogIn()
        let email = app.textFields["login-email"], password = app.secureTextFields["login-password"]
        waitFor(email, timeout: 45)
        typeText(into: email, address)
        typeText(into: password, secret)
        let submit = app.buttons["login-submit"]
        submit.tap()
        XCTAssertTrue(submit.waitForNonExistence(timeout: 60), "Staging reviewer sign-in did not finish.")
        XCTAssertFalse(app.textFields["login-code"].exists, "The review account must use password-only login.")
        // Start Simulator recording after the password field is gone. The runner acknowledges
        // the marker before the test opens Chats, so the video contains no password entry.
        if let token = env["SH_REVIEW_CAPTURE_TOKEN"] {
            let marker = FileManager.default.temporaryDirectory.appendingPathComponent("review-capture-\(token)")
            let ready = marker.appendingPathExtension("ready")
            defer {
                try? FileManager.default.removeItem(at: marker)
                try? FileManager.default.removeItem(at: ready)
            }
            try Data().write(to: marker)
            let recording = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                FileManager.default.fileExists(atPath: ready.path)
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [recording], timeout: 15), .completed, "Simulator recorder did not start.")
        }
        app.buttons["tab-chats"].tap()
        let dismissProtection = app.buttons["protect-card-not-now"]
        if dismissProtection.waitForExistence(timeout: 3) { dismissProtection.tap() }
        let contact = app.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS[c] %@ OR label CONTAINS[c] %@", "review_contact", "Jamie Demo")
        ).firstMatch
        waitFor(contact, timeout: 90)
        snapshot(app, "\(device)-light-staging-review-chat-list")
    }

    func testPasswordThenSecondStep() throws {
        let env = ProcessInfo.processInfo.environment
        try XCTSkipUnless(env["SH_LIVE_UI_TESTS"] == "1", "Live API UI tests are off (set SH_LIVE_UI_TESTS=1).")
        let address = try XCTUnwrap(env["SH_LIVE_LOGIN_EMAIL"]), secret = try XCTUnwrap(env["SH_LIVE_LOGIN_PASSWORD"])
        let app = openLogIn(environment: ["SH_LIVE_UI_TESTS": "1"])
        typeText(into: app.textFields["login-email"], address)
        typeText(into: app.secureTextFields["login-password"], "not the password at all")
        app.buttons["login-submit"].tap()
        waitFor(app.staticTexts["Wrong email or password."], timeout: 20)
        app.buttons["login-migration"].tap()
        waitFor(app.buttons["login-migration-email"])
        waitFor(app.buttons["login-migration-authenticator"])
        app.buttons["login-migration-back"].tap()
        let password = app.secureTextFields["login-password"]
        password.tap()
        password.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 30))
        typeText(into: password, secret)
        app.buttons["login-submit"].tap()
        let code = app.textFields["login-code"]
        waitFor(code, timeout: 20)
        let note = app.descendants(matching: .any)["login-step-note"]
        waitFor(note)
        waitFor(app.buttons["login-code-submit"])
        XCTAssertFalse(app.buttons["login-code-submit"].isEnabled)
        if (note.label).hasPrefix("We sent a 6-digit code") {
            waitFor(app.buttons["login-resend"])
        } else {
            waitFor(app.buttons["login-lost-authenticator"])
        }
        app.buttons["login-start-over"].tap()
        waitFor(app.buttons["login-passkey"])
    }
}
