import XCTest

final class ChatComposerToolbarUITests: SocialHubUITestCase {
    func testChatActionsSwapInPlaceAndSendReplacesCameraAndMic() {
        let app = launch(section: "chats")
        let conversation = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Open conversation with Christopher")).firstMatch
        waitFor(conversation)
        conversation.tap()

        let toggle = app.buttons["chat-add"]
        let field = app.descendants(matching: .any)["message-field"].firstMatch
        let microphone = app.buttons["voice-record"]
        waitFor(toggle)
        waitFor(field)
        XCTAssertTrue(microphone.exists)
        toggle.tap()
        XCTAssertEqual(toggle.label, "Close")
        XCTAssertFalse(field.exists)
        XCTAssertFalse(microphone.exists)
        waitFor(app.buttons["chat-share-place"])
        snapshot(app, "\(device)-light-chat-composer-tools")

        toggle.tap()
        waitFor(field)
        field.tap()
        typeText(into: field, "Hello")
        waitFor(app.buttons["send-message"])
        XCTAssertFalse(microphone.exists)
        XCTAssertFalse(app.buttons["chat-camera-button"].exists)
    }
}
