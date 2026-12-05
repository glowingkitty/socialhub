// Optional profile verification in the native app (fixture demo, -SHFixtures): the "Verify your
// profile" card on the own profile and hiding it (kept after a relaunch), the settings menu
// entry, the required consent, the camera check with a synthetic head that follows the random
// prompts (-SHFakeFace; no camera, no real face), the badge next to the name, the status screen
// and "Remove verification", and the errors (wrong direction, blocked camera, no match).
// Named screenshots match frontend/scripts/apple-reference.mjs: verify-card, verify-consent,
// verify-prompt, verify-done, verify-badge, verify-error-no-match.
//
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac").
// The face match against a real private photo is covered by crates/socialhub-face and the
// live web test; Marco checks the real camera by hand (docs/specs/profile-verification.md).
//
// Web counterparts: frontend/tests/flows/verification.spec.ts
import XCTest

final class VerificationUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }
    private func text(_ app: XCUIApplication, _ value: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", value)).firstMatch
    }
    private func ownProfile(_ app: XCUIApplication) {
        waitFor(app.buttons["my-profile"])
        app.buttons["my-profile"].tap()
        waitFor(any(app, "profile-name"))
    }
    /// After a replaced picture couldn't be confirmed: the card asks to verify again and offers
    /// Restore (web tests/components/verification-previews.spec.ts; reference verify-card-replaced).
    func testTheCardAfterAReplacedPictureOffersVerifyAgainAndRestore() {
        let app = launch(extra: ["-SHVerifyCardReplaced"])
        ownProfile(app)
        waitFor(any(app, "verify-card"))
        XCTAssertTrue(text(app, "Verify your new picture").exists)
        XCTAssertTrue(app.buttons["verify-card-restore"].exists)
        XCTAssertEqual(app.buttons["verify-card-verify"].label, "Verify again")
        XCTAssertFalse(app.buttons["verify-card-hide"].exists, "no Not now after a replaced picture")
        snapshot(app, "\(device)-light-verify-card-replaced")
    }

    private func consentAndStart(_ app: XCUIApplication) {
        waitFor(any(app, "verify-flow"))
        let start = app.buttons["verify-start"]
        waitFor(start)
        XCTAssertFalse(start.isEnabled, "Start camera needs the consent first")
        app.buttons["verify-consent"].tap()
        XCTAssertTrue(start.isEnabled)
        start.tap()
    }

    func testTheCardCanBeHiddenAndVerificationStaysInTheSettingsMenu() {
        let app = launch(extra: ["-SHFakeFace"])
        ownProfile(app)
        waitFor(any(app, "verify-card"))
        snapshot(app, "\(device)-light-verify-card")
        app.buttons["verify-card-hide"].tap()
        XCTAssertTrue(any(app, "verify-card").waitForNonExistence(timeout: 3))
        waitFor(text(app, "You can verify your profile any time from the settings menu."))
        app.terminate()

        // Still hidden after a relaunch; the settings menu opens the flow.
        let again = launch(extra: ["-SHFakeFace", "-SHKeepVerification"])
        ownProfile(again)
        XCTAssertFalse(any(again, "verify-card").waitForExistence(timeout: 2))
        again.buttons["profile-back"].firstMatch.tapIfExists()
        waitFor(again.buttons["open-menu"])
        again.buttons["open-menu"].tap()
        tapMenuItem(again, "menu-verify")
        waitFor(any(again, "verify-flow"))
        waitFor(text(again, "No video, photos or face data are saved or sent."))
        again.buttons["verify-cancel"].tap()
        XCTAssertTrue(any(again, "verify-flow").waitForNonExistence(timeout: 3))
    }

    func testASyntheticPersonFollowsThePromptsAndGetsTheBadge() {
        let app = launch(extra: ["-SHFakeFace"])
        ownProfile(app)
        app.buttons["verify-card-verify"].tap()
        waitFor(any(app, "verify-flow"))
        snapshot(app, "\(device)-light-verify-consent")
        consentAndStart(app)
        // A prompt with its arrow appears after the warm-up.
        let arrow = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", "verify-arrow-")).firstMatch
        waitFor(arrow, timeout: 20)
        snapshot(app, "\(device)-light-verify-prompt")
        waitFor(app.buttons["verify-done"], timeout: 40)
        waitFor(text(app, "Demo: saved on this device only."))
        snapshot(app, "\(device)-light-verify-done")
        app.buttons["verify-done"].tap()

        // The badge next to the own name; the card is gone.
        waitFor(any(app, "verified-badge"))
        XCTAssertFalse(any(app, "verify-card").exists)
        snapshot(app, "\(device)-light-verify-badge")

        // The settings menu shows the status; "Remove verification" takes the badge away again.
        app.buttons["profile-back"].firstMatch.tapIfExists()
        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "privacy")
        let entry = app.buttons["menu-verify"]
        waitFor(entry)
        XCTAssertEqual(entry.label, "Profile verified")
        tapMenuItem(app, "menu-verify")
        waitFor(text(app, "Verified on"))
        app.buttons["verify-remove"].tap()
        waitFor(text(app, "Verification removed."))
        ownProfile(app)
        XCTAssertFalse(any(app, "verified-badge").waitForExistence(timeout: 2))
        waitFor(any(app, "verify-card"))
    }

    func testTurningTheWrongWayFailsWithARetry() {
        let app = launch(extra: ["-SHFakeFace", "-SHFakeFaceWrong"])
        ownProfile(app)
        app.buttons["verify-card-verify"].tap()
        consentAndStart(app)
        waitFor(text(app, "That was the other direction."), timeout: 30)
        app.buttons["verify-try-again"].tap()
        waitFor(app.buttons["verify-start"])
    }

    func testABlockedCameraExplainsHowToAllowIt() {
        let app = launch(extra: ["-SHFakeFace", "-SHFakeFaceCamera", "denied"])
        ownProfile(app)
        app.buttons["verify-card-verify"].tap()
        consentAndStart(app)
        waitFor(text(app, "Camera access is blocked."))
        XCTAssertTrue(app.buttons["verify-try-again"].exists)
    }

    /// The error screen for a face that doesn't match (its screenshot pairs with the web preview).
    func testNoMatchErrorScreen() {
        let app = launch(extra: ["-SHFakeFace", "-SHVerificationPreview", "no_match"])
        waitFor(any(app, "verify-flow"))
        waitFor(text(app, "Your face didn’t match your private photo."))
        snapshot(app, "\(device)-light-verify-error-no-match")
    }
}

private extension XCUIElement {
    func tapIfExists() {
        if waitForExistence(timeout: 1), isHittable { tap() }
    }
}
