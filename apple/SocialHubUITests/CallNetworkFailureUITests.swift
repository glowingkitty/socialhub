// A call the network keeps from connecting (docs/specs/calls.md "When a call can't connect";
// Marco, 12 Dec 2026), demo mode with `-SHCallAnswer unreachable`: the other person answers, the
// call stays on "Connecting…", then ends with a plain reason ("Couldn't reach the other person's
// device: network") instead of "Call cancelled". The screen stays until closed and offers a voice
// message. Named screenshot call-network-peer (web preview CallScreen?variant=networkPeer).
//
// Web counterpart: frontend/tests/flows/call-network-failure.spec.ts
// Written but unrun (Apple checks are skipped while the repo is private).
import XCTest

final class CallNetworkFailureUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testAnAnsweredCallThatNeverConnectsSaysWhyAndStays() {
        let app = launch(section: "chats", extra: ["-SHCallAnswer", "unreachable", "-SHTestVoice"])
        waitFor(app.buttons["chat-christopher"])
        app.buttons["chat-christopher"].tap()
        waitFor(app.buttons["chat-call"])
        app.buttons["chat-call"].tap()
        let status = app.staticTexts["call-status"]
        waitFor(status)
        XCTAssertTrue(status.wait(for: \.label, toEqual: "Connecting…", timeout: 10))
        let reason = "Couldn’t reach the other person’s device: network. Try again in a moment."
        XCTAssertTrue(status.wait(for: \.label, toEqual: reason, timeout: 15))
        snapshot(app, "call-network-peer-light")
        // It stays (other ended calls clear after 2.5 seconds) and offers a voice message.
        Thread.sleep(forTimeInterval: 3.5)
        XCTAssertEqual(status.label, reason)
        XCTAssertTrue(app.buttons["call-leave-message"].exists)
        app.buttons["Close"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["call-screen"].waitForNonExistence(timeout: 5))
    }
}
