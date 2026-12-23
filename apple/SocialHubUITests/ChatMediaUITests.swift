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
        app.buttons["chat-add"].tap()
        waitFor(app.buttons["attach-file"])
        app.selectComposerAttachment("Photo Library", in: "chat-add", button: "attach-file")
        waitFor(app.descendants(matching: .any)["chat-media-composer"])
        waitFor(app.buttons["Preview attachment 3"])
        waitFor(app.staticTexts["Kept in the chat"])
        let field = app.descendants(matching: .any)["chat-media-caption"]
        field.tap()
        typeText(into: field, caption)
        waitFor(app.buttons["Send"])
        app.buttons["Send"].tap()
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
        // Up and down move through every photo and video of the chat (like the post viewer).
        app.swipeUp()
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
        // Two full sends through the system photo picker (light and dark) take longer than the
        // default 3 minutes on the hosted runner (Tier 1 run 51290066050 stopped it in the dark pass).
        executionTimeAllowance = 300 // the runner's maximum (.github/apple-ci-run.py)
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

    func testVisibleVideoPlaysMutedInTheChatBubble() {
        let app = launch(appearance: "light", section: "chats", extra: ["-SHTestChatMedia"])
        sendMedia(app, caption: "A short video from the walk.")
        let tile = app.buttons["chat-media-tile-2"]
        waitFor(tile)
        let playing = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Playing muted"), object: tile)
        XCTAssertEqual(XCTWaiter.wait(for: [playing], timeout: 8), .completed)
        snapshot(app, "\(device)-light-chat-video-inline")
        tile.tap()
        waitFor(app.buttons["chat-media-mute"])
    }

    func testChatVideoStartsMutedAndResetsBetweenItems() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats", extra: ["-SHTestChatMedia"])
            sendMedia(app, caption: "A short video from the walk.")
            app.buttons["chat-media-tile-2"].tap()
            let sound = app.buttons["chat-media-mute"]
            waitFor(sound)
            XCTAssertEqual(sound.label, "Unmute video")
            let playback = app.buttons["chat-media-play"]
            XCTAssertEqual(playback.label, "Pause video")
            snapshot(app, "\(device)-\(appearance)-chat-video-loop")
            playback.tap()
            waitFor(app.buttons["Play video"])
            playback.tap()
            sound.tap()
            XCTAssertEqual(sound.label, "Mute video")
            app.swipeDown()
            waitFor(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '2 of 3'")).firstMatch)
            app.swipeUp()
            waitFor(sound)
            XCTAssertEqual(sound.label, "Unmute video")
            app.terminate()
        }
    }

    func testComposerToolsAndRetentionScreenshot() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats", extra: ["-SHTestChatMedia"])
            app.buttons["chat-christopher"].tap()
            app.buttons["chat-add"].tap()
            app.selectComposerAttachment("Photo Library", in: "chat-add", button: "attach-file")
            waitFor(app.descendants(matching: .any)["chat-media-composer"])
            waitFor(app.buttons["Crop and rotate"])
            let caption = app.descendants(matching: .any)["chat-media-caption"]
            caption.tap()
            typeText(into: caption, "A colour study from my sketchbook.")
            waitFor(app.staticTexts["Kept in the chat"])
            snapshot(app, "\(device)-\(appearance)-chat-media-composer")
            app.buttons["Crop and rotate"].tap()
            waitFor(app.buttons["Done"])
            app.buttons["Done"].tap()
            app.buttons["Draw"].tap()
            waitFor(app.buttons["Shape correction"])
            snapshot(app, "\(device)-\(appearance)-chat-media-drawing")
            app.buttons["photo-editor-cancel"].tap()
            app.buttons["Media timer"].tap()
            snapshot(app, "\(device)-\(appearance)-chat-media-timer")
            app.buttons["View once"].tap()
            XCTAssertTrue(app.staticTexts["People can still take screenshots or screen recordings."].exists)
            app.buttons["Remove attachment 3"].tap()
            XCTAssertFalse(app.buttons["Preview attachment 3"].exists)
            app.terminate()
        }
    }

    func testMessageActionsReplyPinAndScreenshot() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats")
            app.buttons["chat-christopher"].tap()
            let action = app.descendants(matching: .any)["chat-message-row-m3"]
            // The incoming bubble is leading-aligned within a full-width message row.
            func openMessageActions() {
                waitFor(action)
                action.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
                    .withOffset(CGVector(dx: 32, dy: 0))
                    .press(forDuration: 0.6)
                waitFor(app.descendants(matching: .any)["chat-message-dialog"])
            }
            waitFor(action)
            let originalFrame = action.frame
            openMessageActions()
            XCTAssertEqual(action.frame, originalFrame)
            XCTAssertFalse(app.descendants(matching: .any)["chat-focused-message"].exists)
            for (id, label) in [("reply", "Reply"), ("copy", "Copy"), ("pin", "Pin"), ("forward", "Forward"),
                                ("delete", "Delete"), ("select-text", "Select text"), ("select", "Select messages")] {
                let button = app.buttons["message-action-\(id)"]
                waitFor(button)
                XCTAssertEqual(button.label, label)
            }
            snapshot(app, "\(device)-\(appearance)-chat-message-actions")
            app.buttons["message-action-reply"].tap()
            waitFor(app.buttons["chat-reply-preview"])
            snapshot(app, "\(device)-\(appearance)-chat-reply-draft")
            app.buttons["Dismiss reply"].tap()
            openMessageActions()
            app.buttons["message-action-pin"].tap()
            waitFor(app.buttons["chat-message-pin"])
            snapshot(app, "\(device)-\(appearance)-chat-message-pin")
            app.buttons["chat-message-pin"].tap()
            openMessageActions()
            app.buttons["message-action-forward"].tap()
            waitFor(app.textFields["Search chats"])
            snapshot(app, "\(device)-\(appearance)-chat-forward-picker")
            app.buttons["Close"].tap()
            openMessageActions()
            app.buttons["message-action-select"].tap()
            waitFor(app.descendants(matching: .any)["chat-message-selection"])
            let incomingCheck = action.buttons["chat-message-check"]
            let outgoingCheck = app.descendants(matching: .any)["chat-message-row-m2"].buttons["chat-message-check"]
            waitFor(incomingCheck)
            waitFor(outgoingCheck)
            XCTAssertTrue(incomingCheck.isSelected)
            XCTAssertFalse(outgoingCheck.isSelected)
            XCTAssertEqual(incomingCheck.frame.minX, outgoingCheck.frame.minX, accuracy: 1)
            outgoingCheck.tap()
            XCTAssertTrue(outgoingCheck.isSelected)
            snapshot(app, "\(device)-\(appearance)-chat-message-selection")
            app.buttons["Cancel"].tap()
            // "…" opens chat info (ChatInfoView); Clear chat there asks first.
            app.buttons["chat-info-open"].tap()
            waitFor(app.buttons["chat-info-clear"])
            app.buttons["chat-info-clear"].tap()
            waitFor(app.staticTexts["Clear this chat for everyone? Messages will be deleted on all devices of everyone in this chat."])
            snapshot(app, "\(device)-\(appearance)-chat-clear-confirmation")
            app.terminate()
        }
    }

    func testStandaloneLinkCardAndOptInPreviewControl() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats")
            waitFor(app.buttons["chat-makers"])
            app.buttons["chat-makers"].tap()
            let field = app.descendants(matching: .any)["message-field"].firstMatch
            waitFor(field)
            field.tap()
            typeText(into: field, "https://example.com/repair-guide")
            waitFor(app.buttons["add-link-preview"])
            snapshot(app, "\(device)-\(appearance)-chat-link-preview")
            app.buttons["send-message"].tap()
            let card = app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier == %@ AND label == %@", "chat-link-card", "example.com")).firstMatch
            waitFor(card)
            XCTAssertFalse(app.buttons["add-link-preview"].exists)
            app.terminate()
        }
    }

    /// iPhone, an open chat: no global top bar; scrolling the history keeps the chat header, the
    /// field and the tab bar in place (Marco, 29 Nov 2026: no scroll-hide in chats).
    func testOpenChatHasNoTopBarAndNothingHidesOnScroll() {
        let app = launch(section: "chats")
        // The global top bar's bottom edge on the chat list, measured on this device: a fixed 80 pt
        // assumed the older iPhone's safe area and failed on the 402 x 874 runner (84.7 pt, Tier 1
        // 51290066050) although the header was at the top. Web checks the same: header at the top.
        let menu = app.buttons["open-menu"]
        waitFor(menu)
        let topBarBottom = menu.frame.maxY
        app.buttons["chat-christopher"].tap()
        waitFor(app.buttons["breadcrumb"])
        guard app.windows.firstMatch.frame.width < 900 else { return } // iPad/Mac: side by side
        XCTAssertFalse(app.buttons["open-menu"].exists)
        let top = app.buttons["breadcrumb"].frame.minY
        XCTAssertLessThan(top, topBarBottom, "the chat header sits where the global top bar would be")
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
