// Native-only. The consent path uses the normal chat and does not start the model download.
import XCTest

final class ReadAloudUITests: SocialHubUITestCase {
    func testSpeakMessagePromptsForTheOptionalModel() {
        let app = launch(section: "chats")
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
}
