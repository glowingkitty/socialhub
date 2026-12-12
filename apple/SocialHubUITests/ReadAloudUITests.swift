// Web counterpart: read-aloud.spec.ts and the read-aloud states in apple-reference.mjs.
import XCTest

final class ReadAloudUITests: SocialHubUITestCase {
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
        // Four seconds per fixture clip. The Stop control must move off the first
        // message while the app is backgrounded.
        let elapsed = expectation(description: "The next clip can start with the app backgrounded")
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { elapsed.fulfill() }
        wait(for: [elapsed], timeout: 7)
        app.activate()
        waitFor(stopping)
        XCTAssertEqual(first.label, "Speak message")
        stopping.tap()
        XCTAssertTrue(stopping.waitForNonExistence(timeout: 3))
    }
    #endif
}
