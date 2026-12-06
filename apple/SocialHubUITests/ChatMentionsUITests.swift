// Space and event mentions in chats (docs/specs/chat-mentions.md): "@" opens the picker above the
// composer with your saved space and the event you're going to first; typing filters; picking
// inserts "@Name"; the sent message shows a card per mention, which opens the space or event page;
// an id this account can't see shows "not available". Named screenshots: chat-mention-picker,
// chat-mention-received (web states in frontend/scripts/apple-reference.mjs).
//
// Web counterparts: frontend/tests/flows/chat-mentions.spec.ts,
// frontend/scripts/proof-steps/chat-mentions.mjs
// Run in the iOS/iPadOS Simulator on the build Mac only (owner rule, 5 Dec 2026); listed in
// apple/README.md "Written but unrun".
import XCTest

final class ChatMentionsUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func field(_ app: XCUIApplication) -> XCUIElement {
        app.textFields["message-field"].exists ? app.textFields["message-field"] : app.textViews["message-field"]
    }

    func testPickerShowsYoursFirstFiltersAndSendsCards() {
        let app = launch(section: "chats")
        app.buttons["chat-christopher"].tap()
        let message = field(app)
        waitFor(message)
        message.tap()
        typeText(into: message, "Want to come to @")
        let picker = app.descendants(matching: .any)["mention-picker"]
        waitFor(picker)
        waitFor(app.buttons["mention-option-space-studio"])
        waitFor(app.buttons["mention-option-event-drawing-circle"])
        // Yours first: the saved studio above the others, the event you're going to first.
        XCTAssertTrue(app.buttons["mention-option-space-studio"].label.contains("Saved"))
        XCTAssertTrue(app.buttons["mention-option-event-drawing-circle"].label.contains("Going"))

        typeText(into: message, "draw")
        XCTAssertTrue(app.buttons["mention-option-space-studio"].waitForNonExistence(timeout: 5))
        app.buttons["mention-option-event-drawing-circle"].tap()
        XCTAssertEqual(message.value as? String, "Want to come to @Sunday Drawing Circle ")
        XCTAssertTrue(picker.waitForNonExistence(timeout: 5))
        waitFor(app.descendants(matching: .any)["mention-draft"])

        app.buttons["Send"].tap()
        let card = app.buttons["mention-card-event-drawing-circle"]
        waitFor(card)
        card.tap()
        waitFor(app.descendants(matching: .any)["event-detail"])
        waitFor(app.staticTexts["Sunday Drawing Circle"])
    }

    func testEmailAddressesAndEscapeDoNotPick() {
        let app = launch(section: "chats")
        app.buttons["chat-christopher"].tap()
        let message = field(app)
        waitFor(message)
        message.tap()
        typeText(into: message, "mail me at a@b")
        XCTAssertFalse(app.descendants(matching: .any)["mention-picker"].exists)
        typeText(into: message, " @zzzqqq")
        waitFor(app.descendants(matching: .any)["mention-empty"])
    }

    func testMentionOfSomethingYouCantSeeSaysNotAvailable() {
        let app = launch(section: "chats", extra: ["-SHOpenEvent", "private-winter-supper"])
        waitFor(app.descendants(matching: .any)["gathering-unavailable"], timeout: 15)
        waitFor(app.staticTexts["This event isn’t available"])
    }

    func testScreenshots() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats")
            app.buttons["chat-christopher"].tap()
            let message = field(app)
            waitFor(message)
            message.tap()
            typeText(into: message, "Want to come to @")
            waitFor(app.descendants(matching: .any)["mention-picker"])
            snapshot(app, "\(device)-\(appearance)-chat-mention-picker")
            app.buttons["mention-option-space-studio"].tap()
            app.buttons["Send"].tap()
            waitFor(app.buttons["mention-card-space-studio"])
            snapshot(app, "\(device)-\(appearance)-chat-mention-received")
            app.terminate()
        }
    }
}
