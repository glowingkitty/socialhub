// Settings → Notifications and reminders → "Send test notification"
// (docs/specs/push-notifications.md). In the demo (no account) the device shows the test itself
// and the row says so; accounts list every device's result from the server (kit PushTestTests).
// Screenshots: <device>-light-settings-push-test (web: ReminderSettings preview `tested`).
//
// Web counterparts: frontend/src/lib/components/ReminderSettings.tsx, frontend/src/lib/push-test.ts
// These run on simulators only on Marco's Mac (apple/README.md), never in the cloud or on the dev server.
import XCTest

final class PushTestUITests: SocialHubUITestCase {
    func testSendTestNotificationListsThisDevice() {
        let app = launch()
        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "notifications")
        let send = app.buttons["push-test-send"]
        waitFor(send)
        XCTAssertEqual(send.label, "Send test notification")
        send.tap()
        let line = app.descendants(matching: .any)["push-test-line"].firstMatch
        waitFor(line)
        XCTAssertTrue(line.label.contains("Shown here"), line.label)
        snapshot(app, "\(device)-light-settings-push-test")
    }
}
