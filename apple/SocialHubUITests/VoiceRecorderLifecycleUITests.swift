// The recorder uses the audio queue for metering and closing. The hardware test exercises the
// actual AVAudioRecorder; the interruption fixture drives the same notification as AVAudioSession.
// Web counterpart for the composer states: frontend/tests/flows/chat-voice-hold.spec.ts.
import XCTest

final class VoiceRecorderLifecycleUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
    }

    private func chat(extra: [String] = []) -> XCUIApplication {
        let app = launch(section: "chats", extra: extra)
        app.buttons["chat-christopher"].tap()
        waitFor(app.buttons["voice-record"])
        return app
    }

    private func grantMicrophone(in app: XCUIApplication) {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.alerts.buttons["Allow"].firstMatch
        if allow.waitForExistence(timeout: 5) { allow.tap() }
        waitFor(app.buttons["Pause recording"])
    }

    func testRealRecorderSamplesWhilePausingAndResuming() {
        let app = chat()
        app.buttons["voice-record"].tap()
        grantMicrophone(in: app)
        let timer = app.descendants(matching: .any)["voice-timer"]
        let firstSecond = NSPredicate(format: "value != nil AND value != %@", "0:00")
        let advancing = XCTNSPredicateExpectation(predicate: firstSecond, object: timer)
        XCTAssertEqual(XCTWaiter.wait(for: [advancing], timeout: 8), .completed)

        for _ in 0..<3 {
            app.buttons["Pause recording"].tap()
            waitFor(app.buttons["Resume recording"])
            waitFor(app.buttons["voice-preview-play"])
            app.buttons["Resume recording"].tap()
            waitFor(app.buttons["Pause recording"])
        }

        app.buttons["voice-cancel"].tap()
        waitFor(app.buttons["voice-record"])
        recordHandsFree(app)
        waitFor(app.buttons["Pause recording"])
        app.buttons["voice-cancel"].tap()
        waitFor(app.buttons["voice-record"])
    }

    func testMicrophonePermissionDenialReturnsToComposer() {
        XCUIApplication().resetAuthorizationStatus(for: .microphone)
        let app = chat()
        app.buttons["voice-record"].tap()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deny = springboard.alerts.buttons.matching(NSPredicate(format: "label ENDSWITH 'Allow' AND label != 'Allow'")).firstMatch
        waitFor(deny)
        deny.tap()
        waitFor(app.buttons["voice-record"])
        XCTAssertTrue(app.descendants(matching: .any)["voice-timer"].waitForNonExistence(timeout: 5))
    }

    func testInterruptedLockedRecordingSurvivesResizeAndBackgrounding() {
        let app = chat(extra: ["-SHTestVoice", "-SHTestVoiceInterruption"])
        recordHandsFree(app)
        let timer = app.descendants(matching: .any)["voice-timer"]
        waitFor(timer)
        if device == "ipad" {
            // Cross from the tall composer into the wider chat pane while the recording is live.
            XCUIDevice.shared.orientation = .landscapeLeft
            waitFor(timer)
        }
        let resume = app.buttons["Resume recording"]
        waitFor(resume)
        let frozen = timer.value as? String
        let play = app.buttons["voice-preview-play"]
        waitFor(play)
        let enabled = XCTNSPredicateExpectation(predicate: NSPredicate(format: "enabled == true"), object: play)
        XCTAssertEqual(XCTWaiter.wait(for: [enabled], timeout: 5), .completed)
        XCTAssertEqual(timer.value as? String, frozen)
        snapshot(app, "\(device)-light-voice-paused")

        resume.tap()
        waitFor(app.buttons["Pause recording"])
        XCUIDevice.shared.press(.home)
        app.activate()
        waitFor(timer)
        waitFor(app.buttons["Pause recording"])
        app.buttons["voice-cancel"].tap()
        waitFor(app.buttons["voice-record"])
    }
}
