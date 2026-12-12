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
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "401 MB")).firstMatch.exists)
        confirm.tap()
        let ring = buttons.matching(NSPredicate(format: "label CONTAINS %@", "44%")).firstMatch
        waitFor(ring)
        XCTAssertTrue(ring.isEnabled)
        let other = buttons.matching(NSPredicate(format: "label == %@", "Speak message")).firstMatch
        waitFor(other)
        XCTAssertFalse(other.isEnabled)
        snapshot(app, "\(device)-light-read-aloud-ring")

        ring.tap()
        let cancel = app.buttons["read-aloud-download-cancel"]
        waitFor(cancel)
        XCTAssertTrue(app.staticTexts["176.4 MB of 401.3 MB downloaded"].exists)
        XCTAssertTrue(app.staticTexts["4.3 MB/s"].exists)
        snapshot(app, "\(device)-light-read-aloud-details")
        cancel.tap()
        XCTAssertTrue(cancel.waitForNonExistence(timeout: 4))
        XCTAssertTrue(other.isEnabled)
    }
}
