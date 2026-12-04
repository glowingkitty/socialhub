import XCTest

final class PasskeyEntryUITests: SocialHubUITestCase {
    func testOpeningLoginDirectlyShowsPasskeyBeforeEmail() {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHReduceMotion", "-SHSection", "people"]
        app.launch()

        let settings = app.buttons["open-menu"].firstMatch
        waitFor(settings)
        settings.tap()
        tapMenuItem(app, "menu-log-in")

        let passkey = app.buttons["login-passkey"]
        waitFor(passkey)
        XCTAssertTrue(passkey.isHittable)
        let email = app.textFields["login-email"]
        waitFor(email)
        XCTAssertLessThan(passkey.frame.minY, email.frame.minY)
        snapshot(app, "\(device)-light-account-login")
    }
}
