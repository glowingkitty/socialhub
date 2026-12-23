// Reply reminders and the Unanswered filter (docs/specs/chat-reminders.md): waiting chats are
// marked and announced to VoiceOver, the filter shows only them, settings offer the delay
// (default 2 days, Off) with the permission note, and manual reminders keep the same presets as
// the web (In 1 hour, This evening, Tomorrow morning, Next week, custom). Named screenshots
// chats-unanswered and reply-reminders-settings match frontend/scripts/apple-reference.mjs.
// The timing and notification wording are covered by kit tests (ReplyRemindersTests,
// ReminderPlanTests); UI tests never schedule real notifications (-SHUITest).
//
// Web counterparts: frontend/tests/flows/reply-reminders.spec.ts,
// frontend/tests/flows/chat-swipe.spec.ts
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac").
import XCTest

final class ChatRemindersUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func openFilter(_ app: XCUIApplication) {
        revealControlsIfNeeded(app)
        waitFor(app.buttons["open-filter"])
        app.buttons["open-filter"].tap()
        waitFor(app.buttons["chats-unanswered-toggle"])
    }

    func testWaitingChatsAreMarkedAndTheUnansweredFilterShowsOnlyThem() {
        let app = launch(section: "chats")
        waitFor(app.buttons["chat-christopher"])
        // Christopher, Friday Makers and Sofia wrote last; Lena's chat ends with your message.
        XCTAssertTrue(app.buttons["chat-christopher"].label.contains("waiting for your reply"))
        XCTAssertFalse(app.buttons["chat-lena"].label.contains("waiting for your reply"))

        openFilter(app)
        XCTAssertEqual(app.buttons["chats-unanswered-toggle"].label, "Unanswered")
        app.buttons["chats-unanswered-toggle"].tap()
        XCTAssertTrue(app.buttons["chats-unanswered-toggle"].isSelected)
        app.buttons["filter-apply"].tap()
        waitFor(app.descendants(matching: .any)["chats-filtered-hint"])
        XCTAssertEqual(app.staticTexts["chats-filtered-label"].label, "Filtered: Unanswered")
        XCTAssertTrue(app.buttons["chat-lena"].waitForNonExistence(timeout: 3))
        for id in ["christopher", "makers", "sofia"] { XCTAssertTrue(app.buttons["chat-\(id)"].exists, id) }

        // Replying ends the wait: Christopher leaves the filtered list.
        app.buttons["chat-christopher"].tap()
        let field = app.descendants(matching: .any).matching(identifier: "message-field").firstMatch
        waitFor(field)
        field.tap()
        typeText(into: field, "See you at six")
        app.buttons["send-message"].tap()
        app.buttons["breadcrumb"].tap()
        waitFor(app.buttons["chat-sofia"])
        XCTAssertTrue(app.buttons["chat-christopher"].waitForNonExistence(timeout: 3))
    }

    func testSettingsOfferTheDelayAndOff() {
        let app = launch(section: "chats")
        app.buttons["open-menu"].tap()
        waitFor(app.descendants(matching: .any).matching(identifier: "demo-menu").firstMatch)
        openSettingsGroup(app, "notifications")
        // A row with the delay that opens the choices in the bottom sheet; the note is under
        // the Reminders section's "Learn more".
        XCTAssertEqual(app.buttons["reply-reminders"].firstMatch.value as? String, "After 2 days")
        openSettingsSheet(app, "reply-reminders")
        let labels = (0..<6).map { app.buttons["reply-reminders-\($0)"].label }
        XCTAssertEqual(labels, ["Off", "After 1 hour", "After 1 day", "After 2 days", "After 3 days", "After 1 week"])
        XCTAssertTrue(app.buttons["reply-reminders-3"].isSelected, "2 days by default")
        closeSettingsSheet(app)
        openSettingsSheet(app, "notifications-reminders-more")
        XCTAssertTrue(app.staticTexts["reply-reminders-note"].label.contains("Allow notifications to get reminders while SocialHub is closed."))
        closeSettingsSheet(app)
        waitFor(app.buttons["reply-reminders-allow"])
        openSettingsSheet(app, "reply-reminders")
        app.buttons["reply-reminders-0"].tap()
        XCTAssertTrue(app.buttons["reply-reminders-0"].waitForNonExistence(timeout: 3), "choosing closes the sheet")
        XCTAssertEqual(app.buttons["reply-reminders"].firstMatch.value as? String, "Off")
        openSettingsSheet(app, "notifications-reminders-more")
        XCTAssertTrue(app.staticTexts["reply-reminders-note"].label.contains("No reminders for chats waiting for your reply."))
        closeSettingsSheet(app)
        XCTAssertTrue(app.buttons["reply-reminders-allow"].waitForNonExistence(timeout: 2))
        openSettingsSheet(app, "reply-reminders")
        app.buttons["reply-reminders-1"].tap()
        openSettingsSheet(app, "reply-reminders")
        XCTAssertTrue(app.buttons["reply-reminders-1"].isSelected)
        closeSettingsSheet(app)
    }

    func testManualReminderPresetsMatchTheWeb() {
        let app = launch(section: "chats")
        waitFor(app.buttons["chat-lena"])
        let row = app.buttons["chat-lena"]
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 120, dy: 0)))
        waitFor(app.buttons["swipe-remind-lena"])
        app.buttons["swipe-remind-lena"].tap()
        waitFor(app.staticTexts["Remind me about Lena"])
        for (id, label) in [("1h", "In 1 hour"), ("evening", "This evening"), ("morning", "Tomorrow morning"), ("week", "Next week")] {
            XCTAssertTrue(app.buttons["remind-\(id)"].label.hasPrefix(label), label)
        }
        app.buttons["remind-morning"].tap()
        let chip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reminder Tomorrow 09:00'")).firstMatch
        waitFor(chip)
        // A manual reminder means no reply reminder for that chat; editing moves it.
        chip.tap()
        waitFor(app.staticTexts["Remind me about Lena"])
        app.buttons["remind-week"].tap()
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reminder Tomorrow'")).firstMatch.waitForNonExistence(timeout: 3))
        waitFor(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reminder '")).firstMatch)
    }

    func testReminderScreenshots() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats")
            waitFor(app.buttons["chat-christopher"])
            // Web state `chats-unanswered`.
            openFilter(app)
            app.buttons["chats-unanswered-toggle"].tap()
            app.buttons["filter-apply"].tap()
            waitFor(app.descendants(matching: .any)["chats-filtered-hint"])
            Thread.sleep(forTimeInterval: 0.8)
            snapshot(app, "\(device)-\(appearance)-chats-unanswered")
            app.buttons["chats-filter-clear"].tap()

            // Web state `reply-reminders-settings`.
            app.buttons["open-menu"].tap()
            openSettingsGroup(app, "notifications")
            waitFor(app.buttons["reply-reminders"].firstMatch)
            Thread.sleep(forTimeInterval: 0.6)
            snapshot(app, "\(device)-\(appearance)-reply-reminders-settings")
            app.terminate()
        }
    }
}
