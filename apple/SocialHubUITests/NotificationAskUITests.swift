// Asking for notification permission in context (docs/specs/notification-permission.md): the
// explanation card when a chat with a message from someone else opens, "Not now" → the chat
// list's "Notifications are off" banner (closed for good with ×), the reminder card for another
// moment kind, and nothing at launch. The system is never asked in UI tests: `-SHNotificationAsk
// <permission>` turns the flow on with a fixed permission, `-SHNotificationAskState <json>` sets
// the stored state. Named screenshots match the web states notification-ask-explain,
// notification-ask-remind and notification-ask-banner (frontend/scripts/apple-reference.mjs).
import XCTest

final class NotificationAskUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func testNothingAtLaunch() {
        let app = launch(section: "chats", extra: ["-SHNotificationAsk", "default"])
        waitFor(app.buttons["chat-christopher"])
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(element(app, "notification-ask-explain").exists)
        XCTAssertFalse(element(app, "notifications-off-banner").exists)
    }

    func testExplainCardWhenAChatOpensThenTheBanner() {
        let app = launch(section: "chats", extra: ["-SHNotificationAsk", "default"])
        waitFor(app.buttons["chat-christopher"])
        app.buttons["chat-christopher"].tap()
        let card = element(app, "notification-ask-explain")
        waitFor(card)
        XCTAssertEqual(app.staticTexts["notification-ask-title"].label, "Get notified when Christopher replies")
        XCTAssertEqual(app.staticTexts["notification-ask-body"].label,
                       "SocialHub tells you about new messages and calls, even when the app is closed. Previews stay end-to-end encrypted.")
        XCTAssertEqual(app.buttons["notification-ask-turn-on"].label, "Turn on notifications")
        XCTAssertEqual(app.buttons["notification-ask-not-now"].label, "Not now")
        app.buttons["notification-ask-not-now"].tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 3))

        // Back on the list: the banner; another chat asks nothing (one card per moment kind).
        app.buttons["breadcrumb"].tap()
        let banner = element(app, "notifications-off-banner")
        waitFor(banner)
        XCTAssertEqual(app.staticTexts["notifications-off-text"].label, "Notifications are off. You won’t hear about new messages.")
        XCTAssertEqual(app.buttons["notifications-off-turn-on"].label, "Turn on")
        app.buttons["chat-lena"].tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(element(app, "notification-ask-explain").exists)
        XCTAssertFalse(element(app, "notification-ask-remind").exists)
        app.buttons["breadcrumb"].tap()
        waitFor(banner)
        app.buttons["notifications-off-close"].tap()
        XCTAssertTrue(banner.waitForNonExistence(timeout: 3))
    }

    func testReminderCardForAnotherMomentOpensSettingsWhenDenied() {
        let state = #"{"asked":true,"reminded":["post"],"bannerClosed":false}"#
        let app = launch(section: "chats", extra: ["-SHNotificationAsk", "denied", "-SHNotificationAskState", state])
        waitFor(element(app, "notifications-off-banner"))
        app.buttons["chat-christopher"].tap()
        let card = element(app, "notification-ask-remind")
        waitFor(card)
        XCTAssertEqual(app.staticTexts["notification-ask-title"].label, "Get notified when Christopher replies")
        XCTAssertEqual(app.staticTexts["notification-ask-body"].label, "Notifications are off for SocialHub.")
        XCTAssertEqual(app.buttons["notification-ask-turn-on"].label, "Turn on in Settings")
        app.buttons["notification-ask-not-now"].tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 3))
    }

    func testGrantedShowsNothing() {
        let app = launch(section: "chats", extra: ["-SHNotificationAsk", "granted"])
        waitFor(app.buttons["chat-christopher"])
        app.buttons["chat-christopher"].tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(element(app, "notification-ask-explain").exists)
    }

    /// Named screenshots for the web comparison.
    func testNotificationAskScreenshots() {
        var app = launch(section: "chats", extra: ["-SHNotificationAsk", "default"])
        waitFor(app.buttons["chat-christopher"])
        app.buttons["chat-christopher"].tap()
        waitFor(element(app, "notification-ask-explain"))
        Thread.sleep(forTimeInterval: 0.6)
        snapshot(app, "\(device)-light-notification-ask-explain")
        app.buttons["notification-ask-not-now"].tap()
        app.buttons["breadcrumb"].tap()
        waitFor(element(app, "notifications-off-banner"))
        Thread.sleep(forTimeInterval: 0.6)
        snapshot(app, "\(device)-light-notification-ask-banner")
        app.terminate()

        let state = #"{"asked":true,"reminded":["post"],"bannerClosed":true}"#
        app = launch(section: "chats", extra: ["-SHNotificationAsk", "denied", "-SHNotificationAskState", state])
        waitFor(app.buttons["chat-christopher"])
        app.buttons["chat-christopher"].tap()
        waitFor(element(app, "notification-ask-remind"))
        Thread.sleep(forTimeInterval: 0.6)
        snapshot(app, "\(device)-light-notification-ask-remind")
    }
}
