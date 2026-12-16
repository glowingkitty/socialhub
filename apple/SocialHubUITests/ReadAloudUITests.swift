// Web counterparts: chat-read-aloud.spec.ts and chat-message-display.spec.ts.
import XCTest

final class ReadAloudUITests: SocialHubUITestCase {
    func testOlderChatTimeAndSpokenMessageProgress() {
        checkSpokenMessageProgress(appearance: "light")
    }

    func testSpokenMessageProgressInDarkMode() {
        checkSpokenMessageProgress(appearance: "dark")
    }

    private func checkSpokenMessageProgress(appearance: String) {
        let app = openChat(appearance: appearance, flags: [
            "-SHChatMessageState", "older", "-SHTestReadAloudPlayback",
            "-AppleLocale", "en_US", "-AppleLanguages", "(en)",
        ])
        let message = row("message-state-fixture", in: app)
        let text = message.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Bring the little lamp")).firstMatch
        waitFor(text)
        let timestamp = message.staticTexts.matching(identifier: "message-sent-time")
            .matching(NSPredicate(format: "label CONTAINS %@", "2026")).firstMatch
        waitFor(timestamp)
        XCTAssertEqual(message.buttons.count, 0)
        snapshot(app, "\(device)-\(appearance)-chat-older-message")
        let width = message.frame.width
        speak(message, in: app, screenshot: "\(device)-\(appearance)-chat-speak-message-menu")
        let stop = app.buttons["voice-mini-stop"]
        waitFor(stop)
        XCTAssertEqual(message.frame.width, width, accuracy: 1)
        snapshot(app, "\(device)-\(appearance)-chat-read-aloud-progress")
        XCTAssertTrue(stop.waitForNonExistence(timeout: 7))
        XCTAssertTrue(text.exists)
        snapshot(app, "\(device)-\(appearance)-chat-read-aloud-complete")
    }

    func testMenuStartsTheChainIncludingOwnMessages() {
        let app = openChat(flags: ["-SHTestReadAloudPlayback"])
        let first = row("m1", in: app)
        speak(first, in: app)
        waitForCurrent(first)
        waitForCurrent(row("m2", in: app))
        snapshot(app, "\(device)-light-chat-read-aloud-own-progress")
        waitForCurrent(row("m3", in: app))
        app.buttons["voice-mini-stop"].tap()
        XCTAssertTrue(app.buttons["voice-mini-stop"].waitForNonExistence(timeout: 4))
    }

    func testUnreadPillPlaysOnlyUnreadRowsInOrder() {
        let app = openChat(flags: ["-SHTestReadAloudPlayback"])
        let pill = app.buttons["read-aloud-new"]
        waitFor(pill)
        XCTAssertEqual(pill.label, "Speak new messages")
        let divider = app.descendants(matching: .any)["chat-unread-divider"].firstMatch
        waitFor(divider)
        XCTAssertGreaterThanOrEqual(pill.frame.minY, divider.frame.maxY)
        snapshot(app, "\(device)-light-chat-speak-new-messages")
        pill.tap()
        XCTAssertTrue(pill.waitForNonExistence(timeout: 4))
        waitForCurrent(row("m1", in: app))
        waitForCurrent(row("m3", in: app))
        XCTAssertFalse(row("m2", in: app).isSelected)
        XCTAssertTrue(app.buttons["voice-mini-stop"].waitForNonExistence(timeout: 7))
    }

    func testSpeakMessagePromptsForTheOptionalModelAndShowsDownloadProgress() {
        let app = openChat(flags: ["-SHTestReadAloudDownload"])
        speak(row("m1", in: app), in: app)
        let confirm = app.buttons["confirm-ok"]
        waitFor(confirm)
        XCTAssertTrue(app.staticTexts["Download speech model?"].exists)
        snapshot(app, "\(device)-light-read-aloud-download")
        confirm.tap()
        let ring = app.buttons["read-aloud-download-ring"]
        waitFor(ring)
        XCTAssertTrue(ring.label.contains("44"), ring.label)
        snapshot(app, "\(device)-light-read-aloud-ring")
        ring.tap()
        let cancel = app.buttons["read-aloud-download-cancel"]
        waitFor(cancel)
        snapshot(app, "\(device)-light-read-aloud-details")
        cancel.tap()
        XCTAssertTrue(ring.waitForNonExistence(timeout: 4))
    }

    #if os(iOS)
    func testReadAloudAdvancesAcrossMessagesWhileHomeIsVisible() {
        let app = openChat(flags: ["-SHTestReadAloudPlayback"])
        let first = row("m1", in: app)
        speak(first, in: app)
        waitForCurrent(first)
        snapshot(app, "\(device)-light-read-aloud-background-playing")
        XCUIDevice.shared.press(.home)
        // The first two four-second speech fixtures finish while the Home screen is visible.
        let elapsed = expectation(description: "The third clip starts while the app is backgrounded")
        DispatchQueue.main.asyncAfter(deadline: .now() + 9) { elapsed.fulfill() }
        wait(for: [elapsed], timeout: 11)
        app.activate()
        waitForCurrent(row("m3", in: app))
        app.buttons["voice-mini-stop"].tap()
    }
    #endif

    private func openChat(appearance: String = "light", flags: [String]) -> XCUIApplication {
        let app = launch(appearance: appearance, section: "chats", extra: flags)
        let chat = app.buttons["chat-christopher"]
        waitFor(chat)
        chat.tap()
        return app
    }

    private func row(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["chat-message-row-\(id)"].firstMatch
    }

    private func speak(_ message: XCUIElement, in app: XCUIApplication, screenshot: String? = nil) {
        waitFor(message)
        let point = message.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        #if os(macOS)
        point.rightClick()
        #else
        point.press(forDuration: 0.62)
        #endif
        let action = app.buttons["message-action-speak"]
        waitFor(action)
        XCTAssertEqual(action.label, "Speak message")
        if let screenshot { snapshot(app, screenshot) }
        action.tap()
    }

    private func waitForCurrent(_ row: XCUIElement) {
        XCTAssertTrue(row.wait(for: \.isSelected, toEqual: true, timeout: 7))
    }
}
