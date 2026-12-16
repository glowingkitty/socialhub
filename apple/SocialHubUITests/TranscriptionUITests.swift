// On-device transcription of voice messages (docs/specs/voice-transcription.md "C"): the sender's
// device transcribes right after recording and the transcript travels in the same message; a
// received voice message without one is transcribed automatically on this device (no tap). A fake
// engine (`-SHTestTranscriber`: a fixed transcript, no model, no download) and a synthetic recording
// (`-SHTestVoice`; the simulator's microphone can't be driven). `-SHTestTranscriber` also seeds a
// received voice message without a transcript in Christopher's chat.
//
// Web counterpart: frontend/tests/components/chat-voice-playback.spec.ts.
// Written but unrun: Apple tests are not run on the Mac (owner rule, 28 Nov 2026); listed in
// apple/README.md "Written but unrun".
import XCTest

final class TranscriptionUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private let sentText = "Bring the drill to the workshop on Saturday."
    private let receivedText = "See you at the workshop at ten."

    private func transcripts(_ app: XCUIApplication) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: "voice-transcript")
    }

    func testSentVoiceMessageCarriesTheSendersTranscript() {
        let app = launch(section: "chats", extra: ["-SHTestVoice", "-SHTestTranscriber"])
        app.buttons["chat-christopher"].tap()
        let mic = app.buttons["voice-record"]
        waitFor(mic)
        // Hold to record and release: sent at once, with the transcript made on this device.
        let point = mic.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        point.press(forDuration: 1.6, thenDragTo: point)
        let sent = transcripts(app).matching(NSPredicate(format: "label == %@", sentText)).firstMatch
        waitFor(sent, timeout: 30)
        // No editing step and nothing to tap.
        XCTAssertFalse(app.buttons["voice-transcribe"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["speech-model-progress"].exists)
    }

    func testReceivedVoiceMessageWithoutTranscriptIsTranscribedAutomatically() {
        let app = launch(section: "chats", extra: ["-SHTestTranscriber"])
        app.buttons["chat-christopher"].tap()
        // The seeded received voice message has no transcript; it appears without any tap.
        let received = transcripts(app).matching(NSPredicate(format: "label == %@", receivedText)).firstMatch
        waitFor(received, timeout: 30)
        // A small grey label says the text is an automatic transcript (Marco, 14 Dec 2026).
        let label = app.staticTexts.matching(identifier: "voice-transcript-label").firstMatch
        XCTAssertTrue(label.exists)
        XCTAssertEqual(label.label, "Transcribed on device:")
        XCTAssertLessThanOrEqual(label.frame.maxY, received.frame.minY + 1)
        XCTAssertFalse(app.staticTexts["Pauses removed"].exists)
        snapshot(app, "\(device)-light-chat-voice-transcript-label")
        XCTAssertFalse(app.buttons["voice-transcribe"].exists)
        XCTAssertFalse(app.buttons["summary-full-message"].exists)
        XCTAssertFalse(app.buttons["Show more"].exists)
    }

    func testTouchMessageMenuEnablesNativeSelectionForOneTranscript() {
        let app = launch(section: "chats", extra: ["-SHTestTranscriber"])
        app.buttons["chat-christopher"].tap()
        let transcript = transcripts(app).matching(NSPredicate(format: "label == %@", receivedText)).firstMatch
        waitFor(transcript, timeout: 30)
        transcript.press(forDuration: 0.65)
        let select = app.buttons["message-action-select-text"]
        waitFor(select)
        XCTAssertTrue(select.isEnabled, "a received transcript can be selected")
        select.tap()

        let selected = app.textViews["selected-voice-transcript"]
        if !selected.waitForExistence(timeout: 10) {
            // Diagnostics for CI, where no screenshot comes back.
            print("VOICE-SELECT-DEBUG\n\(app.debugDescription)")
        }
        waitFor(selected)
        XCTAssertEqual(app.textViews.matching(identifier: "selected-voice-transcript").count, 1)
        XCTAssertFalse(app.textViews["selected-message-text"].exists)
        XCTAssertEqual(selected.value as? String, receivedText)
        XCTAssertFalse(app.buttons["message-action-select-text"].exists)
        snapshot(app, "\(device)-light-chat-voice-select-text")

        app.buttons["breadcrumb"].tap()
        XCTAssertTrue(selected.waitForNonExistence(timeout: 5))
        XCTAssertTrue(transcript.exists, "The outside tap exits selection in the same chat")
    }

    func testTouchMessageMenuEnablesNativeSelectionForOneMessage() {
        let app = launch(section: "chats")
        app.buttons["chat-christopher"].tap()
        let row = app.descendants(matching: .any)["chat-message-row-m3"]
        waitFor(row)
        row.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
            .withOffset(CGVector(dx: 32, dy: 0)).press(forDuration: 0.65)
        let select = app.buttons["message-action-select-text"]
        waitFor(select)
        select.tap()
        let selected = app.textViews["selected-message-text"]
        waitFor(selected)
        XCTAssertEqual(app.textViews.matching(identifier: "selected-message-text").count, 1)
        XCTAssertFalse(app.buttons["message-action-select-text"].exists)
        snapshot(app, "\(device)-light-chat-select-text")
        app.buttons["breadcrumb"].tap()
        XCTAssertTrue(selected.waitForNonExistence(timeout: 5))
        XCTAssertTrue(row.exists)
    }

    func testLongVoiceSummarySwitchesToFullTranscriptAndBack() {
        assertSummarySwitch(fixture: "-SHTestVoiceSummary", textID: "voice-transcript", state: "chat-voice")
    }

    /// Text messages are summarised only on request (Marco, 14 Dec 2026): "Summarize" in the message
    /// menu (right after "Select text"), "Summarising…" with Cancel, then the paragraph; the menu then
    /// offers "Summarize again". `-SHTestTextSummary` stands in for a downloaded model.
    func testLongTextIsSummarisedOnRequestFromTheMessageMenu() {
        let app = launch(section: "chats", extra: ["-SHTestTranscriber", "-SHTestTextSummary"])
        app.buttons["chat-christopher"].tap()
        let full = app.descendants(matching: .any).matching(identifier: "message-text")
            .matching(NSPredicate(format: "label CONTAINS %@", "twelve fifteen")).firstMatch
        waitFor(full)
        XCTAssertFalse(app.staticTexts["Local AI summary"].exists, "no automatic summary for a text message")
        let row = app.descendants(matching: .any)["chat-message-row-summary-fixture-text"]
        func openMenu() {
            row.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 32, dy: 0)).press(forDuration: 0.65)
        }
        openMenu()
        let summarize = app.buttons["message-action-summarize"]
        waitFor(summarize)
        XCTAssertEqual(summarize.label, "Summarize")
        summarize.tap()
        waitFor(app.descendants(matching: .any)["summary-progress"])
        let summary = app.staticTexts["Local AI summary"]
        waitFor(summary)
        XCTAssertFalse(full.exists)
        XCTAssertTrue(app.staticTexts["Gemma 4 E2B"].exists)
        snapshot(app, "\(device)-light-chat-text-summary")
        let toggle = app.buttons["summary-full-message"]
        toggle.tap()
        waitFor(full)
        snapshot(app, "\(device)-light-chat-text-summary-full")
        openMenu()
        let again = app.buttons["message-action-summarize"]
        waitFor(again)
        XCTAssertEqual(again.label, "Summarize again")
    }

    /// A long received voice message offers Gemma once; "Not now" hides the card.
    func testLongVoiceMessageOffersLocalSummariesOnce() {
        let app = launch(section: "chats", extra: ["-SHTestTranscriber", "-SHTestSummaryDownload"])
        app.buttons["chat-christopher"].tap()
        let later = app.buttons["summary-offer-later"]
        waitFor(later)
        XCTAssertTrue(app.buttons["summary-offer-on"].exists)
        snapshot(app, "\(device)-light-chat-summary-offer")
        later.tap()
        XCTAssertTrue(later.waitForNonExistence(timeout: 5))
    }

    func testVoiceSummaryShowsLoadingGenerationAndSpecificFailure() {
        let app = launch(section: "chats", extra: [
            "-SHTestTranscriber", "-SHTestVoiceSummary", "-SHTestSummaryProgress", "-SHTestSummaryError",
        ])
        app.buttons["chat-christopher"].tap()
        let phase = app.staticTexts["summary-phase"]
        let cancel = app.buttons["summary-cancel"]
        waitFor(phase)
        XCTAssertEqual(phase.label, "Loading model…")
        XCTAssertTrue(cancel.exists)
        snapshot(app, "\(device)-light-chat-summary-loading")
        let generating = app.staticTexts.matching(NSPredicate(format: "label == %@", "Summarising…")).firstMatch
        waitFor(generating)
        XCTAssertTrue(cancel.exists)
        snapshot(app, "\(device)-light-chat-summary-generating")
        let failure = app.staticTexts["summary-failed"]
        waitFor(failure)
        XCTAssertEqual(failure.label, "The model’s summary did not pass the quality checks. Try again or choose another model.")
        XCTAssertTrue(app.descendants(matching: .any)["voice-transcript"].exists)
        snapshot(app, "\(device)-light-chat-summary-failed")
    }

    func testVoiceSummaryCanCancelDuringModelLoading() {
        let app = launch(section: "chats", extra: [
            "-SHTestTranscriber", "-SHTestVoiceSummary", "-SHTestSummaryProgress",
        ])
        app.buttons["chat-christopher"].tap()
        let cancel = app.buttons["summary-cancel"]
        waitFor(cancel)
        cancel.tap()
        XCTAssertFalse(app.staticTexts["summary-phase"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["voice-transcript"].exists)
    }

    func testLongVoiceTranscriptIsFullWithoutSummaryModel() {
        assertFullMessage(fixture: "-SHTestVoiceSummary", textID: "voice-transcript", state: "chat-voice")
    }

    func testLongTextMessageIsFullWithoutSummaryModel() {
        assertFullMessage(fixture: "-SHTestTextSummary", textID: "message-text", state: "chat-text")
    }

    private func assertSummarySwitch(fixture: String, textID: String, state: String) {
        let app = launch(section: "chats", extra: ["-SHTestTranscriber", fixture])
        app.buttons["chat-christopher"].tap()
        let summary = app.staticTexts["Local AI summary"]
        let full = app.descendants(matching: .any).matching(identifier: textID)
            .matching(NSPredicate(format: "label CONTAINS %@", "twelve fifteen")).firstMatch
        let toggle = app.buttons["summary-full-message"]
        waitFor(summary)
        waitFor(toggle)
        XCTAssertFalse(full.exists)
        XCTAssertEqual(toggle.label, fixture == "-SHTestVoiceSummary" ? "Show transcript" : "Show full message")
        snapshot(app, "\(device)-light-\(state)-summary")
        toggle.tap()
        waitFor(full)
        XCTAssertFalse(summary.exists)
        XCTAssertEqual(toggle.label, "Show summary")
        snapshot(app, "\(device)-light-\(state)-summary-full")
        if !toggle.isHittable { app.swipeUp() }
        toggle.tap()
        waitFor(summary)
        XCTAssertFalse(full.exists)
    }

    private func assertFullMessage(fixture: String, textID: String, state: String) {
        let app = launch(section: "chats", extra: ["-SHTestTranscriber", fixture, "-SHTestNoMessageSummary"])
        app.buttons["chat-christopher"].tap()
        let full = app.descendants(matching: .any).matching(identifier: textID)
            .matching(NSPredicate(format: "label CONTAINS %@", "twelve fifteen")).firstMatch
        waitFor(full)
        XCTAssertFalse(app.staticTexts["Local AI summary"].exists)
        XCTAssertFalse(app.buttons["summary-full-message"].exists)
        XCTAssertFalse(app.buttons["Show more"].exists)
        snapshot(app, "\(device)-light-\(state)-no-summary")
    }

    func testTimedTranscriptFollowsVoicePlayback() {
        let app = launch(section: "chats", extra: ["-SHTestTranscriber"])
        app.buttons["chat-christopher"].tap()
        let received = transcripts(app).matching(NSPredicate(format: "label == %@", receivedText)).firstMatch
        waitFor(received, timeout: 30)
        let play = app.buttons.matching(NSPredicate(format: "label == %@", "Play voice message")).firstMatch
        waitFor(play)
        play.tap()
        waitFor(app.buttons.matching(NSPredicate(format: "label == %@", "Pause voice message")).firstMatch)
        let progress = expectation(description: "The three-second fixture has played some words")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { progress.fulfill() }
        wait(for: [progress], timeout: 2)
        snapshot(app, "\(device)-light-chat-voice-progress")
        XCTAssertTrue(play.wait(for: \.label, toEqual: "Play voice message", timeout: 6))
        XCTAssertTrue(received.exists)
        snapshot(app, "\(device)-light-chat-voice-complete")
    }

    func testLocalNoticePersistsInTheFirstChat() {
        let app = launch(section: "chats", extra: ["-SHTestTranscriber", "-SHResetVoiceNotice"])
        app.buttons["chat-christopher"].tap()
        let notice = app.staticTexts["voice-transcription-notice"]
        waitFor(notice, timeout: 30)
        XCTAssertEqual(app.staticTexts.matching(identifier: "voice-transcription-notice").count, 1)
        snapshot(app, "\(device)-light-chat-voice-transcription-notice")
        app.terminate()

        let reopened = launch(section: "chats")
        reopened.buttons["chat-christopher"].tap()
        waitFor(reopened.staticTexts["voice-transcription-notice"])
        reopened.buttons["breadcrumb"].tap()
        let otherChat = reopened.buttons["chat-lena"]
        waitFor(otherChat)
        otherChat.tap()
        XCTAssertTrue(reopened.staticTexts["voice-transcription-notice"].waitForNonExistence(timeout: 5))
    }

    func testLargeTranscriberAsksBeforeDownloading() {
        let app = launch(section: "chats", extra: ["-SHTestTranscriber", "-SHTestTranscriberConsent"])
        app.buttons["chat-christopher"].tap()
        let transcribe = app.buttons["transcription-model-download"].firstMatch
        waitFor(transcribe)
        XCTAssertFalse(app.descendants(matching: .any)["speech-model-progress"].exists)
        transcribe.tap()
        waitFor(app.staticTexts["Download transcription model?"])
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "337 MB")).firstMatch.exists)
        snapshot(app, "\(device)-light-chat-voice-model-consent")
        app.buttons["Cancel"].tap()
        XCTAssertFalse(app.descendants(matching: .any)["speech-model-progress"].exists)
    }

    func testWhileTheModelDownloadsTheBubbleShowsProgress() {
        let app = launch(section: "chats", extra: ["-SHTestTranscriber", "-SHTestTranscriberDownloading"])
        app.buttons["chat-christopher"].tap()
        waitFor(app.descendants(matching: .any)["speech-model-progress"], timeout: 30)
        XCTAssertEqual(transcripts(app).count, 0)
        snapshot(app, "\(device)-light-chat-voice-model-progress")
    }

    /// The chat list shows the voice message's transcript once it exists (docs/specs/
    /// voice-transcription.md "Previews"; web tests/flows/voice-preview.spec.ts).
    func testChatListShowsTheVoiceMessagesTranscript() {
        let app = launch(section: "chats", extra: ["-SHTestTranscriber"])
        let row = app.buttons["chat-christopher"]
        waitFor(row)
        // The seeded received voice message (3 s) gets its fallback transcript on this device,
        // without opening the chat.
        let shown = NSPredicate(format: "value == %@", "🎤 0:03 · \(receivedText)")
        expectation(for: shown, evaluatedWith: row)
        waitForExpectations(timeout: 30)
    }
}
