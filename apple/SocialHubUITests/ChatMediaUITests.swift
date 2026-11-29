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
        // Square tiles above the field (no file names), prepared right away.
        waitFor(app.descendants(matching: .any)["composer-tile-3"])
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Attached'")).firstMatch.exists)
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

    /// Marco, 29 Nov 2026: tiles instead of the file-name banner; × removes one; no hint line.
    func testComposerTilesRemoveAndNoHint() {
        let app = launch(section: "chats", extra: ["-SHTestChatMedia"])
        app.buttons["chat-christopher"].tap()
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Enter to send'")).firstMatch.exists)
        app.buttons["attach-file"].tap()
        waitFor(app.buttons["attach-media"])
        app.buttons["attach-media"].tap()
        waitFor(app.descendants(matching: .any)["composer-attachments"])
        waitFor(app.buttons["Remove video 3"], timeout: 60)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'end-to-end encrypted on this device'")).firstMatch.exists)
        app.buttons["Remove photo 2"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["composer-tile-3"].waitForNonExistence(timeout: 2))
        app.buttons["remove-media-1"].tap()
        app.buttons["remove-media-1"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["composer-attachments"].waitForNonExistence(timeout: 2))
        XCTAssertTrue(app.buttons["send-message"].waitForNonExistence(timeout: 1))
    }

    /// iPhone, an open chat: no global top bar; scrolling the history keeps the chat header, the
    /// field and the tab bar in place (Marco, 29 Nov 2026: no scroll-hide in chats).
    func testOpenChatHasNoTopBarAndNothingHidesOnScroll() {
        let app = launch(section: "chats")
        app.buttons["chat-christopher"].tap()
        waitFor(app.buttons["breadcrumb"])
        guard app.windows.firstMatch.frame.width < 900 else { return } // iPad/Mac: side by side
        XCTAssertFalse(app.buttons["open-menu"].exists)
        let top = app.buttons["breadcrumb"].frame.minY
        XCTAssertLessThan(top, 80)
        let field = app.descendants(matching: .any).matching(identifier: "message-field").firstMatch
        for i in 1...12 {
            field.tap()
            typeText(into: field, "History line \(i) long enough to need scrolling")
            app.buttons["send-message"].tap()
        }
        let chat = app.descendants(matching: .any)["chat-screen"]
        chat.swipeDown()
        chat.swipeDown()
        chat.swipeUp()
        chat.swipeDown()
        for wait in [0.3, 1.5] {
            Thread.sleep(forTimeInterval: wait)
            XCTAssertTrue(app.buttons["breadcrumb"].isHittable)
            XCTAssertEqual(app.buttons["breadcrumb"].frame.minY, top, accuracy: 1)
            XCTAssertTrue(field.isHittable)
            XCTAssertTrue(app.buttons["tab-people"].isHittable)
        }
    }

    /// Stickers in a group chat render as stickers (one-to-one: ChatsUITests).
    func testStickerInGroupChat() {
        let app = launch(section: "chats")
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chat-' AND label CONTAINS 'Friday Makers'")).firstMatch.tap()
        app.buttons["emoji-toggle"].tap()
        app.buttons["panel-tab-stickers"].tap()
        let sticker = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'sticker-hello-'")).firstMatch
        waitFor(sticker)
        sticker.tap()
        waitFor(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Sticker:'")).firstMatch)
    }

    /// Marco, 29 Nov 2026: chat photos behave like post photos; a pinch opens the viewer zoomed.
    func testPinchOnChatPhotoOpensZoomedViewer() {
        let app = launch(section: "chats", extra: ["-SHTestChatMedia"])
        sendMedia(app, caption: "Pinch me")
        let tile = app.buttons["chat-media-tile-0"]
        waitFor(tile, timeout: 60)
        tile.pinch(withScale: 2.2, velocity: 2)
        let viewer = app.descendants(matching: .any)["chat-media-viewer"]
        waitFor(viewer)
        let photo = viewer.descendants(matching: .any).matching(NSPredicate(format: "value BEGINSWITH 'Zoomed'")).firstMatch
        waitFor(photo)
        // Double tap back to fit, pinch below fit closes.
        photo.doubleTap()
        XCTAssertTrue(photo.waitForNonExistence(timeout: 2))
        viewer.pinch(withScale: 0.5, velocity: -2)
        XCTAssertTrue(viewer.waitForNonExistence(timeout: 3))
    }
}
