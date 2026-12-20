// Proof screenshots of what has no web counterpart (Apple CI keeps attachments named `proof-…`):
// the event Live Activity and the "In 1 hour" event reminder with its picture, seen in
// Notification Center. The app's `-SHProofLockScreen` adds a joined event at xHain that starts in
// 75 minutes (LockScreenProof.swift). Web counterpart for the reminder text:
// frontend/tests/unit/event-reminders.spec.ts.
import XCTest

final class LockScreenProofUITests: SocialHubUITestCase {
    func testEventLiveActivityAndReminderOnTheLockScreen() throws {
        guard UIDevice.current.userInterfaceIdiom == .phone else { throw XCTSkip("Live Activities: iPhone only") }
        let app = launch(section: "events", extra: ["-SHProofLockScreen"])
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.alerts.buttons["Allow"].firstMatch
        if allow.waitForExistence(timeout: 10) { allow.tap() }
        // The app starts the Live Activity while it is in the foreground (within a few seconds).
        sleep(6)
        proof(app.screenshot(), "proof-events-app")
        XCUIDevice.shared.press(.home)
        // The proof reminder fires 12 s after it was scheduled: catch the banner.
        let banner = springboard.otherElements.matching(NSPredicate(format: "label CONTAINS[c] 'In 1 hour'")).firstMatch
        if banner.waitForExistence(timeout: 20) { proof(XCUIScreen.main.screenshot(), "proof-reminder-banner") }
        sleep(4)
        // Notification Center: the Live Activity on top, the reminder below.
        let top = springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.002))
        top.press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.75)))
        sleep(3)
        proof(XCUIScreen.main.screenshot(), "proof-lock-screen")
        // Long-press the reminder: the expanded notification with the bigger picture.
        let reminder = springboard.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'In 1 hour'")).firstMatch
        if reminder.waitForExistence(timeout: 5) {
            reminder.press(forDuration: 1.2)
            sleep(2)
            proof(XCUIScreen.main.screenshot(), "proof-reminder-expanded")
        }
    }

    private func proof(_ screenshot: XCUIScreenshot, _ name: String) {
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
