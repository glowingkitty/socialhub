// Voice messages and files in chats (docs/specs/chat-files.md): record (a synthetic recording with
// `-SHTestVoice`; the simulator's microphone can't be driven), preview, send, the player with the
// waveform, play/pause and speed; files (`-SHTestChatFile`): tiles in the composer, the bubble
// rows with the type icon, the warning before a script, guests locked. Transcription itself is
// covered by the kit test `TranscriptionTests` (the model mocked, no network request).
//
// Web counterparts: frontend/tests/flows/chat-files.spec.ts, frontend/tests/real/chat-files.spec.ts
// Written but unrun: Apple tests are not run on the Mac (owner rule, 28 Nov 2026); listed in
// apple/README.md "Written but unrun".
import XCTest

final class ChatFilesUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testVoiceMessageRecordPreviewSendAndPlay() {
        let app = launch(section: "chats", extra: ["-SHTestVoice"])
        app.buttons["chat-christopher"].tap()
        // The microphone sits right of the sticker button.
        XCTAssertGreaterThan(app.buttons["voice-record"].frame.minX, app.buttons["emoji-toggle"].frame.minX)
        recordHandsFree(app)
        waitFor(app.descendants(matching: .any)["voice-timer"])
        app.buttons["voice-cancel"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["voice-timer"].waitForNonExistence(timeout: 2))
        recordHandsFree(app)
        waitFor(app.descendants(matching: .any)["voice-timer"])
        app.buttons["voice-pause"].tap()
        waitFor(app.buttons["voice-preview-play"])
        app.buttons["send-message"].tap()
        let play = app.buttons.matching(identifier: "voice-play").firstMatch
        waitFor(play, timeout: 30)
        waitFor(app.descendants(matching: .any)["voice-waveform"])
        play.tap()
        waitFor(app.buttons["Pause voice message"])
        app.buttons["voice-speed"].firstMatch.tap()
        XCTAssertEqual(app.buttons["voice-speed"].firstMatch.label, "Playback speed 1.5×")
        // Your own voice messages offer no Transcribe (only the receiver transcribes).
        XCTAssertFalse(app.buttons["voice-transcribe"].exists)
    }

    func testFilesShowIconNameSizeAndWarnBeforeAScript() {
        let app = launch(section: "chats", extra: ["-SHTestChatFile"])
        app.buttons["chat-christopher"].tap()
        attachFile(in: app)
        waitFor(app.descendants(matching: .any)["composer-file-2"])
        XCTAssertFalse(app.staticTexts["Plan.pdf"].exists, "no file names in the composer")
        app.buttons["remove-file-2"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["composer-file-2"].waitForNonExistence(timeout: 2))
        attachFile(in: app)
        app.buttons["send-message"].tap()
        waitFor(app.staticTexts["Plan.pdf"], timeout: 30)
        waitFor(app.staticTexts["setup.sh"])
        app.buttons["Download setup.sh"].tap()
        waitFor(app.alerts["Open this file?"])
        app.alerts["Open this file?"].buttons["Cancel"].tap()
    }
    func testPDFCardAndViewer() {
        let app = launch(section: "chats", extra: ["-SHTestPDF"])
        app.buttons["chat-christopher"].tap()
        attachFile(in: app)
        waitFor(app.descendants(matching: .any)["composer-file-1"])
        app.buttons["send-message"].tap()

        let pdf = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Open Workshop plan.pdf")).firstMatch
        waitFor(pdf, timeout: 30)
        let preview = app.buttons["chat-pdf-preview-0"]
        waitFor(preview)
        XCTAssertEqual(preview.label, "Preview of Workshop plan.pdf")
        XCTAssertTrue((pdf.value as? String)?.contains("2 pages") == true)
        XCTAssertLessThan(preview.frame.maxY, pdf.frame.minY + 1)
        XCTAssertGreaterThan(preview.frame.width, pdf.frame.width)
        snapshot(app, "chat-document-card")

        preview.tap()
        let viewer = app.descendants(matching: .any)["chat-document-page"].firstMatch
        let position = app.descendants(matching: .any)["chat-pdf-page-position"].firstMatch
        waitFor(viewer)
        waitFor(position)
        XCTAssertEqual(position.label, "Page 1 of 2")
        snapshot(app, "chat-document-pdf-page-one")
        let next = app.buttons["Next page"]
        next.tap()
        expectation(for: NSPredicate(format: "label == %@", "Page 2 of 2"), evaluatedWith: position)
        waitForExpectations(timeout: 10)
        XCTAssertFalse(next.isEnabled)
        waitFor(app.buttons["Save or share"])
        snapshot(app, "chat-document-pdf-page-two")

        app.buttons["Previous page"].tap()
        expectation(for: NSPredicate(format: "label == %@", "Page 1 of 2"), evaluatedWith: position)
        waitForExpectations(timeout: 10)
        #if os(iOS)
        viewer.doubleTap()
        snapshot(app, "chat-document-pdf-zoom")
        viewer.doubleTap()
        viewer.pinch(withScale: 2, velocity: 1)
        viewer.doubleTap()
        viewer.swipeLeft()
        expectation(for: NSPredicate(format: "label == %@", "Page 2 of 2"), evaluatedWith: position)
        waitForExpectations(timeout: 10)
        #else
        viewer.doubleClick()
        snapshot(app, "chat-document-pdf-zoom")
        #endif
        app.buttons["Close fullscreen media"].tap()
    }

    func testDocumentPreviewsAndRasterizedSVG() {
        let app = launch(section: "chats", extra: ["-SHTestDocumentAttachments"])
        app.buttons["chat-christopher"].tap()
        attachFile(in: app)
        let composer = app.descendants(matching: .any)["chat-media-composer"]
        waitFor(composer, timeout: 30)
        composer.buttons["Send"].tap()

        for (name, state) in [("Workshop agenda.docx", "chat-document-word"), ("Workshop supplies.xlsx", "chat-document-sheet")] {
            app.buttons["Open \(name)"].tap()
            waitFor(app.images["Preview of \(name)"])
            snapshot(app, state)
            app.buttons["Close fullscreen media"].tap()
        }
        let photo = app.buttons["chat-media-tile-0"].firstMatch
        waitFor(photo)
        photo.tap()
        snapshot(app, "chat-document-svg")
    }

    private func attachFile(in app: XCUIApplication) {
        let options = app.buttons["chat-add"]
        waitFor(options)
        options.tap()
        let attachment = app.buttons["attach-file"]
        waitFor(attachment)
        let ready = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: attachment)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed, app.debugDescription)
        attachment.tap()
        let file = app.buttons["attach-other-file"]
        waitFor(file)
        file.tap()
    }

}
