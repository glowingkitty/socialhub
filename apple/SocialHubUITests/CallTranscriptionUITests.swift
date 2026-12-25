// Call transcription UI tests (docs/specs/voice-transcription.md "D. Calls", "Which device
// transcribes", "Summaries"), demo mode: this device turns on Transcribe, the simulated person
// allows, the toggle glows and the status says where it runs (the simulated person's app, elected
// for a downloaded model) and that the AI summary comes at the end; stop keeps the section; the
// other side asks (`-SHTranscribeCall`) and this device declines or allows; after the call the
// transcript item and the AI summary (sparkle, bullets, model note) in the chat. Nobody able
// (`-SHPeerTranscribeCap 0` with `-SHTranscriberNotReady`): the greyed-out toggle. Named
// screenshots call-transcribe-asked / -active / -stopped, call-card-summary and call-card-expanded in light
// and dark (web previews CallScreen?variant=transcribeAsked|transcribeActive|transcribeStopped,
// CallTranscript?variant=twoSections, CallSummary?variant=apple).
//
// Web counterparts: frontend/tests/flows/call-transcription.spec.ts,
// frontend/tests/components/call-transcription.spec.ts.
// Written but unrun: Apple tests are not run on the Mac (owner rule, 28 Nov 2026); listed in
// apple/README.md "Written but unrun".
import XCTest

