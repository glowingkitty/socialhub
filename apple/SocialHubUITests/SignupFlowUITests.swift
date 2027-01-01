// A complete new signup through the app's real screens, from "Sign up" to the start screen, on a
// scripted core (SignupTestCore.swift): the form with its email code, the public picture, the
// private name and face photo, backgrounds, interests and your people. The system photo picker and
// the on-device face check are stood in for; frontend/tests/real covers the server side.
//
// Web counterparts: frontend/tests/real/onboarding-daily.spec.ts, lockdown.spec.ts
import XCTest

final class SignupFlowUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// Scrolls a sheet until the button can be tapped (the keyboard or a small screen may hide it).
    private func press(_ app: XCUIApplication, _ identifier: String, line: UInt = #line) {
        let button = app.buttons[identifier].firstMatch
        waitFor(button, timeout: 20, line: line)
        for _ in 0..<5 where !button.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(button.isEnabled, "\(identifier) is disabled", line: line)
        button.tap()
    }

    /// Creates the account and stops at the face step.
    private func signUp() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHSignupTest", "-SHReduceMotion", "-SHSeed", Self.seed, "-SHAppearance", "light",
                               "-SHLook", "refined", "-SHSection", "people"]
        app.launch()
        press(app, "guest-signup")
        let email = app.textFields["signup-email"]
        waitFor(email, timeout: 20)
        typeText(into: email, "new@example.org")
        press(app, "signup-submit")
        let code = app.textFields["signup-code"]
        waitFor(code)
        typeText(into: code, "123456")
        typeText(into: app.textFields["signup-username"], "new_person")
        typeText(into: app.secureTextFields["signup-password"], "plain words for a test 7")
        typeText(into: app.secureTextFields["signup-confirm-password"], "plain words for a test 7")
        press(app, "signup-submit")

        waitFor(app.staticTexts["Step 1 of 5 · optional"], timeout: 20)
        press(app, "profile-photos-skip")
        waitFor(app.textFields["signup-private-name"])
        return app
    }

    /// Backgrounds, interests and your people, then the signed-in start screen.
    private func finish(_ app: XCUIApplication) {
        waitFor(app.buttons["profile-photos-skip"], timeout: 20)
        XCTAssertFalse(app.textFields["signup-private-name"].exists)
        press(app, "profile-photos-skip")
        press(app, "profile-interests-skip")
        let people = app.buttons["Skip for now"].firstMatch
        waitFor(people)
        people.tap()
        XCTAssertTrue(people.waitForNonExistence(timeout: 10))
        // Signed in, and no signup step comes back by itself.
        XCTAssertFalse(any(app, "profile-photos-sheet").waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["guest-signup"].exists)
        let chats = app.buttons["tab-chats"].firstMatch
        waitFor(chats)
        XCTAssertTrue(chats.isHittable, "nothing covers the start screen")
    }

    func testANewAccountWithAFacePhotoReachesTheStartScreen() {
        let app = signUp()
        let next = app.buttons["profile-photos-continue"]
        XCTAssertFalse(next.isEnabled, "the face photo is required")
        press(app, "pps-choose")
        press(app, "profile-image-use-private")
        let changed = app.buttons.matching(NSPredicate(format: "identifier == 'pps-choose' AND label == 'Change photo'")).firstMatch
        waitFor(changed, timeout: 30)
        // The private name is required too.
        press(app, "profile-photos-continue")
        XCTAssertEqual(any(app, "signup-private-name-help").label, "Add the name you introduce yourself with.")
        typeText(into: app.textFields["signup-private-name"], "Robin")
        snapshot(app, "\(device)-light-signup-face-photo")
        press(app, "profile-photos-continue")
        finish(app)
        snapshot(app, "\(device)-light-signup-finished")
    }

    /// "I'd rather not" offers a drawing and turns Lockdown on: neither photo nor name, and nothing asks again.
    func testANewAccountInLockdownReachesTheStartScreenWithoutAPhoto() {
        let app = signUp()
        press(app, "face-rather-not")
        press(app, "drawn-use")
        waitFor(any(app, "face-lockdown-note"), timeout: 20)
        snapshot(app, "\(device)-light-signup-lockdown")
        press(app, "profile-photos-continue")
        finish(app)
    }
}
