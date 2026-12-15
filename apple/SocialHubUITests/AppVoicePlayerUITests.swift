// Voice messages keep playing app-wide (Marco, 15 Dec 2026): switching to Posts (or any other tab,
// chat or profile) never stops a voice message or the run after it; the mini-player above the tab
// bar shows it outside its chat with the sender, play/pause, stop and progress, and a tap goes back
// to the message. A synthetic recording (`-SHTestVoice`).
//
// Web counterpart: frontend/tests/flows/chat-voice-app-wide.spec.ts
import XCTest

final class AppVoicePlayerUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func sendVoice(_ app: XCUIApplication, duration: TimeInterval) {
        let before = app.buttons.matching(identifier: "voice-play").count
        let mic = app.buttons["voice-record"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        mic.press(forDuration: duration, thenDragTo: mic)
        waitFor(app.buttons.matching(identifier: "voice-play").element(boundBy: before), timeout: 30)
    }

    func testVoiceMessageKeepsPlayingOnPostsWithTheMiniPlayer() {
        let app = launch(section: "chats", extra: ["-SHTestVoice"])
        app.buttons["chat-christopher"].tap()
        waitFor(app.buttons["voice-record"])
        let before = app.buttons.matching(identifier: "voice-play").count
        sendVoice(app, duration: 5)
        let voice = app.buttons.matching(identifier: "voice-play").element(boundBy: before)
        voice.tap()
        XCTAssertTrue(voice.wait(for: \.label, toEqual: "Pause voice message", timeout: 5))
        // Inside its chat: no mini-player.
        XCTAssertFalse(app.descendants(matching: .any)["voice-mini-player"].exists)

        app.buttons["tab-posts"].tap()
        let toggle = app.buttons["voice-mini-toggle"]
        waitFor(toggle)
        // Still playing (the toggle offers Pause), above the tab bar.
        XCTAssertEqual(toggle.label, "Pause")
        XCTAssertLessThanOrEqual(app.buttons["voice-mini-open"].frame.maxY, app.buttons["tab-posts"].frame.minY)
        XCTAssertTrue(app.buttons["voice-mini-open"].label.hasPrefix("Back to the message from"))
        snapshot(app, "\(device)-light-voice-mini-player")
        toggle.tap()
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Play", timeout: 3))
        toggle.tap()
        XCTAssertTrue(toggle.wait(for: \.label, toEqual: "Pause", timeout: 3))

        // Other tabs too.
        app.buttons["tab-people"].tap()
        waitFor(app.buttons["voice-mini-toggle"])
        XCTAssertEqual(app.buttons["voice-mini-toggle"].label, "Pause")

        // A tap goes back to the chat at the message; the mini-player hides and playback goes on.
        app.buttons["voice-mini-open"].tap()
        XCTAssertTrue(voice.wait(for: \.label, toEqual: "Pause voice message", timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["voice-mini-player"].exists)
    }

    func testStopInTheMiniPlayerEndsPlayback() {
        let app = launch(section: "chats", extra: ["-SHTestVoice"])
        app.buttons["chat-christopher"].tap()
        waitFor(app.buttons["voice-record"])
        let before = app.buttons.matching(identifier: "voice-play").count
        sendVoice(app, duration: 5)
        app.buttons.matching(identifier: "voice-play").element(boundBy: before).tap()
        app.buttons["tab-posts"].tap()
        waitFor(app.buttons["voice-mini-stop"])
        app.buttons["voice-mini-stop"].tap()
        XCTAssertTrue(app.buttons["voice-mini-toggle"].waitForNonExistence(timeout: 3))
    }

    func testTheRunOfVoiceMessagesGoesOnWhileOnAnotherTab() {
        let app = launch(section: "chats", extra: ["-SHTestVoice"])
        app.buttons["chat-christopher"].tap()
        waitFor(app.buttons["voice-record"])
        let before = app.buttons.matching(identifier: "voice-play").count
        sendVoice(app, duration: 1.6)
        sendVoice(app, duration: 1.6)
        app.buttons.matching(identifier: "voice-play").element(boundBy: before).tap()
        app.buttons["tab-posts"].tap()
        waitFor(app.buttons["voice-mini-toggle"])
        // Both play through with the chat closed; then the mini-player goes away.
        XCTAssertTrue(app.buttons["voice-mini-toggle"].waitForNonExistence(timeout: 12))
        app.buttons["tab-chats"].tap()
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == %@", "Pause voice message")).count, 0)
    }
}
