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

    private func press(_ app: XCUIApplication, _ identifier: String, line: UInt = #line) {
        let button = app.buttons[identifier].firstMatch
        waitFor(button, timeout: 20, line: line)
        for _ in 0..<5 where !button.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(button.isEnabled, "\(identifier) is disabled", line: line)
        button.tap()
    }

    /// From "Sign up" to the start screen: account, private name and face photo, then the optional steps skipped.
    func testANewAccountReachesTheStartScreen() {
        let app = form()
        typeText(into: app.textFields["signup-email"], "new@example.org")
        press(app, "signup-submit")
        let code = app.textFields["signup-code"]
        waitFor(code, timeout: 20)
        typeText(into: code, "123456")
        typeText(into: app.textFields["signup-username"], "new_person")
        typeText(into: app.secureTextFields["signup-password"], "plain words for a test 7")
        typeText(into: app.secureTextFields["signup-confirm-password"], "plain words for a test 7")
        press(app, "signup-submit")

        let name = app.textFields["signup-private-name"]
        waitFor(name, timeout: 20)
        XCTAssertFalse(app.buttons["profile-photos-continue"].isEnabled, "the face photo is required")
        typeText(into: name, "Robin")
        press(app, "profile-image-choose-private")
        press(app, "profile-image-use-private")
        let next = app.buttons["profile-photos-continue"].firstMatch
        XCTAssertEqual(XCTWaiter().wait(for: [expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: next)], timeout: 30), .completed)
        snapshot(app, "\(device)-light-signup-face-photo")
        press(app, "profile-photos-continue")
        XCTAssertTrue(name.waitForNonExistence(timeout: 20))
        press(app, "profile-photos-skip") // public photo
        waitFor(app.staticTexts["profile-photos-title"].firstMatch, timeout: 20)
        press(app, "profile-photos-skip") // backgrounds
        press(app, "profile-interests-skip")
        let people = app.buttons["Skip for now"].firstMatch
        waitFor(people, timeout: 20)
        people.tap()
        XCTAssertTrue(people.waitForNonExistence(timeout: 10))
        XCTAssertFalse(app.buttons["guest-signup"].exists)
        let chats = app.buttons["tab-chats"].firstMatch
        waitFor(chats)
        XCTAssertTrue(chats.isHittable, "nothing covers the start screen")
        snapshot(app, "\(device)-light-signup-finished")
    }
}
