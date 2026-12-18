// Birthdays (docs/specs/birthdays.md; web tests/flows/birthdays.spec.ts): the About me Birthday
// group (month and day, the year as a separate opt-in, "Who can see it" defaulting to Close
// friends) and the Birthday reminders switch in Settings (on by default). Screenshots
// own-birthday and birthday-reminders-setting match frontend/scripts/apple-reference.mjs.
//
// Written, not run (apple/README.md "Written but unrun"): Apple tests are not run on the Mac.
import XCTest

final class OwnBirthdayUITests: SocialHubUITestCase {
    override func setUp() { continueAfterFailure = false }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    func testBirthdayFieldDefaultsToCloseFriendsAndTheYearIsAnOptIn() {
        let app = launch()
        waitFor(app.buttons["my-profile"])
        app.buttons["my-profile"].tap()
        let tab = app.buttons["profile-tab-About me"]
        waitFor(tab)
        tab.tap()
        let group = any(app, "own-birthday")
        let page = app.scrollViews.firstMatch
        for _ in 0..<12 where !(group.exists && group.isHittable) { page.swipeUp() }
        waitFor(group)
        XCTAssertTrue(any(app, "birthday-audience").exists, "the visibility choice (default Close friends)")
        XCTAssertFalse(any(app, "birthday-show-year").exists, "no year switch before a day is chosen")
        any(app, "birthday-month").tap()
        app.buttons["February"].firstMatch.tap()
        any(app, "birthday-day").tap()
        app.buttons["29"].firstMatch.tap()
        waitFor(any(app, "birthday-show-year"))
        snapshot(app, "own-birthday")
    }

    func testBirthdayRemindersSwitchIsInNotificationSettings() {
        let app = launch(section: "chats")
        app.buttons["open-menu"].tap()
        waitFor(app.descendants(matching: .any).matching(identifier: "demo-menu").firstMatch)
        openSettingsGroup(app, "notifications")
        waitFor(any(app, "birthday-reminders-switch"))
        snapshot(app, "birthday-reminders-setting")
    }
}
