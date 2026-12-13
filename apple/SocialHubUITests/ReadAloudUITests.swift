// Web counterpart: chat-message-display.spec.ts and the chat reference states.
import XCTest

final class ReadAloudUITests: SocialHubUITestCase {
    func testOlderChatTimeAndSpokenMessageProgress() {
        checkSpokenMessageProgress(appearance: "light")
    }

    func testSpokenMessageProgressInDarkMode() {
        checkSpokenMessageProgress(appearance: "dark")
    }

    private func checkSpokenMessageProgress(appearance: String) {
        let app = launch(appearance: appearance, section: "chats", extra: [
            "-SHChatMessageState", "older", "-SHTestReadAloudPlayback",
            "-AppleLocale", "en_US", "-AppleLanguages", "(en)",
        ])
        let chat = app.buttons["chat-christopher"]
        waitFor(chat)
        XCTAssertEqual(chat.value as? String, "Bring the little lamp to the workshop.")
        snapshot(app, "\(device)-\(appearance)-chat-older-list")
        chat.tap()
        let text = app.staticTexts.matching(NSPredicate(format: "label == %@", "Bring the little lamp to the workshop.")).firstMatch
        waitFor(text)
        let timestamp = app.staticTexts.matching(identifier: "message-sent-time")
            .matching(NSPredicate(format: "label CONTAINS %@", "2026")).firstMatch
        waitFor(timestamp)
        snapshot(app, "\(device)-\(appearance)-chat-older-message")
        let message = app.descendants(matching: .any)["chat-message-row-message-state-fixture"]
        let speak = message.buttons["read-aloud-message"]
        waitFor(speak)
        let sentTime = message.staticTexts["message-sent-time"]
        waitFor(sentTime)
        XCTAssertGreaterThanOrEqual(speak.frame.width, 44)
        XCTAssertGreaterThanOrEqual(speak.frame.height, 44)
        XCTAssertLessThan(speak.frame.maxX, sentTime.frame.minX)
        let normalWidth = message.frame.width
        speak.tap()
        XCTAssertTrue(speak.wait(for: \.label, toEqual: "Stop speaking", timeout: 4))
        let progress = expectation(description: "The four-second fixture has played at least one word")
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.25) { progress.fulfill() }
        wait(for: [progress], timeout: 3)
        XCTAssertEqual(message.frame.width, normalWidth, accuracy: 1)
        snapshot(app, "\(device)-\(appearance)-chat-read-aloud-progress")
        XCTAssertTrue(speak.wait(for: \.label, toEqual: "Speak message", timeout: 7))
        XCTAssertTrue(text.exists)
        snapshot(app, "\(device)-\(appearance)-chat-read-aloud-complete")
    }

    func testOutgoingMessageHasNoReadAloudButton() {
        let app = launch(section: "chats", extra: ["-SHChatMessageState", "outgoing", "-SHTestReadAloudDownload"])
        let chat = app.buttons["chat-christopher"]
        waitFor(chat)
        chat.tap()
        let own = app.descendants(matching: .any)["chat-message-row-message-state-fixture"]
        waitFor(own)
        XCTAssertTrue(own.staticTexts["Hey there, how are you?"].exists)
        XCTAssertFalse(own.buttons["read-aloud-message"].exists)
        waitFor(app.buttons.matching(identifier: "read-aloud-message").firstMatch)
        snapshot(app, "\(device)-light-chat-outgoing-message")
    }

    func testSpeakMessagePromptsForTheOptionalModel() {
        let app = launch(section: "chats", extra: ["-SHTestReadAloudDownload"])
        let chat = app.buttons["chat-christopher"]
        waitFor(chat)
        chat.tap()
        let divider = app.descendants(matching: .any)["chat-unread-divider"]
        waitFor(divider)
        snapshot(app, "\(device)-light-chat-first-unread")
        XCTAssertFalse(app.buttons["read-aloud-new"].exists)
        let speak = app.buttons.matching(identifier: "read-aloud-message").firstMatch
        waitFor(speak)
        speak.tap()
        waitFor(app.buttons["confirm-ok"])
        XCTAssertTrue(app.staticTexts["Download speech model?"].exists)
        snapshot(app, "\(device)-light-read-aloud-download")
        app.buttons["confirm-cancel"].tap()
        XCTAssertTrue(app.buttons["confirm-ok"].waitForNonExistence(timeout: 4))
    }
    func testDownloadRingOwnsTheRequestAndOpensDetails() {
        let app = launch(section: "chats", extra: ["-SHTestReadAloudDownload"])
        let chat = app.buttons["chat-christopher"]
        waitFor(chat)
        chat.tap()
        let buttons = app.buttons.matching(identifier: "read-aloud-message")
        let first = buttons.firstMatch
        waitFor(first)
        first.tap()
        let confirm = app.buttons["confirm-ok"]
        waitFor(confirm)
        let note = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Supertonic 3")).firstMatch
        waitFor(note)
        XCTAssertNotNil(note.label.range(of: #"401\s*MB"#, options: .regularExpression), note.label)
        confirm.tap()
        let ring = app.buttons["read-aloud-download-ring"]
        waitFor(ring)
        XCTAssertTrue(ring.isEnabled, ring.label)
        XCTAssertTrue(ring.label.contains("44"), ring.label)
        let other = buttons.firstMatch
        waitFor(other)
        XCTAssertFalse(other.isEnabled)
        snapshot(app, "\(device)-light-read-aloud-ring")

        ring.tap()
        let cancel = app.buttons["read-aloud-download-cancel"]
        waitFor(cancel)
        let amount = app.staticTexts["read-aloud-download-amount"]
        let speed = app.staticTexts["read-aloud-download-speed"]
        waitFor(amount)
        waitFor(speed)
        // The UI can be English while the device's region uses decimal commas.
        XCTAssertNotNil(amount.label.range(of: #"176[.,]4 MB of 401[.,]3 MB"#, options: .regularExpression), amount.label)
        XCTAssertNotNil(speed.label.range(of: #"4[.,]3 MB/s"#, options: .regularExpression), speed.label)
        snapshot(app, "\(device)-light-read-aloud-details")
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 4))
        XCTAssertTrue(buttons.firstMatch.isEnabled, "Read-aloud buttons should be enabled after cancellation")
    }
    func testReadAloudContinuesToTheOwnMessageWithTheReceivedControl() {
        let app = launch(section: "chats", extra: ["-SHTestReadAloudPlayback"])
        let chat = app.buttons["chat-christopher"]
        waitFor(chat)
        chat.tap()
        let first = app.descendants(matching: .any)["chat-message-row-m1"]
        let own = app.descendants(matching: .any)["chat-message-row-m2"]
        let next = app.descendants(matching: .any)["chat-message-row-m3"]
        let start = first.buttons["read-aloud-message"]
        waitFor(start)
        start.tap()
        XCTAssertTrue(start.wait(for: \.label, toEqual: "Stop speaking", timeout: 4))
        XCTAssertFalse(own.buttons["read-aloud-message"].exists)
        // The first and own clips each take four seconds in the fixture. The
        // next incoming control appears only after both clips finish.
        XCTAssertFalse(next.buttons["read-aloud-message"].wait(for: \.label, toEqual: "Stop speaking", timeout: 5))
        XCTAssertEqual(start.label, "Stop speaking")
        snapshot(app, "\(device)-light-chat-read-aloud-own-progress")
        XCTAssertTrue(next.buttons["read-aloud-message"].wait(for: \.label, toEqual: "Stop speaking", timeout: 6))
    }

    #if os(iOS)
    func testReadAloudAdvancesAcrossMessagesWhileHomeIsVisible() {
        let app = launch(section: "chats", extra: ["-SHTestReadAloudPlayback"])
        let chat = app.buttons["chat-christopher"]
        waitFor(chat)
        chat.tap()
        let first = app.buttons.matching(identifier: "read-aloud-message").firstMatch
        waitFor(first)
        first.tap()
        let stopping = app.buttons.matching(identifier: "read-aloud-message")
            .matching(NSPredicate(format: "label == %@", "Stop speaking")).firstMatch
        waitFor(stopping)
        snapshot(app, "\(device)-light-read-aloud-background-playing")

        XCUIDevice.shared.press(.home)
        // Four seconds per fixture clip. The third clip starts after the own
        // message has finished in the background.
        let elapsed = expectation(description: "The next clip can start with the app backgrounded")
        DispatchQueue.main.asyncAfter(deadline: .now() + 9) { elapsed.fulfill() }
        wait(for: [elapsed], timeout: 11)
        app.activate()
        let third = app.descendants(matching: .any)["chat-message-row-m3"].buttons["read-aloud-message"]
        XCTAssertEqual(third.label, "Stop speaking")
        XCTAssertEqual(first.label, "Speak message")
        stopping.tap()
        XCTAssertTrue(stopping.waitForNonExistence(timeout: 3))
    }
    #endif
}
