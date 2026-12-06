// The chat composer's camera button (Signal's layout: emoji/sticker · camera · microphone): it sits
// between the emoji toggle and the microphone, steps aside while typing, and a photo taken goes
// into the media composer (caption, send) and the chat. The simulator has no camera, so
// `-SHTestChatCamera` shows the button and a tap adds a synthetic photo (the system camera and
// its permission prompt are OS-owned and not driven). Named screenshots: chat-camera-composer.
//
// Web counterparts: frontend/tests/flows/chat-camera.spec.ts
// Run in the iOS/iPadOS Simulator on the build Mac only (owner rule, 5 Dec 2026); listed in
// apple/README.md "Written but unrun".
import XCTest

final class ChatCameraUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testCameraButtonSitsBetweenEmojiAndMicrophoneAndStepsAsideWhileTyping() {
        let app = launch(section: "chats", extra: ["-SHTestChatCamera"])
        app.buttons["chat-christopher"].tap()
        let emoji = app.buttons["emoji-toggle"], camera = app.buttons["chat-camera-button"]
        let mic = app.descendants(matching: .any)["voice-record"]
        waitFor(camera)
        XCTAssertLessThan(emoji.frame.minX, camera.frame.minX)
        XCTAssertLessThan(camera.frame.minX, mic.frame.minX)
        let field = app.textFields["message-field"].exists ? app.textFields["message-field"] : app.textViews["message-field"]
        field.tap()
        typeText(into: field, "hello")
        XCTAssertTrue(camera.waitForNonExistence(timeout: 5))
    }

    func testTakingAPhotoOpensTheMediaComposerAndSends() {
        let app = launch(section: "chats", extra: ["-SHTestChatCamera"])
        app.buttons["chat-christopher"].tap()
        waitFor(app.buttons["chat-camera-button"])
        app.buttons["chat-camera-button"].tap()
        waitFor(app.descendants(matching: .any)["chat-media-composer"])
        waitFor(app.buttons["Preview attachment 1"])
        let caption = app.descendants(matching: .any)["chat-media-caption"]
        caption.tap()
        typeText(into: caption, "Taken just now")
        app.buttons["Send"].tap()
        waitFor(app.descendants(matching: .any)["chat-media-grid"], timeout: 60)
        waitFor(app.staticTexts["Taken just now"])
    }

    func testComposerScreenshot() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats", extra: ["-SHTestChatCamera"])
            app.buttons["chat-christopher"].tap()
            waitFor(app.buttons["chat-camera-button"])
            snapshot(app, "\(device)-\(appearance)-chat-camera-composer")
            app.terminate()
        }
    }
}
