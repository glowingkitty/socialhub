// Press and hold the microphone (docs/specs/chat-files.md "Recording"; SocialHubKit VoiceHold, the
// same thresholds as the web): release sends, slide left cancels, slide up locks (hands-free with
// cancel, pause, stop and Send), a quick tap only shows "Hold to record". A synthetic recording
// (`-SHTestVoice`; the simulator's microphone can't be driven).
//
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

    private func open() -> XCUIApplication {
        let app = launch(section: "chats", extra: ["-SHTestVoice"])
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
        waitFor(app.buttons["voice-stop"])
        waitFor(app.buttons["voice-pause"])
        waitFor(app.buttons["voice-cancel"])
        sleep(1)
        snapshot(app, "\(device)-light-voice-locked")
        app.buttons["send-message"].tap()
        waitFor(app.buttons.matching(identifier: "voice-play").element(boundBy: before), timeout: 30)
        XCTAssertFalse(app.buttons["voice-stop"].exists)
    }

    func testQuickTapShowsHoldToRecord() {
        let app = open()
        app.buttons["voice-record"].tap()
        let hint = app.descendants(matching: .any)["voice-hold-hint"]
        waitFor(hint)
        XCTAssertEqual(hint.label, "Hold to record")
        XCTAssertFalse(app.buttons["voice-stop"].exists)
        XCTAssertTrue(hint.waitForNonExistence(timeout: 4))
    }
}
