import XCTest

final class PostAudioUITests: XCTestCase {
    func testAudioDraftAndFeedPlayback() {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHSection", "posts",
                               "-SHAppearance", "light", "-SHTestVoice", "-SHTestTranscriber"]
        app.launchWithWindow()

        let record = app.buttons["post-record-audio"]
        XCTAssertTrue(record.waitForExistence(timeout: 10))
        record.click()
        let stop = app.buttons["post-audio-done"]
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["voice-timer"].waitForExistence(timeout: 5))
        snapshot(app, "mac-light-post-audio-recorder")
        stop.click()

        let draft = app.descendants(matching: .any)["post-audio-transcript"].firstMatch
        XCTAssertTrue(draft.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["post-include-audio"].isSelected)
        snapshot(app, "mac-light-post-composer-audioClip")
        app.buttons["share-post"].click()
        let play = app.buttons["post-audio-play"]
        XCTAssertTrue(play.waitForExistence(timeout: 10))
        play.click()
        let playing = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Pause audio clip"), object: play)
        XCTAssertEqual(XCTWaiter.wait(for: [playing], timeout: 5), .completed)
        snapshot(app, "mac-light-post-audio-playback")
    }

    private func snapshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
