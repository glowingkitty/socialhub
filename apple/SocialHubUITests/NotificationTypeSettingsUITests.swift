// Settings → Notifications → "Notify me about" (docs/specs/push-notifications.md
// "Content notifications"): five switches, all on by default; the demo keeps a change on this
// device. Named screenshot: <device>-light-settings-notification-types (web reference: the
// `NotificationTypeSettings` component preview, default and `demo` variants).
import XCTest

final class NotificationTypeSettingsUITests: SocialHubUITestCase {
    func testSwitchesDefaultOnAndToggle() {
        let app = launch()
        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "notifications")
        let labels = ["messages": "New messages", "groups": "Group messages", "calls": "Calls", "likes": "Likes", "comments": "Comments"]
        for (key, label) in labels {
            let row = app.buttons["notify-\(key)"]
            waitFor(row)
            XCTAssertEqual(row.label, label)
            XCTAssertEqual(row.value as? String, "On", key)
        }
        snapshot(app, "\(device)-light-settings-notification-types")
        // Where they arrive is one tap away, under the section's "Learn more".
        openSettingsSheet(app, "notifications-types-more")
        let note = app.staticTexts["notify-note"]
        waitFor(note)
        XCTAssertEqual(note.label, "On this device. Muted chats never notify.")
        closeSettingsSheet(app)

        let likes = app.buttons["notify-likes"]
        likes.tap()
        expectation(for: NSPredicate(format: "value == %@", "Off"), evaluatedWith: likes)
        waitForExpectations(timeout: 5)
        likes.tap()
        expectation(for: NSPredicate(format: "value == %@", "On"), evaluatedWith: likes)
        waitForExpectations(timeout: 5)
    }
}
