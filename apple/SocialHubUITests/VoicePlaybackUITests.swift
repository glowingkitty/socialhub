// Voice message playback (docs/specs/chat-files.md "Playback"; Marco, 5 Dec 2026, like Telegram):
// one voice message plays at a time, and when one ends the next voice message from the same
// sender starts by itself; the bright played part of the waveform moves while it plays.
// A synthetic recording (`-SHTestVoice`).
//
// Web counterparts: frontend/tests/flows/chat-voice-autoplay.spec.ts,
// frontend/tests/components/chat-voice-playback.spec.ts.
// Written but unrun: Apple tests are not run on the Mac (owner rule, 28 Nov 2026); listed in
// apple/README.md "Written but unrun".
import XCTest

final class VoicePlaybackUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func sendVoice(_ app: XCUIApplication, duration: TimeInterval = 1.6) {
        let before = app.buttons.matching(identifier: "voice-play").count
        let mic = app.buttons["voice-record"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        mic.press(forDuration: duration, thenDragTo: mic)
        waitFor(app.buttons.matching(identifier: "voice-play").element(boundBy: before), timeout: 30)
    }

    func testConsecutiveVoiceMessagesFromTheSameSenderPlayOneAfterAnother() {
        let app = launch(section: "chats", extra: ["-SHTestVoice"])
        app.buttons["chat-christopher"].tap()
        waitFor(app.buttons["voice-record"])
        let before = app.buttons.matching(identifier: "voice-play").count
        sendVoice(app)
        sendVoice(app)
        let first = app.buttons.matching(identifier: "voice-play").element(boundBy: before)
        let second = app.buttons.matching(identifier: "voice-play").element(boundBy: before + 1)
        first.tap()
        XCTAssertTrue(first.wait(for: \.label, toEqual: "Pause voice message", timeout: 5))
        // The first ends; the second starts without a tap, and the first shows Play again.
        XCTAssertTrue(second.wait(for: \.label, toEqual: "Pause voice message", timeout: 10))
        XCTAssertEqual(first.label, "Play voice message")
        snapshot(app, "\(device)-light-chat-playing-voice")
        // The last one ends: nothing else plays.
        XCTAssertTrue(second.wait(for: \.label, toEqual: "Play voice message", timeout: 10))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label == %@", "Pause voice message")).count, 0)
    }

    func testStartingOneVoiceMessagePausesTheOther() {
        let app = launch(section: "chats", extra: ["-SHTestVoice"])
        app.buttons["chat-christopher"].tap()
        waitFor(app.buttons["voice-record"])
        let before = app.buttons.matching(identifier: "voice-play").count
        sendVoice(app)
        let field = app.textViews["message-field"].exists ? app.textViews["message-field"] : app.textFields["message-field"]
        field.tap(); field.typeText("A text in between\n")
        sendVoice(app)
        let first = app.buttons.matching(identifier: "voice-play").element(boundBy: before)
        let second = app.buttons.matching(identifier: "voice-play").element(boundBy: before + 1)
        first.tap()
        XCTAssertTrue(first.wait(for: \.label, toEqual: "Pause voice message", timeout: 5))
        second.tap()
        XCTAssertTrue(second.wait(for: \.label, toEqual: "Pause voice message", timeout: 5))
        XCTAssertTrue(first.wait(for: \.label, toEqual: "Play voice message", timeout: 3))
        // A text message sits between: when the second ends, the first doesn't start again.
        XCTAssertTrue(second.wait(for: \.label, toEqual: "Play voice message", timeout: 10))
        XCTAssertEqual(first.label, "Play voice message")
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = "voice-playback-one-at-a-time"
        shot.lifetime = .keepAlways
        add(shot)
    }
    /// Long pauses are shortened on the sender's device before sending (docs/specs/chat-files.md
    /// "Pauses"). `-SHTestVoicePauses`: the synthetic 10 s recording loses 5.5 s of quiet.
    func testSendStopsAtTheShortenedPreviewAndCanSendTheOriginal() {
        let app = launch(section: "chats", extra: ["-SHTestVoice", "-SHTestVoicePauses"])
        app.buttons["chat-christopher"].tap()
        waitFor(app.buttons["voice-record"])
        let count = app.buttons.matching(identifier: "voice-play").count
        app.buttons["voice-record"].tap()
        waitFor(app.buttons["voice-pause"])
        app.buttons["send-message"].tap()
        let note = app.staticTexts["voice-shortened"]
        waitFor(note, timeout: 20)
        XCTAssertTrue(note.label.hasPrefix("Shortened from 0:10 to 0:0"), note.label)
        snapshot(app, "\(device)-light-voice-shortened-preview")
        let original = app.buttons["voice-send-original"]
        XCTAssertEqual(original.label, "Send original")
        original.tap()
        XCTAssertTrue(original.wait(for: \.label, toEqual: "Send shortened", timeout: 5))
        XCTAssertEqual(note.label, "Original length 0:10")
        app.buttons["send-message"].tap()
        let play = app.buttons.matching(identifier: "voice-play").element(boundBy: count)
        waitFor(play, timeout: 30)
        let waveform = app.descendants(matching: .any).matching(identifier: "voice-waveform").element(boundBy: count)
        XCTAssertTrue((waveform.value as? String)?.hasSuffix("of 0:10") == true)
        // A received message plays as it arrived: no pauses chip.
        XCTAssertFalse(app.buttons["voice-skip-pauses"].exists)
    }

    func testReleaseSendsTheShortenedRecording() {
        let app = launch(section: "chats", extra: ["-SHTestVoice", "-SHTestVoicePauses"])
        app.buttons["chat-christopher"].tap()
        waitFor(app.buttons["voice-record"])
        let count = app.buttons.matching(identifier: "voice-play").count
        sendVoice(app)
        let waveform = app.descendants(matching: .any).matching(identifier: "voice-waveform").element(boundBy: count)
        waitFor(waveform, timeout: 30)
        let value = waveform.value as? String ?? ""
        XCTAssertTrue(value.hasSuffix("of 0:04") || value.hasSuffix("of 0:05"), value)
    }

    #if os(iOS)
    func testVoicePlaybackAdvancesToTheNextRecordingWhileBackgrounded() {
        let app = launch(section: "chats", extra: ["-SHTestVoice"])
        app.buttons["chat-christopher"].tap()
        waitFor(app.buttons["voice-record"])
        let count = app.buttons.matching(identifier: "voice-play").count
        sendVoice(app, duration: 3)
        sendVoice(app, duration: 10)
        let first = app.buttons.matching(identifier: "voice-play").element(boundBy: count)
        let second = app.buttons.matching(identifier: "voice-play").element(boundBy: count + 1)
        first.tap()
        XCTAssertTrue(first.wait(for: \.label, toEqual: "Pause voice message", timeout: 5))
        XCUIDevice.shared.press(.home)
        let elapsed = expectation(description: "The next recording starts on the Home screen")
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { elapsed.fulfill() }
        wait(for: [elapsed], timeout: 8)
        app.activate()
        XCTAssertEqual(first.label, "Play voice message")
        XCTAssertEqual(second.label, "Pause voice message")
        let time = app.staticTexts.matching(identifier: "voice-time").element(boundBy: count + 1)
        let seconds = time.label.split(separator: ":").last.flatMap { Int($0) } ?? 0
        XCTAssertGreaterThanOrEqual(seconds, 1)
        snapshot(app, "\(device)-light-chat-playing-voice")
        second.tap()
        XCTAssertEqual(second.label, "Play voice message")
    }
    #endif
}
