// "Share to SocialHub" (docs/specs/share-extension.md): the Share Extension's sheet, driven in the
// app with a synthetic share (`-SHShareFixture`), through each destination.
// Web counterpart: frontend/tests/flows/share-incoming.spec.ts.
import XCTest

final class ShareSheetUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ fixture: String, section: String = "chats", extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHSeed", "apple-reference",
                               "-SHSection", section, "-SHAppearance", "light", "-SHShareFixture", fixture] + extra
        app.launch()
        XCTAssertTrue(element(app, "share-sheet").waitForExistence(timeout: 15))
        return app
    }

    func testLinkToChatWithMessage() {
        let app = launch("link")
        defer { app.terminate() }
        XCTAssertTrue(app.staticTexts["share-sheet-title"].exists)
        XCTAssertTrue(element(app, "share-preview").label.contains("An article worth reading"))
        snapshot(app, "share-sheet-link-chat")
        let search = element(app, "share-search")
        activate(search)
        search.typeText("Christ")
        let row = app.buttons["share-chat-christopher"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        // No chat chosen yet: no message field or Send.
        XCTAssertFalse(app.buttons["share-send"].exists)
        activate(row)
        // Chosen: the message field, the microphone (empty message) and Send are pinned below the list.
        let message = element(app, "share-message")
        XCTAssertTrue(message.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["share-voice"].exists)
        activate(message)
        message.typeText("Thought of you")
        XCTAssertFalse(app.buttons["share-voice"].exists)
        snapshot(app, "share-sheet-chat-selected")
        activate(app.buttons["share-send"])
        XCTAssertTrue(element(app, "share-sheet").waitForNonExistence(timeout: 5))
        // The message, then the link as its own message with the card the sharing app's title made.
        let said = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Thought of you")).firstMatch
        XCTAssertTrue(said.waitForExistence(timeout: 10))
        let card = app.descendants(matching: .any).matching(identifier: "chat-link-card")
            .matching(NSPredicate(format: "label CONTAINS %@", "An article worth reading")).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10))
        snapshot(app, "share-chat-sent")
    }

    func testVoiceMessageFromTheShareSheet() {
        let app = launch("link", extra: ["-SHTestVoice"])
        defer { app.terminate() }
        let search = element(app, "share-search")
        activate(search)
        search.typeText("Christ")
        let row = app.buttons["share-chat-christopher"]
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        activate(row)
        let before = app.buttons.matching(identifier: "voice-play").count
        activate(app.buttons["share-voice"])
        let recording = element(app, "share-voice-recording")
        XCTAssertTrue(recording.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["share-voice-cancel"].exists)
        // XCTest can take longer than a second to read the timer. Accept any duration beyond the
        // first second so the fixture has enough audio to send.
        let hasRecordedAudio = NSPredicate { object, _ in
            guard let timer = object as? XCUIElement, let value = timer.value as? String else { return false }
            let parts = value.split(separator: ":").compactMap { Int($0) }
            return parts.count == 2 && parts[0] * 60 + parts[1] >= 2
        }
        let ticking = expectation(for: hasRecordedAudio, evaluatedWith: recording)
        wait(for: [ticking], timeout: 10)
        snapshot(app, "share-sheet-voice-recording")
        activate(app.buttons["share-send"])
        XCTAssertTrue(element(app, "share-sheet").waitForNonExistence(timeout: 5))
        let sent = app.buttons.matching(identifier: "voice-play").element(boundBy: before)
        XCTAssertTrue(sent.waitForExistence(timeout: 20))
        snapshot(app, "share-chat-voice-sent")
    }

    func testSearchWithoutMatches() {
        let app = launch("text")
        defer { app.terminate() }
        // Text has no link: events can't be made from it.
        activate(app.buttons["share-dest-event"])
        XCTAssertTrue(element(app, "share-hint").label.contains("Events need a link"))
        XCTAssertFalse(app.buttons["share-continue"].isEnabled)
        activate(app.buttons["share-dest-chat"])
        let search = element(app, "share-search")
        activate(search)
        search.typeText("zzzz")
        XCTAssertTrue(element(app, "share-no-results").waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["share-send"].exists)
    }

    func testPhotoToNewPost() {
        let app = launch("photo", section: "posts")
        defer { app.terminate() }
        activate(app.buttons["share-dest-post"])
        snapshot(app, "share-sheet-post")
        activate(app.buttons["share-continue"])
        XCTAssertTrue(element(app, "post-create-sheet").waitForExistence(timeout: 10))
        XCTAssertTrue(element(app, "post-text-input").waitForExistence(timeout: 5))
        // The shared photo is attached; the field's accessibility value is not its text, so the
        // prefilled caption is checked in the feed after posting.
        XCTAssertTrue(element(app, "post-media-preview").waitForExistence(timeout: 5))
        snapshot(app, "share-post-composer")
        app.buttons["share-post"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Shared photo'"))
            .firstMatch.waitForExistence(timeout: 10))
    }

    func testEventLinkOpensPrefilledEvent() {
        let app = launch("event", section: "events")
        defer { app.terminate() }
        // An event platform's link: the event choice comes first.
        XCTAssertTrue(element(app, "share-event-page").exists)
        XCTAssertTrue(app.buttons["share-dest-event"].isSelected)
        snapshot(app, "share-sheet-event")
        activate(app.buttons["share-continue"])
        XCTAssertTrue(element(app, "event-composer").waitForExistence(timeout: 10))
        let title = app.textFields["event-title"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        XCTAssertEqual(title.value as? String, "Sample meetup")
        let lookup = element(app, "event-share-lookup")
        XCTAssertTrue(lookup.waitForExistence(timeout: 5))
        // The sample page is read "on this device" (UI tests never use the network).
        let done = expectation(for: NSPredicate(format: "label CONTAINS %@", "read on this device"), evaluatedWith: lookup)
        wait(for: [done], timeout: 10)
        snapshot(app, "share-event-composer")
    }

    func testCloseLeavesTheApp() {
        let app = launch("file")
        defer { app.terminate() }
        XCTAssertTrue(element(app, "share-preview").label.contains("notes.txt"))
        activate(app.buttons["share-close"])
        XCTAssertTrue(element(app, "share-sheet").waitForNonExistence(timeout: 5))
    }

    // MARK: Helpers

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func activate(_ element: XCUIElement) {
        #if os(macOS)
        element.click()
        #else
        element.tap()
        #endif
    }

    private func snapshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
