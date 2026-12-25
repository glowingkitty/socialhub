// Web counterpart: frontend/tests/real/profile-sheet-login.spec.ts.
import XCTest

final class ProfileSheetLoginUITests: XCTestCase {
    func testProfileImageOpensLoginAndBackKeepsDraft() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHReduceMotion", "-SHAppearance", "light", "-SHSection", "people"]
        app.launchWithWindow()

        let profile = app.buttons["my-profile"].firstMatch
        XCTAssertTrue(profile.waitForExistence(timeout: 10))
        profile.click()
        let login = app.buttons["local-profile-login"]
        XCTAssertTrue(login.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["local-profile-continue"].isHittable)
        snapshot(app, "mac-light-guest-profile-choice")

        let name = app.textFields["local-profile-name"]
        name.click()
        name.typeText("Mika")
        login.click()
        XCTAssertTrue(app.buttons["login-passkey"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.secureTextFields["login-password"].exists)
        snapshot(app, "mac-light-guest-profile-login")

        app.buttons["profile-login-back"].click()
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        XCTAssertEqual(name.value as? String, "Mika")
        XCTAssertFalse(app.buttons["login-passkey"].exists)
    }

    private func snapshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
