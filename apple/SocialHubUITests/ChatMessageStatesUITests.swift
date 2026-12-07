// Named states also captured by frontend/scripts/apple-reference.mjs.
import XCTest

final class ChatMessageStatesUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testMediaAndDeletedPreviews() {
        for (variant, preview) in [
            ("photo", "📷 Look at this"),
            ("video", "🎥 Video"),
            ("file", "📎 Workshop plan"),
            ("deleted", "🗑 Message deleted"),
        ] {
            let app = launch(section: "chats", extra: ["-SHChatMessageState", variant])
            let row = app.buttons["chat-christopher"]
            waitFor(row)
            XCTAssertEqual(row.value as? String, preview)
            snapshot(app, "\(device)-light-chat-preview-\(variant)")
            if variant == "deleted" {
                row.tap()
                waitFor(app.staticTexts["deleted-message"])
                snapshot(app, "\(device)-light-chat-bubble-deleted")
            }
            app.terminate()
        }
    }

    func testDeleteFailedAndSendingMessages() {
        for variant in ["unsent-failed", "unsent-sending"] {
            let app = launch(section: "chats", extra: ["-SHChatMessageState", variant])
            let chat = app.buttons["chat-christopher"]
            waitFor(chat)
            chat.tap()
            let message = app.staticTexts["The workshop opens at six."]
            waitFor(message)
            snapshot(app, "\(device)-light-chat-\(variant)")
            let row = app.descendants(matching: .any)["chat-message-row-message-state-fixture"]
            waitFor(row)
            row.press(forDuration: 0.6)
            waitFor(app.descendants(matching: .any)["chat-message-dialog"])
            let delete = app.buttons["Delete"]
            waitFor(delete)
            delete.tap()
            app.buttons["Delete unsent message"].tap()
            XCTAssertTrue(message.waitForNonExistence(timeout: 5))
            app.terminate()
        }
    }
}
