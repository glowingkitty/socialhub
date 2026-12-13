// Two-device call check (owner, 12 Dec 2026): a real call through staging between two cabled
// devices, or a cabled iPhone/iPad and this Mac's app, one test process per device, started
// together by apple/scripts/device-call-pair.sh. Covers what Marco's TestFlight calls hit:
// the answering device rings and answers (also a Mac, whose sandbox blocked WebRTC's sockets),
// the caller's video reaches the other side, the answering side turns its camera on mid-call
// (it crashed in the camera capturer) and the caller sees it, and after the hang up both screens
// say "Call ended" and close by themselves. With SH_CALL_PAIR_ANSWER=lockscreen (iPhone or iPad
// callee) the device locks first and the call is answered on the lock screen through CallKit;
// both sides then check that audio flows both ways (owner, 13 Dec 2026: no audio after a CallKit
// answer), from the call screen's test-only probe `call-audio-flow`.
//
// Off unless the runner's environment has SH_CALL_PAIR_ROLE=caller|callee (xcodebuild:
// TEST_RUNNER_SH_CALL_PAIR_ROLE), with TEST_RUNNER_SH_CALL_PAIR_EMAIL / _PASSWORD for this
// device's account and _PEER_NAME for the other one: the staging fixture pair
// (`staging_call_pair`, call-device-a/b@example.org, password only). Live mode, staging API.
// Both accounts are hidden test accounts; never a real person's account.
//
// Web counterpart: frontend/tests/real/calls.spec.ts ("a voice call becomes video both ways
// mid-call…", "video: …").
import XCTest

final class LiveCallPairUITests: XCTestCase {
    private var env: [String: String] { ProcessInfo.processInfo.environment }
    private var role: String { env["SH_CALL_PAIR_ROLE"] ?? "" }

    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipUnless(["caller", "callee"].contains(role), "Two-device call check is off (SH_CALL_PAIR_ROLE=caller|callee).")
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }
    private func wait(_ element: XCUIElement, _ timeout: TimeInterval, _ what: String) {
        XCTAssertTrue(element.waitForExistence(timeout: timeout), "\(role): \(what)")
    }
    private func shot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "call-pair-\(role)-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
    private func type(_ element: XCUIElement, _ text: String) {
        element.tap()
        element.typeText(text)
    }

    /// Camera and microphone prompts on a device that hasn't answered them yet.
    private func allowPrompts() {
        addUIInterruptionMonitor(withDescription: "permissions") { alert in
            for label in ["Allow", "OK", "Allow While Using App"] where alert.buttons[label].exists {
                alert.buttons[label].tap()
                return true
            }
            return false
        }
    }

    private func signIn(_ app: XCUIApplication) throws {
        let email = try XCTUnwrap(env["SH_CALL_PAIR_EMAIL"]), password = try XCTUnwrap(env["SH_CALL_PAIR_PASSWORD"])
        let menu = app.buttons["open-menu"].firstMatch
        wait(menu, 40, "the menu")
        menu.tap()
        let logIn = any(app, "menu-log-in")
        wait(logIn, 10, "Log in in the menu")
        logIn.tap()
        let emailField = app.textFields["login-email"]
        wait(emailField, 10, "the email field")
        type(emailField, email)
        type(app.secureTextFields["login-password"], password)
        app.buttons["login-submit"].tap()
        XCTAssertTrue(app.buttons["login-submit"].waitForNonExistence(timeout: 60), "\(role): login did not finish")
        shot(app, "1-signed-in")
    }

    func testCallBothCamerasAndHangUp() throws {
        let peer = try XCTUnwrap(env["SH_CALL_PAIR_PEER_NAME"])
        allowPrompts()
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHReduceMotion", "-SHAppearance", "light", "-SHSection", "chats"]
        app.launchEnvironment["SH_LIVE_UI_TESTS"] = "1"
        app.launch()
        try signIn(app)
        if role == "caller" { try call(app, peer) } else { try answer(app) }
    }

    /// Starts the chat (after the other device signed in, so both are members) and a video call.
    private func call(_ app: XCUIApplication, _ peer: String) throws {
        Thread.sleep(forTimeInterval: 25)
        if app.buttons["tab-chats"].exists { app.buttons["tab-chats"].tap() }
        let add = app.buttons["add-fab"]
        wait(add, 20, "the add button")
        add.tap()
        let chooser = any(app, "new-chat-chooser")
        wait(chooser, 10, "the new chat chooser")
        let person = chooser.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", peer)).firstMatch
        wait(person, 30, "\(peer) in the chooser")
        person.tap()
        let callButton = app.buttons["chat-call"]
        wait(callButton, 30, "the call button")
        // Press and hold: a video call.
        callButton.press(forDuration: 0.8)
        wait(any(app, "call-preview"), 20, "the caller's own camera")
        shot(app, "2-calling")
        // Connected: the timer runs.
        let status = app.staticTexts["call-status"]
        XCTAssertTrue(status.wait(for: \.label, toMatch: "^0:\\d\\d", timeout: 120), "\(role): connected (\(status.label))")
        shot(app, "3-connected")
        assertAudioFlows(app)
        if env["SH_CALL_PAIR_ANSWER"] == "lockscreen" {
            // The other side hangs up after its own audio check; no camera step.
            wait(app.staticTexts["Call ended"], 180, "Call ended")
            XCTAssertTrue(any(app, "call-screen").waitForNonExistence(timeout: 5), "\(role): the screen closed by itself")
            return
        }
        // The other side turns its camera on mid-call: its picture arrives here.
        wait(any(app, "call-remote-camera"), 120, "the other side's camera")
        shot(app, "4-both-cameras")
        // The other side hangs up: "Call ended", then the screen closes by itself.
        wait(app.staticTexts["Call ended"], 120, "Call ended")
        shot(app, "5-ended")
        XCTAssertTrue(any(app, "call-screen").waitForNonExistence(timeout: 5), "\(role): the screen closed by itself")
    }

    /// Seconds captured with energy and seconds played, both growing: audio flows both ways here.
    private func assertAudioFlows(_ app: XCUIApplication) {
        let probe = app.descendants(matching: .any)["call-audio-flow"]
        wait(probe, 30, "the audio probe")
        func read() -> (Double, Double, Double) {
            var out: [String: Double] = [:]
            for part in ((probe.value as? String) ?? "").split(separator: " ") {
                let kv = part.split(separator: "=")
                if kv.count == 2 { out[String(kv[0])] = Double(kv[1]) ?? 0 }
            }
            return (out["captured"] ?? 0, out["energy"] ?? 0, out["played"] ?? 0)
        }
        let first = read()
        Thread.sleep(forTimeInterval: 6)
        let later = read()
        XCTAssertGreaterThan(later.0 - first.0, 3, "\(role): the microphone captures (\(probe.value ?? ""))")
        XCTAssertGreaterThan(later.1, 0, "\(role): the microphone hears something")
        XCTAssertGreaterThan(later.2 - first.2, 3, "\(role): the other side's audio plays (\(probe.value ?? ""))")
    }

    /// Answers (voice first), sees the caller's video, turns the camera on, then hangs up.
    private func answer(_ app: XCUIApplication) throws {
        let accept = app.buttons["call-accept-voice"]
        #if os(iOS)
        if env["SH_CALL_PAIR_ANSWER"] == "lockscreen" {
            try answerOnLockScreen(app)
            return
        }
        // On iPhone and iPad CallKit may show the system's incoming banner instead of the sheet.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deadline = Date().addingTimeInterval(240)
        while Date() < deadline && !accept.exists && !app.buttons["call-accept"].exists {
            if springboard.buttons["Accept"].exists { springboard.buttons["Accept"].tap(); break }
            Thread.sleep(forTimeInterval: 1)
        }
        #else
        _ = accept.waitForExistence(timeout: 240)
        #endif
        if accept.exists { shot(app, "2-incoming"); accept.tap() } else if app.buttons["call-accept"].exists { app.buttons["call-accept"].tap() }
        let status = app.staticTexts["call-status"]
        XCTAssertTrue(status.wait(for: \.label, toMatch: "^0:\\d\\d$", timeout: 120), "\(role): connected (\(status.label))")
        // The caller's video arrives here.
        wait(any(app, "call-remote-camera"), 60, "the caller's camera")
        shot(app, "3-caller-video")
        // Camera on mid-call (crashed before): our own preview shows and the call keeps running.
        app.buttons["call-camera"].tap()
        wait(any(app, "call-preview"), 30, "our own camera")
        Thread.sleep(forTimeInterval: 15)
        XCTAssertEqual(app.state, .runningForeground, "\(role): the app is still running")
        XCTAssertTrue(status.label.hasPrefix("0:") || status.label.hasPrefix("1:"), "\(role): still connected (\(status.label))")
        shot(app, "4-both-cameras")
        app.buttons["call-end"].tap()
        wait(app.staticTexts["Call ended"], 10, "Call ended")
        XCTAssertTrue(any(app, "call-screen").waitForNonExistence(timeout: 5), "\(role): the screen closed by itself")
    }
}

