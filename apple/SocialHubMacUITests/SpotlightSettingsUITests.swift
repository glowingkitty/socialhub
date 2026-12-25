// The Mac has the Privacy setting "Show SocialHub in Spotlight" too, and contact links open the
// profile (Features/Privacy/SpotlightSearch.swift, Features/People/AppModel+ContactActions.swift).
// Named states: mac-light-spotlight-contacts, mac-light-contact-link-profile.
// Web counterpart: none (system search is native-only).
import XCTest

final class SpotlightSettingsUITests: XCTestCase {
    private func capture(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = "mac-light-" + name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHAppearance", "light"]
        app.launchWithWindow()
        return app
    }

    func testSpotlightSettingOnMac() {
        let app = launch()
        app.buttons["open-menu"].click()
        let privacy = app.buttons["settings-group-privacy"]
        XCTAssertTrue(privacy.waitForExistence(timeout: 5))
        privacy.click()
        let setting = app.buttons["spotlight-search-setting"]
        XCTAssertTrue(setting.waitForExistence(timeout: 5))
        XCTAssertEqual(setting.value as? String, "On")
        let summary = app.descendants(matching: .any)["spotlight-search-summary"].firstMatch
        // A Mac static text carries its words in the value, an iOS one in the label.
        let words = summary.label + " " + ((summary.value as? String) ?? "")
        XCTAssertTrue(words.contains("contacts"), words)
        capture(app, "spotlight-contacts")
        setting.click()
        XCTAssertEqual(setting.value as? String, "Off")
    }

    // The contact deep link is checked on iPhone and iPad (ContactShortcutsUITests): on the Mac,
    // XCUIApplication.open(_:) starts a second app instance, so it cannot reach the window under test.
}