final class CallTranscriptionUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func startCall(_ app: XCUIApplication) {
        let row = app.buttons["chat-christopher"]
        waitFor(row)
        row.tap()
        waitFor(app.buttons["chat-call"])
        app.buttons["chat-call"].tap()
        waitFor(app.descendants(matching: .any)["call-screen"])
        waitFor(app.buttons["call-transcribe"], timeout: 10)
    }

    func testTurnOnTheOtherSideAllowsStopKeepsTheSectionAndTheTranscriptGoesIntoTheChat() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats")
            startCall(app)
            let toggle = app.buttons["call-transcribe"]
            XCTAssertEqual(toggle.label, "Transcribe this call")
            toggle.tap()
            let status = app.descendants(matching: .any)["call-transcribe-status"]
            waitFor(status)
            XCTAssertTrue(status.label.hasPrefix("Waiting for Christopher"))
            XCTAssertEqual(toggle.label, "Cancel the transcription request")
            // Christopher allows after a moment: on, with the glow, on this device.
            let running = NSPredicate(format: "label == %@", "Transcribing on Christopher’s device · AI summary at the end")
            expectation(for: running, evaluatedWith: status)
            waitForExpectations(timeout: 6)
            XCTAssertEqual(toggle.label, "Stop transcription")
            XCTAssertEqual(toggle.value as? String, "On")
            snapshot(app, "call-transcribe-active-\(appearance)")
            // Minimised: the pill keeps the reminder.
            app.buttons["call-minimize"].tap()
            app.buttons["breadcrumb"].firstMatch.tap()
            waitFor(app.buttons["call-pill"])
            XCTAssertTrue(app.buttons["call-pill"].label.contains("being transcribed"))
            app.buttons["call-pill"].tap()
            app.buttons["call-header-time"].tap()
            // Stop: at once, what was transcribed is kept.
            waitFor(toggle)
            toggle.tap()
            XCTAssertEqual(status.label, "You stopped transcription · what was transcribed is kept")
            XCTAssertEqual(toggle.value as? String, "Off")
            snapshot(app, "call-transcribe-stopped-\(appearance)")
            app.buttons["call-end"].tap()
            app.buttons["Close"].firstMatch.tap()
            // ONE card for the call (Marco, 13 Dec 2026): header with start and length, the AI
            // summary Christopher's device made, and the transcript only on demand.
            let card = app.descendants(matching: .any)["call-card"]
            waitFor(card, timeout: 6)
            XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "call-card").count, 1)
            XCTAssertFalse(app.descendants(matching: .any)["call-line"].exists, "no separate started line")
            let header = app.descendants(matching: .any)["call-card-header"]
            XCTAssertTrue(header.label.hasPrefix("Voice call · "))
            let summary = app.descendants(matching: .any)["call-summary"]
            waitFor(summary, timeout: 6)
            XCTAssertTrue(app.staticTexts["AI summary of the call"].exists)
            XCTAssertTrue(app.staticTexts["Gemma 4 E2B"].exists)
            XCTAssertGreaterThan(app.descendants(matching: .any).matching(identifier: "call-summary-text").count, 0)
            XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "call-transcript-line").firstMatch.exists)
            XCTAssertFalse(app.buttons["call-transcript-download"].exists)
            snapshot(app, "call-card-summary-\(appearance)")
            // Show full transcript: one continuous list (no sections), each line with picture,
            // name and time; Download only now.
            let transcriptToggle = app.buttons["call-transcript-toggle"]
            XCTAssertEqual(transcriptToggle.label, "Show transcript")
            transcriptToggle.tap()
            XCTAssertEqual(transcriptToggle.label, "Show summary")
            XCTAssertFalse(summary.exists)
            let line = app.descendants(matching: .any).matching(identifier: "call-transcript-line").firstMatch
            waitFor(line)
            XCTAssertTrue(line.label.hasPrefix("Christopher") || line.label.hasPrefix("You"))
            XCTAssertTrue(line.label.contains("0:0"))
            XCTAssertFalse(app.buttons["call-transcript-section"].exists)
            waitFor(app.buttons["call-transcript-download"])
            snapshot(app, "call-card-expanded-\(appearance)")
            app.terminate()
        }
    }

    func testTheOtherSideAsksDeclineThenAllowOnTheNextRequest() {
        let app = launch(section: "chats", extra: ["-SHTranscribeCall", "2"])
        startCall(app)
        let prompt = app.descendants(matching: .any)["call-transcribe-prompt"]
        waitFor(prompt, timeout: 8)
        XCTAssertTrue(app.staticTexts["Allow this call to be transcribed on device?"].exists)
        snapshot(app, "call-transcribe-asked-light")
        app.buttons["call-transcribe-decline"].tap()
        let status = app.descendants(matching: .any)["call-transcribe-status"]
        waitFor(status)
        XCTAssertEqual(status.label, "You declined transcription")
        XCTAssertFalse(prompt.exists)
        // Asked again: a new section only after allowing.
        waitFor(prompt, timeout: 8)
        app.buttons["call-transcribe-allow"].tap()
        let running = NSPredicate(format: "label == %@", "Transcribing on Christopher’s device · AI summary at the end")
        expectation(for: running, evaluatedWith: status)
        waitForExpectations(timeout: 4)
        XCTAssertEqual(app.buttons["call-transcribe"].label, "Stop transcription")
        // Anyone can stop it.
        app.buttons["call-transcribe"].tap()
        XCTAssertEqual(status.label, "You stopped transcription · what was transcribed is kept")
        app.buttons["call-end"].tap()
        app.terminate()
    }

    /// Nobody in the call can transcribe (no speech model here, `-SHTranscriberNotReady`; the
    /// other side neither, `-SHPeerTranscribeCap 0`): the toggle shows greyed out and a tap explains
    /// why. Web: flows/call-transcription.spec.ts "a call nobody can transcribe".
    func testGreyedOutWhenNobodyCanTranscribeExplains() {
        let app = launch(section: "chats", extra: ["-SHTranscriberNotReady", "-SHPeerTranscribeCap", "0"])
        startCall(app)
        let toggle = app.buttons["call-transcribe"]
        XCTAssertEqual(toggle.label, "Transcribe, not available here")
        XCTAssertEqual(toggle.value as? String, "Unavailable")
        XCTAssertTrue(toggle.isEnabled)
        toggle.tap()
        let note = app.descendants(matching: .any)["call-transcribe-unavailable"]
        waitFor(note)
        XCTAssertTrue(app.staticTexts["Transcription runs offline on this device. The speech model is still downloading; try again once it’s ready."].exists)
        snapshot(app, "call-transcribe-unavailable-light")
        app.terminate()
    }

    /// Without the speech model here but with the other side's app able: this device may still
    /// ask; the other side's app transcribes. Web: components "the browser may ask".
    func testWithoutTheModelThisDeviceMayAskTheOtherAppTranscribes() {
        let app = launch(section: "chats", extra: ["-SHTranscriberNotReady"])
        startCall(app)
        let toggle = app.buttons["call-transcribe"]
        XCTAssertEqual(toggle.label, "Transcribe this call")
        toggle.tap()
        let status = app.descendants(matching: .any)["call-transcribe-status"]
        let running = NSPredicate(format: "label == %@", "Transcribing on Christopher’s device · AI summary at the end")
        expectation(for: running, evaluatedWith: status)
        waitForExpectations(timeout: 6)
        XCTAssertEqual(toggle.value as? String, "On")
        app.terminate()
    }
}
