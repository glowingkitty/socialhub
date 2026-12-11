// Tap or hold the microphone, then verify the hands-free controls and hold gestures.
// Web counterpart: frontend/tests/flows/chat-voice-hold.spec.ts
// Written but unrun: Apple tests are not run on the Mac (owner rule, 28 Nov 2026); listed in
// apple/README.md "Written but unrun".
import XCTest

extension SocialHubUITestCase {
    /// Press the microphone and slide up past the lock: a hands-free recording.
    func recordHandsFree(_ app: XCUIApplication) {
        let mic = app.buttons["voice-record"]
        waitFor(mic)
        let start = mic.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.6, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -140)))
    }
}

final class VoiceHoldUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func open(resetHint: Bool = false) -> XCUIApplication {
        let app = launch(section: "chats", extra: ["-SHTestVoice"] + (resetHint ? ["-SHResetVoiceTapHint"] : []))
        app.buttons["chat-christopher"].tap()
        waitFor(app.buttons["voice-record"])
        return app
    }
    private func voiceCount(_ app: XCUIApplication) -> Int { app.buttons.matching(identifier: "voice-play").count }
    private func mic(_ app: XCUIApplication) -> XCUICoordinate {
        app.buttons["voice-record"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    }

    func testHoldAndReleaseSends() {
        let app = open()
        let before = voiceCount(app)
        mic(app).press(forDuration: 1.6, thenDragTo: mic(app))
        let sent = app.buttons.matching(identifier: "voice-play").element(boundBy: before)
        waitFor(sent, timeout: 30)
        XCTAssertFalse(app.descendants(matching: .any)["voice-timer"].exists)
        XCTAssertTrue(app.textFields["message-field"].exists || app.textViews["message-field"].exists)
    }

    func testSlideLeftCancels() {
        let app = open()
        let before = voiceCount(app)
        mic(app).press(forDuration: 0.8, thenDragTo: mic(app).withOffset(CGVector(dx: -180, dy: 0)))
        XCTAssertTrue(app.descendants(matching: .any)["voice-timer"].waitForNonExistence(timeout: 3))
        sleep(1)
        XCTAssertEqual(voiceCount(app), before)
        XCTAssertFalse(app.buttons["voice-preview-play"].exists)
    }

    func testSlideUpLocksThenSendHandsFree() {
        let app = open()
        let before = voiceCount(app)
        recordHandsFree(app)
        // Locked: still recording after the finger lifted, with its controls.
        waitFor(app.buttons["voice-pause"])
        waitFor(app.buttons["voice-cancel"])
        sleep(1)
        snapshot(app, "\(device)-light-voice-locked")
        app.buttons["send-message"].tap()
        waitFor(app.buttons.matching(identifier: "voice-play").element(boundBy: before), timeout: 30)
        XCTAssertFalse(app.buttons["voice-pause"].exists)
    }

    func testTapPausePlayResumeAndSend() {
        let app = open(resetHint: true)
        let before = voiceCount(app)
        app.buttons["voice-record"].tap()
        let hint = app.descendants(matching: .any)["voice-hold-hint"]
        waitFor(hint)
        XCTAssertEqual(hint.label, "Tap to record, hold to talk")
        snapshot(app, "\(device)-light-voice-tap-hint")
        let pause = app.buttons["voice-pause"]
        waitFor(pause)
        XCTAssertTrue(hint.waitForNonExistence(timeout: 4))
        pause.tap()
        let play = app.buttons["voice-preview-play"]
        waitFor(play)
        XCTAssertTrue(play.isEnabled || XCTWaiter.wait(for: [XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "enabled == true"), object: play)], timeout: 5) == .completed)
        snapshot(app, "\(device)-light-voice-paused")
        play.tap()
        waitFor(app.buttons["Pause playback"])
        pause.tap()
        waitFor(app.buttons["Pause recording"])
        XCTAssertTrue(play.waitForNonExistence(timeout: 3))
        app.buttons["send-message"].tap()
        waitFor(app.buttons.matching(identifier: "voice-play").element(boundBy: before), timeout: 30)
        app.buttons["voice-record"].tap()
        XCTAssertFalse(hint.exists)
        app.buttons["voice-cancel"].tap()
    }

    /// Marco's hang (TestFlight 202612041029, 971 ms on a play tap): the play buttons answer at
    /// once now (the audio session is activated off the main thread). The time from the tap to
    /// the pause state is attached to the result.
    func testPlayButtonsAnswerAtOnce() {
        let app = open()
        recordHandsFree(app)
        sleep(2)
        app.buttons["voice-pause"].tap()
        let preview = app.buttons["voice-preview-play"]
        waitFor(preview)
        XCTAssertLessThan(tapToState(preview, app.buttons["Pause playback"], "preview"), 0.5)
        app.buttons["send-message"].tap()
        let play = app.buttons.matching(identifier: "voice-play").firstMatch
        waitFor(play, timeout: 30)
        XCTAssertLessThan(tapToState(play, app.buttons["Pause voice message"], "bubble"), 0.5)
    }

    private func tapToState(_ button: XCUIElement, _ state: XCUIElement, _ name: String) -> TimeInterval {
        let start = Date()
        button.tap()
        _ = state.waitForExistence(timeout: 3)
        let seconds = Date().timeIntervalSince(start)
        let note = XCTAttachment(string: "\(name) play → pause state: \(Int(seconds * 1000)) ms")
        note.name = "voice-play-latency-\(name)"
        note.lifetime = .keepAlways
        add(note)
        return seconds
    }
}