#if os(iOS)
extension LiveCallPairUITests {
    /// Lock the device, let the call ring on the lock screen, answer it through CallKit, check
    /// audio both ways, then unlock into the app and hang up.
    fileprivate func answerOnLockScreen(_ app: XCUIApplication) throws {
        let device = XCUIDevice.shared
        // No public lock in XCUITest: the test bundle's private selector (never in the app).
        let lock = NSSelectorFromString("pressLockButton")
        try XCTSkipUnless(device.responds(to: lock), "this Xcode cannot lock the device")
        device.perform(lock)
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deadline = Date().addingTimeInterval(240)
        var answered = false
        while Date() < deadline, !answered {
            let slider = springboard.sliders.firstMatch
            if springboard.buttons["Accept"].exists { springboard.buttons["Accept"].tap(); answered = true }
            else if slider.exists { slider.adjust(toNormalizedSliderPosition: 1); answered = true }
            else { Thread.sleep(forTimeInterval: 1) }
        }
        XCTAssertTrue(answered, "\(role): the call rang on the lock screen")
        add({ let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot()); a.name = "call-pair-\(role)-lockscreen-answered"; a.lifetime = .keepAlways; return a }())
        // Audio while still locked: the caller checks its side at the same time.
        Thread.sleep(forTimeInterval: 8)
        // Into the app (unlocks with no passcode on the test device), then the probe.
        app.activate()
        let status = app.staticTexts["call-status"]
        XCTAssertTrue(status.wait(for: \.label, toMatch: "^\\d+:\\d\\d", timeout: 60), "\(role): connected (\(status.label))")
        XCTAssertFalse(status.label.contains("muted"), "\(role): not muted after the answer (\(status.label))")
        assertAudioFlows(app)
        shot(app, "4-lockscreen-call")
        app.buttons["call-end"].tap()
        wait(app.staticTexts["Call ended"], 10, "Call ended")
        XCTAssertTrue(any(app, "call-screen").waitForNonExistence(timeout: 5), "\(role): the screen closed by itself")
    }
}
#endif

private extension XCUIElement {
    /// Polls `keyPath` until it matches `pattern` (a regular expression).
    func wait(for keyPath: KeyPath<XCUIElement, String>, toMatch pattern: String, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if exists, self[keyPath: keyPath].range(of: pattern, options: .regularExpression) != nil { return true }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return false
    }
}
