// Chat photos and videos (docs/specs/chat-media.md): attach (synthetic photos and a video made
// on the device with `-SHTestChatMedia`), send with a caption, the grid with three tiles and the
// video's duration, the full-screen viewer (position, swipe to the next, Save or share opens the
// share sheet), close; named screenshots chat-media-grid / chat-media-viewer in light and dark
// (compared with the web proof captures of the same flow).
//
// Web counterparts: frontend/tests/flows/chat-media.spec.ts, frontend/scripts/proof-steps/chat-media.mjs
// Written but unrun: Apple tests are not run on the Mac (owner rule, 28 Nov 2026); listed in
// apple/README.md "Written but unrun".
import XCTest

final class ChatMediaUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func sendMedia(_ app: XCUIApplication, caption: String) {
        let row = app.buttons["chat-christopher"]
        waitFor(row)
        row.tap()
        app.buttons["attach-file"].tap()
        waitFor(app.buttons["attach-media"])
        app.buttons["attach-media"].tap()
        waitFor(app.staticTexts["Attached: 3 photos and videos"])
        let field = app.descendants(matching: .any).matching(identifier: "message-field").firstMatch
        field.tap()
        typeText(into: field, caption)
        app.buttons["send-message"].tap()
        waitFor(app.descendants(matching: .any)["chat-media-grid"], timeout: 60)
    }

    func testSendThreeOpenViewerSwipeAndShare() {
        let app = launch(section: "chats", extra: ["-SHTestChatMedia"])
        sendMedia(app, caption: "From the canal")
        waitFor(app.buttons["chat-media-tile-0"], timeout: 60)
        XCTAssertTrue(app.buttons["chat-media-tile-2"].label.hasPrefix("Open video ("))
        waitFor(app.staticTexts["chat-media-duration"])
        waitFor(app.staticTexts["From the canal"])

        app.buttons["chat-media-tile-0"].tap()
        waitFor(app.descendants(matching: .any)["chat-media-viewer"])
        waitFor(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '1 of 3'")).firstMatch)
        app.swipeLeft()
        waitFor(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '2 of 3'")).firstMatch)
        app.buttons["chat-media-save"].tap()
        waitFor(app.buttons["chat-media-share"], timeout: 20)
        app.buttons["chat-media-share"].tap()
        // The system share sheet (Save Image, Save to Files …) appears; dismiss it.
        XCTAssertTrue(app.otherElements["ActivityListView"].waitForExistence(timeout: 10) || app.sheets.firstMatch.waitForExistence(timeout: 2))
        app.swipeDown()
        app.buttons["chat-media-close"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["chat-media-viewer"].waitForNonExistence(timeout: 5))
    }

    // Guests: GuestSocialUITests.testAttachButtonIsDisabledForGuests (the lock is checked before
    // the "Photos and videos" choice appears).

    /// Named screenshots for the web comparison.
    func testChatMediaScreenshots() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats", extra: ["-SHTestChatMedia"])
            sendMedia(app, caption: "From the canal")
            Thread.sleep(forTimeInterval: 1.5)
            snapshot(app, "\(device)-\(appearance)-chat-media-grid")
            app.buttons["chat-media-tile-0"].tap()
            waitFor(app.descendants(matching: .any)["chat-media-viewer"])
            Thread.sleep(forTimeInterval: 1.0)
            snapshot(app, "\(device)-\(appearance)-chat-media-viewer")
            app.terminate()
        }
    }
}
