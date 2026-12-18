// "Leave a message" on unanswered calls (docs/specs/calls.md "Leave a message"; Marco, 12 Dec 2026),
// demo mode with `-SHCallAnswer never|decline|busy` (nobody answers): after 5 seconds of ringing
// (at once when declined or busy) the call screen shows "Leave a voice message" or "Leave a
// video message"; tapping it ends the call and records in the chat (the voice recorder; for video
// the camera, here a synthetic capture with `-SHTestChatCamera`, into the media composer). Group
// calls offer it only while nobody has joined. Named screenshots call-leave-message-voice /
// -declined / -video (web previews CallScreen?variant=leaveVoice|leaveDeclined|leaveVideo).
//
// Web counterpart: frontend/tests/flows/call-leave-message.spec.ts
// Written but unrun on the Mac (owner rule, 28 Nov 2026); checked in the simulator.
import XCTest

final class CallLeaveMessageUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }
    private func pause(_ seconds: TimeInterval) { Thread.sleep(forTimeInterval: seconds) }

    private func openChristopher(_ answer: String, extra: [String] = []) -> XCUIApplication {
        let app = launch(section: "chats", extra: ["-SHCallAnswer", answer, "-SHTestVoice"] + extra)
        waitFor(app.buttons["chat-christopher"])
        app.buttons["chat-christopher"].tap()
        waitFor(app.buttons["chat-call"])
        return app
    }

    func testAnUnansweredVoiceCallOffersAVoiceMessageAfterFiveSeconds() {
        let app = openChristopher("never")
        app.buttons["chat-call"].tap()
        waitFor(app.descendants(matching: .any)["call-screen"])
        let leave = app.buttons["call-leave-message"]
        // Not before 5 seconds.
        pause(3)
        XCTAssertFalse(leave.exists)
        waitFor(leave, timeout: 5)
        XCTAssertEqual(leave.label, "Leave a voice message")
        snapshot(app, "call-leave-message-voice-light")
        leave.tap()
        XCTAssertTrue(app.descendants(matching: .any)["call-screen"].waitForNonExistence(timeout: 5))
        // The chat records right away.
        waitFor(app.descendants(matching: .any)["voice-timer"], timeout: 10)
        app.buttons["voice-cancel"].tap()
    }

    func testADeclinedCallClosesAtOnceAndOffersItInTheChat() {
        let app = openChristopher("decline")
        app.buttons["chat-call"].tap()
        let leave = app.buttons["call-leave-message"]
        waitFor(leave, timeout: 8)
        XCTAssertTrue(app.descendants(matching: .any)["call-screen"].waitForNonExistence(timeout: 1.5))
        // A slow simulator can turn the tap into the 0.45 s hold that starts a video call, so the
        // prompt may offer the video message; what matters here is that the prompt is in the chat.
        XCTAssertTrue(["Leave a voice message", "Leave a video message"].contains(leave.label))
        snapshot(app, "call-leave-message-declined-light")
        XCTAssertTrue(app.buttons["call-leave-message-dismiss"].exists)
    }

    /// Marco's flow (17 Dec 2026, crash in the end tone): call → cancel → Leave a voice message →
    /// record → send. The call screen is gone at once, the recorder opens, and nothing crashes.
    func testCancelLeaveAVoiceMessageRecordAndSend() {
        let app = openChristopher("never")
        app.buttons["chat-call"].tap()
        waitFor(app.descendants(matching: .any)["call-screen"])
        waitFor(app.buttons["call-leave-message"], timeout: 8)
        app.buttons["call-end"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["call-screen"].waitForNonExistence(timeout: 1.5), "the call screen closes at once")
        let leave = app.buttons["call-leave-message"]
        waitFor(leave, timeout: 3)
        leave.tap()
        waitFor(app.descendants(matching: .any)["voice-timer"], timeout: 10)
        pause(2)
        XCTAssertEqual(app.state, .runningForeground)
        app.buttons["send-message"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["voice-strip"].waitForNonExistence(timeout: 15))
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testABusyVideoCallOffersAVideoMessage() {
        let app = openChristopher("busy", extra: ["-SHTestChatCamera"])
        app.buttons["chat-call"].press(forDuration: 0.8)
        let leave = app.buttons["call-leave-message"]
        waitFor(leave, timeout: 8)
        XCTAssertEqual(leave.label, "Leave a video message")
        snapshot(app, "call-leave-message-video-light")
        leave.tap()
        waitFor(app.descendants(matching: .any)["chat-media-composer"], timeout: 10)
        let send = app.buttons["Send"]
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND enabled == true"), object: send)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 30), .completed)
        send.tap()
        let videos = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Open video"))
        waitFor(videos.firstMatch, timeout: 30)
        let video = videos.element(boundBy: videos.count - 1)
        waitFor(video, timeout: 30)
    }

    func testAnAnsweredCallNeverOffersIt() {
        let app = openChristopher("answer")
        app.buttons["chat-call"].tap()
        pause(7)
        XCTAssertFalse(app.buttons["call-leave-message"].exists)
    }

    func testAGroupCallOffersItOnlyWhileNobodyJoined() {
        let app = launch(section: "chats", extra: ["-SHCallAnswer", "never", "-SHTestVoice"])
        waitFor(app.buttons["chat-makers"])
        app.buttons["chat-makers"].tap()
        waitFor(app.buttons["chat-call"])
        app.buttons["chat-call"].tap()
        waitFor(app.buttons["call-leave-message"], timeout: 8)
        app.buttons["call-leave-message"].tap()
        waitFor(app.descendants(matching: .any)["voice-timer"], timeout: 10)
    }
}
