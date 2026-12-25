// Calls UI tests (docs/specs/calls.md), demo mode: the voice and video buttons in a chat's
// header, calling → ringing → the running call with its security code, mute, minimise to the
// header's compact control and the top pill, the chat list's indicator, hang up and the call card /
// ended history lines; video with camera off/on and flip; the incoming video sheet
// (`-SHIncomingCall`, `-SHIncomingVideo`, `-SHIncomingScreen`) with the shared screen and zoom;
// the relay setting. Named screenshots call-active / call-video / call-remote-screen /
// call-incoming / call-header-control / call-pill in light and dark, call-video-no-remote-camera (web previews
// CallScreen?variant=active|video|remoteScreen|incomingVideo).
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
            // The demo answers after 2.4 s and is active 0.6 s later; a slow runner reads the label in
            // that window (Tier 1 51290066050 saw "Connecting…"). Web shows the same three texts.
            XCTAssertTrue(["Calling…", "Ringing…", "Connecting…"].contains(status.label), status.label)
            // The security code is hidden until ••• → Verify encryption (owner, 30 Nov 2026).
            let code = app.descendants(matching: .any)["call-code"]
            let options = app.buttons["call-options"]
            waitFor(options, timeout: 10)
            XCTAssertFalse(code.exists)
            options.tap()
            // The screen redraws every second for the running time. A finger that rests on the entry
            // longer than that always meets a redraw; the entry has to work all the same.
            let verify = app.buttons["call-verify"]
            waitFor(verify)
            if appearance == "light" { verify.tap() } else { verify.press(forDuration: 1.5) }
            waitFor(code)
            XCTAssertTrue(code.label.hasPrefix("Security code:"))
            XCTAssertTrue(app.staticTexts["Compare these with Christopher: if you both see the same four, nobody else can listen in."].exists)
            snapshot(app, "call-verify-\(appearance)")
            app.buttons["call-verify-done"].tap()
            XCTAssertFalse(code.exists)
            // The call's running time. A slow runner needs more than ten seconds to get here (0:16 in run
            // 51799818530), so any time counts, but the clock has to keep moving.
            let shown = status.label
            XCTAssertNotNil(shown.range(of: #"^\d+:[0-5]\d$"#, options: .regularExpression), shown)
            let moves = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", shown), object: status)
            XCTAssertEqual(XCTWaiter.wait(for: [moves], timeout: 5), .completed, "the time stands still at \(shown)")
            snapshot(app, "call-active-\(appearance)")

            // Mute is a toggle (`.isToggle`), which XCUITest no longer lists among buttons.
            let mute = app.descendants(matching: .any).matching(identifier: "call-mute").firstMatch
            mute.tap()
            XCTAssertEqual(mute.label, "Unmute")
            app.buttons["call-minimize"].tap()
            // In the call's chat: the header's compact control (no floating window).
            let control = app.descendants(matching: .any)["call-header-control"]
            waitFor(control)
            XCTAssertFalse(app.descendants(matching: .any)["call-pill"].exists, "no pill while the chat is open")
            // Owner, 13 Dec 2026: one round green button in the call button's place and size (44 pt),
            // the running time below it, no end button in the header; "…" keeps its place.
            let back = app.buttons["call-header-time"]
            XCTAssertEqual(back.frame.width, 44, accuracy: 1)
            XCTAssertEqual(back.frame.height, 44, accuracy: 1)
            XCTAssertFalse(app.buttons["call-header-end"].exists, "no end button in the header")
            let timer = app.staticTexts["call-header-timer"]
            if timer.exists { XCTAssertGreaterThanOrEqual(timer.frame.minY, back.frame.maxY - 1, "the time is below the button") }
            let more = app.buttons["chat-info-open"]
            if more.exists {
                XCTAssertLessThanOrEqual(more.frame.maxX, back.frame.minX + 0.5, "… and the button don't overlap")
            }
            snapshot(app, "call-header-control-\(appearance)")
            // Elsewhere: the pill at the top and the chat list's indicator.
            app.buttons["breadcrumb"].firstMatch.tap()
            let pill = app.buttons["call-pill"]
            waitFor(pill)
            XCTAssertTrue(app.buttons["chat-christopher"].label.hasSuffix(", call in progress"))
            snapshot(app, "call-pill-\(appearance)")
            pill.tap()
            waitFor(app.buttons["call-header-time"])
            // Typing in the chat, then back to the call: the keyboard goes away (owner, 13 Dec 2026).
            let field = app.textFields["message-field"].exists ? app.textFields["message-field"] : app.textViews["message-field"]
            if field.exists {
                field.tap()
                #if os(iOS)
                XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
                #endif
            }
            app.buttons["call-header-time"].tap()
            waitFor(app.buttons["call-end"])
            #if os(iOS)
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 3), "no keyboard over the call")
            #endif
            app.buttons["call-end"].tap()
            // The call screen closes at once (owner, 16 Dec 2026).
            XCTAssertTrue(app.descendants(matching: .any)["call-screen"].waitForNonExistence(timeout: 1.5))
            // One card for the call (Marco, 13 Dec 2026): kind, start time and length; no started line.
            let header = app.descendants(matching: .any).matching(identifier: "call-card-header").firstMatch
            waitFor(header, timeout: 6)
            // The card keeps each part on one line with no-break spaces ("29\u{00A0}s").
            let line = header.label.replacingOccurrences(of: "\u{00A0}", with: " ")
            XCTAssertNotNil(line.range(of: #"^Voice call · \d{1,2}:\d{2}.* · (\d+ s|\d+ min( \d+ s)?)$"#, options: .regularExpression), line)
            XCTAssertFalse(app.descendants(matching: .any)["call-line"].exists)
            XCTAssertFalse(app.staticTexts["Voice call started"].exists)
            app.terminate()
        }
    }

    func testIncomingSheetDeclineAndAccept() {
        let app = launch(section: "chats", extra: ["-SHIncomingCall", "christopher"])
        let sheet = app.descendants(matching: .any)["call-incoming"]
        waitFor(sheet)
        snapshot(app, "call-incoming-light")
        app.buttons["call-decline"].tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 1.5))
        app.terminate()

        let again = launch(section: "chats", extra: ["-SHIncomingCall", "christopher"])
        waitFor(again.buttons["call-accept"])
        again.buttons["call-accept"].tap()
        waitFor(again.buttons["call-options"], timeout: 10)
    }

    func testVideoCallCameraFlipAndUpgrade() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats")
            app.buttons["chat-christopher"].tap()
            // One call button (owner, 5 Dec 2026): press and hold is the video call.
            waitFor(app.buttons["chat-call"])
            XCTAssertFalse(app.buttons["chat-video-call"].exists, "no separate video button")
            app.buttons["chat-call"].press(forDuration: 0.8)
            waitFor(app.descendants(matching: .any)["call-preview"])
            waitFor(app.buttons["call-options"], timeout: 10)
            XCTAssertEqual(app.buttons["call-camera"].label, "Turn camera off")
            snapshot(app, "call-video-\(appearance)")
            app.buttons["call-flip"].tap()
            app.buttons["call-camera"].tap()
            XCTAssertEqual(app.buttons["call-camera"].label, "Turn camera on")
            XCTAssertFalse(app.descendants(matching: .any)["call-preview"].exists)
            XCTAssertFalse(app.buttons["call-flip"].exists)
            app.buttons["call-end"].tap()
            let header = app.descendants(matching: .any).matching(identifier: "call-card-header").firstMatch
            waitFor(header, timeout: 6)
            XCTAssertTrue(header.label.hasPrefix("Video call · "))
            app.terminate()
        }
        // A voice call turns into video with the camera button.
        let app = launch(section: "chats")
        app.buttons["chat-christopher"].tap()
        app.buttons["chat-call"].tap()
        waitFor(app.buttons["call-options"], timeout: 10)
        XCTAssertFalse(app.descendants(matching: .any)["call-preview"].exists)
        app.buttons["call-camera"].tap()
        waitFor(app.descendants(matching: .any)["call-preview"])
        // Without Christopher's camera his photo sits above the controls, never behind them or the
        // line under them (owner, 13 Dec 2026).
        let photo = app.descendants(matching: .any)["call-centre-avatar"]
        if photo.exists, !app.descendants(matching: .any)["call-remote-camera"].exists {
            let controlsTop = ["call-mute", "call-camera", "call-end"].map { app.buttons[$0].frame.minY }.min()!
            XCTAssertLessThanOrEqual(photo.frame.maxY, controlsTop + 0.5)
            XCTAssertGreaterThan(photo.frame.height, 40)
            snapshot(app, "call-video-no-remote-camera-light")
        }
    }

    func testIncomingVideoWithSharedScreenAndZoom() {
        let app = launch(section: "chats", extra: ["-SHIncomingCall", "christopher", "-SHIncomingVideo", "-SHIncomingScreen"])
        waitFor(app.buttons["call-accept-voice"])
        snapshot(app, "call-incoming-video-light")
        app.buttons["call-accept"].tap()
        let screen = app.descendants(matching: .any)["call-shared-screen"]
        waitFor(screen, timeout: 10)
        XCTAssertTrue(screen.label.hasSuffix("100 percent"))
        app.buttons["Zoom in"].tap()
        XCTAssertTrue(screen.label.hasSuffix("150 percent"))
        snapshot(app, "call-remote-screen-light")
        #if os(iOS)
        // iPhone and iPad: no Share button, a short note instead.
        XCTAssertFalse(app.buttons["call-share"].exists)
        XCTAssertTrue(app.staticTexts["Screen sharing works from a computer."].exists)
        #else
        XCTAssertTrue(app.buttons["call-share"].exists)
        #endif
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
        XCTAssertTrue(lines.element(boundBy: 0).label.hasPrefix("Voice call cancelled") || lines.element(boundBy: 0).label.hasPrefix("Video call cancelled"))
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

    /// iPhone and iPad (CallKit): "Show calls in iPhone Recents" is off by default and says iOS
    /// syncs Recents to iCloud. Mac: not shown.
    func testCallsInRecentsSetting() {
        let app = launch(section: "people")
        app.buttons["open-menu"].tap()
        let privacy = app.buttons["settings-group-privacy"]
        waitFor(privacy)
        privacy.tap()
        let recents = app.buttons["calls-in-recents"]
        #if os(iOS)
        waitFor(recents)
        XCTAssertFalse(recents.isSelected, "off by default, like Signal")
        XCTAssertTrue(recents.label.hasPrefix("Show calls in iP"))
        XCTAssertTrue(app.staticTexts["calls-in-recents-note"].label.contains("iCloud"))
        snapshot(app, "settings-calls-in-recents-light")
        recents.tap()
        XCTAssertTrue(recents.isSelected)
        recents.tap()
        XCTAssertFalse(recents.isSelected)
        #else
        waitFor(app.buttons["call-always-relay"])
        XCTAssertFalse(recents.exists)
        #endif
    }
}
