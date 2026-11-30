// Voice calls UI tests (docs/specs/calls.md), demo mode: the call button in a chat's header,
// calling → ringing → the running call with its security code, mute, minimise to the floating
// tile and back, hang up and the history line; the incoming sheet (`-SHIncomingCall`) with
// decline and accept; the relay setting. Named screenshots call-active / call-incoming /
// call-pip in light and dark (web previews CallScreen?variant=active|incoming|minimized).
//
// Web counterparts: frontend/tests/flows/calls.spec.ts, frontend/src/lib/components/CallScreen.preview.ts
// Written but unrun: Apple tests are not run on the Mac (owner rule, 28 Nov 2026); listed in
// apple/README.md "Written but unrun".
import XCTest

final class CallsUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testCallFromTheHeaderMuteMinimiseHangUpAndHistoryLine() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats")
            let row = app.buttons["chat-christopher"]
            waitFor(row)
            row.tap()
            waitFor(app.buttons["chat-call"])
            app.buttons["chat-call"].tap()
            waitFor(app.descendants(matching: .any)["call-screen"])
            let status = app.staticTexts["call-status"]
            waitFor(status)
            XCTAssertTrue(["Calling…", "Ringing…"].contains(status.label))
            let code = app.descendants(matching: .any)["call-code"]
            waitFor(code, timeout: 10)
            XCTAssertTrue(code.label.hasPrefix("Security code:"))
            XCTAssertTrue(status.label.hasPrefix("0:0"))
            snapshot(app, "call-active-\(appearance)")

            app.buttons["call-mute"].tap()
            XCTAssertEqual(app.buttons["call-mute"].label, "Unmute")
            app.buttons["call-minimize"].tap()
            let pip = app.descendants(matching: .any)["call-pip"]
            waitFor(pip)
            snapshot(app, "call-pip-\(appearance)")
            app.buttons["call-pip-open"].tap()
            waitFor(app.buttons["call-end"])
            app.buttons["call-end"].tap()
            waitFor(app.staticTexts["Call ended"])
            // A system line in the history, not a button (owner correction, 30 Nov 2026).
            let line = app.descendants(matching: .any).matching(identifier: "call-line").firstMatch
            waitFor(line, timeout: 6)
            XCTAssertTrue(line.label.hasPrefix("Voice call · "))
            XCTAssertFalse(app.buttons["call-line"].exists)
            app.terminate()
        }
    }

    func testIncomingSheetDeclineAndAccept() {
        let app = launch(section: "chats", extra: ["-SHIncomingCall", "christopher"])
        let sheet = app.descendants(matching: .any)["call-incoming"]
        waitFor(sheet)
        snapshot(app, "call-incoming-light")
        app.buttons["call-decline"].tap()
        waitFor(app.staticTexts["Declined"])
        app.terminate()

        let again = launch(section: "chats", extra: ["-SHIncomingCall", "christopher"])
        waitFor(again.buttons["call-accept"])
        again.buttons["call-accept"].tap()
        waitFor(again.descendants(matching: .any)["call-code"], timeout: 10)
    }

    func testSeveralCallsStackAsSystemLines() {
        let app = launch(section: "chats")
        app.buttons["chat-christopher"].tap()
        for _ in 0..<2 {
            waitFor(app.buttons["chat-call"])
            app.buttons["chat-call"].tap()
            waitFor(app.buttons["call-end"])
            app.buttons["call-end"].tap()
            waitFor(app.buttons["chat-call"], timeout: 6)
        }
        let lines = app.descendants(matching: .any).matching(identifier: "call-line")
        XCTAssertEqual(lines.count, 2)
        let first = lines.element(boundBy: 0).frame, second = lines.element(boundBy: 1).frame
        XCTAssertGreaterThanOrEqual(second.minY, first.maxY - 1, "one below the other")
        XCTAssertEqual(first.midX, second.midX, accuracy: 2, "both centred")
        XCTAssertTrue(lines.element(boundBy: 0).label.hasPrefix("Call cancelled"))
        XCTAssertFalse(app.buttons["call-line"].exists, "call lines are not buttons")
        snapshot(app, "chat-call-lines-light")
    }

    func testAlwaysRelaySetting() {
        let app = launch(section: "people")
        app.buttons["open-menu"].tap()
        let privacy = app.buttons["settings-group-privacy"]
        waitFor(privacy)
        privacy.tap()
        let relay = app.buttons["call-always-relay"]
        waitFor(relay)
        XCTAssertFalse(relay.isSelected)
        relay.tap()
        XCTAssertTrue(relay.isSelected)
    }
}
