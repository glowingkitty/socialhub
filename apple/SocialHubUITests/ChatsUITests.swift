// Chats UI tests: open a conversation, send text, open the emoji panel and insert an emoji,
// send a sticker, go back; named screenshots chats / chat-open / chat-emoji in light and dark
// (same state ids as frontend/scripts/apple-reference.mjs).
//
// Web counterparts: frontend/tests (chat flows), frontend/scripts/apple-reference.mjs
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
import XCTest

final class ChatsUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testOpenSendEmojiStickerAndBack() {
        let app = launch(section: "chats")
        let row = app.buttons["chat-christopher"]
        waitFor(row)
        row.tap()

        // Header, note and composer.
        waitFor(app.buttons["breadcrumb"])
        waitFor(app.buttons["view-profile"])
        waitFor(app.staticTexts["Demo conversation · saved on this device"])
        let field = app.descendants(matching: .any).matching(identifier: "message-field").firstMatch
        waitFor(field)
        XCTAssertFalse(app.buttons["send-message"].exists, "Send only appears with something to send")

        // Send text.
        field.tap()
        typeText(into: field, "See you at six")
        waitFor(app.buttons["send-message"])
        app.buttons["send-message"].tap()
        waitFor(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'See you at six'")).firstMatch)
        XCTAssertTrue(app.buttons["send-message"].waitForNonExistence(timeout: 1))

        // Emoji panel replaces the keyboard; picking an emoji puts it in the field.
        app.buttons["emoji-toggle"].tap()
        waitFor(app.descendants(matching: .any).matching(identifier: "emoji-panel").firstMatch)
        waitFor(app.textFields["emoji-search"])
        let emoji = app.buttons.matching(identifier: "emoji-cell").firstMatch
        waitFor(emoji)
        emoji.tap()
        waitFor(app.buttons["send-message"])
        app.buttons["send-message"].tap()

        // Stickers tab: tapping a sticker sends it as its own message.
        app.buttons["panel-tab-stickers"].tap()
        let sticker = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'sticker-hello-'")).firstMatch
        waitFor(sticker)
        sticker.tap()
        waitFor(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Sticker:'")).firstMatch)

        // Keyboard toggle closes the panel; back returns to the list, now read.
        app.buttons["emoji-toggle"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "emoji-panel").firstMatch.waitForNonExistence(timeout: 1))
        app.buttons["breadcrumb"].tap()
        waitFor(app.buttons["chat-christopher"])
        XCTAssertFalse(app.buttons["chat-christopher"].label.contains("unread"))
    }

    func testViewProfileOpensThePerson() {
        let app = launch(section: "chats")
        waitFor(app.buttons["chat-lena"])
        app.buttons["chat-lena"].tap()
        waitFor(app.buttons["view-profile"])
        app.buttons["view-profile"].tap()
        XCTAssertTrue(app.buttons["view-profile"].waitForNonExistence(timeout: 2))
    }

    func testNewChatChooserOpensFromAddButton() {
        let app = launch(section: "chats")
        waitFor(app.buttons["add-fab"])
        app.buttons["add-fab"].tap()
        waitFor(app.staticTexts["Say hello to someone"])
        app.buttons["chooser-lena"].tap()
        waitFor(app.buttons["breadcrumb"])
    }

    /// Named screenshots for the web comparison.
    func testChatsScreenshots() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats")
            waitFor(app.buttons["chat-christopher"])
            Thread.sleep(forTimeInterval: 0.8)
            snapshot(app, "\(device)-\(appearance)-chats")

            app.buttons["chat-christopher"].tap()
            waitFor(app.buttons["emoji-toggle"])
            Thread.sleep(forTimeInterval: 0.8)
            snapshot(app, "\(device)-\(appearance)-chat-open")

            app.buttons["emoji-toggle"].tap()
            waitFor(app.descendants(matching: .any).matching(identifier: "emoji-panel").firstMatch)
            Thread.sleep(forTimeInterval: 0.8)
            snapshot(app, "\(device)-\(appearance)-chat-emoji")
            app.terminate()
        }
    }
}
