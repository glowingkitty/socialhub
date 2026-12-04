// A voice recording keeps running while you move around the app (docs/specs/chat-files.md
// "Recording while you move around"): the pill on every tab with the running time and the chat,
// tapping it returns to the right chat still recording, Stop sends the whole recording, Cancel
// from the pill discards, one recording at a time, and a call asks to finish first. A synthetic
// recording (`-SHTestVoice`; the simulator's microphone can't be driven).
//
// Web counterpart: frontend/tests/flows/chat-voice-background.spec.ts
// Written but unrun: Apple tests are not run on the Mac (owner rule, 28 Nov 2026); listed in
// apple/README.md "Written but unrun".
import XCTest

final class VoiceBackgroundUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func seconds(_ element: XCUIElement) -> Int {
        let parts = ((element.value as? String) ?? "0:00").split(separator: ":").compactMap { Int($0) }
        return parts.count == 2 ? parts[0] * 60 + parts[1] : 0
    }

    func testRecordingRunsAcrossTabsAndThePillReturnsToTheChat() {
        let app = launch(section: "chats", extra: ["-SHTestVoice"])
        app.buttons["chat-christopher"].tap()
        app.buttons["voice-record"].tap()
        waitFor(app.descendants(matching: .any)["voice-timer"])
        // In its own chat there is no pill.
        XCTAssertFalse(app.descendants(matching: .any)["voice-pill"].exists)

        for tab in ["tab-posts", "tab-people", "tab-events", "tab-spaces"] {
            app.buttons[tab].tap()
            let pill = app.buttons["voice-pill-open"]
            waitFor(pill)
            XCTAssertTrue(pill.label.hasPrefix("Back to the recording for Christopher"))
            // Never under the top bar's buttons: the screen moved down for it.
            let menu = app.buttons["open-menu"]
            if menu.exists { XCTAssertGreaterThanOrEqual(menu.frame.minY, pill.frame.maxY) }
            // Named screenshot for the web comparison (web proof: proof-steps/voice-background.mjs).
            if tab == "tab-people" { snapshot(app, "\(device)-light-voice-pill") }
        }
        sleep(2)
        // One recording at a time.
        app.buttons["tab-chats"].tap()
        app.buttons["chat-makers"].tap()
        app.buttons["voice-record"].tap()
        waitFor(app.alerts["Finish your voice message first"])
        app.alerts["Finish your voice message first"].buttons["Go to recording"].tap()

        // Back in Christopher's chat, still recording; Stop sends the whole recording.
        let timer = app.descendants(matching: .any)["voice-timer"]
        waitFor(timer)
        XCTAssertGreaterThanOrEqual(seconds(timer), 2)
        XCTAssertFalse(app.descendants(matching: .any)["voice-pill"].exists)
        app.buttons["voice-pause"].tap()
        waitFor(app.descendants(matching: .any)["voice-paused"])
        app.buttons["voice-pause"].tap()
        app.buttons["voice-stop"].tap()
        waitFor(app.buttons["voice-preview-play"])
        app.buttons["send-message"].tap()
        waitFor(app.buttons.matching(identifier: "voice-play").firstMatch, timeout: 30)
    }

    func testRecorderAndPreviewKeepControlsInsideTheScreen() {
        let app = launch(section: "chats", extra: ["-SHTestVoice"])
        app.buttons["chat-christopher"].tap()
        app.buttons["voice-record"].tap()
        let stop = app.buttons["voice-stop"]
        let timer = app.descendants(matching: .any)["voice-timer"]
        waitFor(stop)
        waitFor(timer)
        XCTAssertTrue(app.frame.contains(stop.frame))
        XCTAssertTrue(app.frame.contains(timer.frame))
        snapshot(app, "\(device)-light-chat-recording-controls")
        stop.tap()
        let preview = app.buttons["voice-preview-play"]
        waitFor(preview)
        XCTAssertTrue(app.frame.contains(preview.frame))
        XCTAssertTrue(app.frame.contains(app.buttons["send-message"].frame))
    }

    func testCancelAndStopFromThePillAndACallWaits() {
        let app = launch(section: "chats", extra: ["-SHTestVoice"])
        app.buttons["chat-christopher"].tap()
        app.buttons["voice-record"].tap()
        waitFor(app.descendants(matching: .any)["voice-timer"])
        app.buttons["tab-posts"].tap()
        waitFor(app.buttons["voice-pill-cancel"])
        app.buttons["voice-pill-cancel"].tap()
        XCTAssertTrue(app.buttons["voice-pill-open"].waitForNonExistence(timeout: 2))

        app.buttons["tab-chats"].tap()
        app.buttons["chat-christopher"].tap()
        XCTAssertFalse(app.buttons["voice-preview-play"].exists)
        app.buttons["voice-record"].tap()
        waitFor(app.descendants(matching: .any)["voice-timer"])
        // A call waits for the recording.
        app.buttons["chat-call"].tap()
        waitFor(app.alerts["Finish your voice message first"])
        XCTAssertFalse(app.alerts["Finish your voice message first"].buttons["Go to recording"].exists)
        app.alerts["Finish your voice message first"].buttons["OK"].tap()
        app.buttons["tab-people"].tap()
        waitFor(app.buttons["voice-pill-stop"])
        app.buttons["voice-pill-stop"].tap()
        waitFor(app.staticTexts["Your voice message for Christopher is ready to send in the chat."])
        app.buttons["tab-chats"].tap()
        app.buttons["chat-christopher"].tap()
        waitFor(app.buttons["voice-preview-play"])
    }
}
