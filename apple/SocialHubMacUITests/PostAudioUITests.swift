import XCTest

extension XCUIApplication {
    func openMainTestWindow() -> XCUIElement {
        activate()
        let window = windows.firstMatch
        if !window.exists {
            typeKey("n", modifierFlags: .command)
        }
        return window
    }

    func collapsePostsComposer() {
        let heading = descendants(matching: .any)["latest-own-heading"].firstMatch
        XCTAssertTrue(heading.waitForExistence(timeout: 10), "Missing the latest post heading")
        heading.click()
    }
}

final class PostAudioUITests: XCTestCase {
    private func launchComposer() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHSection", "posts",
                               "-SHAppearance", "light", "-SHTestVoice", "-SHTestTranscriber",
                               "-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        let window = app.openMainTestWindow()
        XCTAssertTrue(window.waitForExistence(timeout: 20), "Missing the app window")
        return app
    }

    func testAudioDraftAndFeedPlayback() {
        let app = launchComposer()

        let record = app.buttons["post-record-audio"]
        XCTAssertTrue(record.waitForExistence(timeout: 10))
        record.click()
        let stop = app.buttons["post-audio-done"]
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["voice-timer"].waitForExistence(timeout: 5))
        snapshot(app, "mac-light-post-audio-recorder")
        stop.click()

        let remove = app.buttons["post-remove-audio"]
        XCTAssertTrue(remove.waitForExistence(timeout: 10))
        XCTAssertEqual(postInput(app).value as? String, "Bring the drill to the workshop on Saturday.")
        XCTAssertFalse(app.buttons["post-include-audio"].exists)
        XCTAssertFalse(app.descendants(matching: .any)["post-audio-transcript"].exists)
        snapshot(app, "mac-light-post-audio-draft-inline")
        app.buttons["share-post"].click()
        let play = app.buttons["post-audio-play"]
        XCTAssertTrue(play.waitForExistence(timeout: 10))
        play.click()
        let playing = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Pause audio clip"), object: play)
        XCTAssertEqual(XCTWaiter.wait(for: [playing], timeout: 5), .completed)
        snapshot(app, "mac-light-post-audio-playback")
    }

    func testRemoveClipKeepsEditableText() {
        let app = launchComposer()

        app.collapsePostsComposer()
        let add = app.buttons["add-fab"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        let field = postInput(app)
        field.click()
        field.typeText("Notes from the garden.")
        app.buttons["post-record-audio"].click()
        XCTAssertTrue(app.staticTexts["voice-timer"].waitForExistence(timeout: 5))
        app.buttons["post-audio-done"].click()
        let remove = app.buttons["post-remove-audio"]
        XCTAssertTrue(remove.waitForExistence(timeout: 10))
        let expected = "Notes from the garden.\n\nBring the drill to the workshop on Saturday."
        XCTAssertEqual(postInput(app).value as? String, expected)
        for id in ["add-fab", "open-filter", "toggle-map", "toggle-grid"] {
            XCTAssertFalse(app.buttons[id].exists)
        }

        remove.click()
        XCTAssertTrue(remove.waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["post-audio-play"].exists)
        XCTAssertEqual(postInput(app).value as? String, expected)
        snapshot(app, "mac-light-post-audio-draft-removed")
        app.collapsePostsComposer()
        XCTAssertTrue(add.waitForExistence(timeout: 5))
    }

    private func postInput(_ app: XCUIApplication) -> XCUIElement {
        let input = app.textViews["post-text-input"].firstMatch
        let singleLine = app.textFields["post-text-input"].firstMatch
        let available = NSPredicate { _, _ in input.exists || singleLine.exists }
        let ready = XCTNSPredicateExpectation(predicate: available, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [ready], timeout: 10), .completed)
        return input.exists ? input : singleLine
    }

    private func snapshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
