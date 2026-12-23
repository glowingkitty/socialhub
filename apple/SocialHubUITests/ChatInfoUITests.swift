// Chat info (owner, 5 Dec 2026): "…" in a one-to-one chat opens the full-screen chat info in
// place of the chat (picture and name, Clear chat, Block, tabs Media / Files / Voice messages /
// Links with empty states), Block shows a note and no call button in the chat and is undone in
// Settings → Privacy → Blocked people, profiles of signed-up users with a public
// profile get Share (link and QR code, never a key), and the chat's media viewer moves up and
// down through every photo and video and closes past the end or with a swipe to the right.
// Named screenshots chat-info / chat-info-block-confirm (frontend/scripts/apple-reference.mjs),
// plus chat-blocked, settings-blocked-people and profile-share.
//
// Web counterparts: frontend/tests/flows/chat-info.spec.ts
// Written but unrun: Apple tests are not run on the Mac (owner rule, 28 Nov 2026); listed in
// apple/README.md "Written but unrun".
import XCTest

final class ChatInfoUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func openChat(_ app: XCUIApplication, _ id: String) {
        let row = app.buttons["chat-\(id)"]
        waitFor(row)
        row.tap()
        waitFor(any(app, "chat-screen"))
    }

    private func openInfo(_ app: XCUIApplication) {
        let open = app.buttons["chat-info-open"]
        waitFor(open)
        XCTAssertEqual(open.label, "Chat info")
        open.tap()
        waitFor(any(app, "chat-info"))
    }

    func testInfoReplacesTheChatWithTabsAndEmptyStates() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats")
            openChat(app, "christopher")
            openInfo(app)
            // In place of the chat: no message log, no composer.
            XCTAssertFalse(any(app, "chat-messages").exists)
            XCTAssertFalse(any(app, "message-field").exists)
            XCTAssertTrue(app.buttons["chat-info-person"].label.hasPrefix("Open Christopher"))
            XCTAssertEqual(app.buttons["chat-info-clear"].label, "Clear chat")
            XCTAssertTrue(app.buttons["chat-info-block"].label.hasPrefix("Block "))
            for tab in ["media", "files", "voice", "links"] { waitFor(app.buttons["chat-info-tab-\(tab)"]) }
            XCTAssertTrue(app.buttons["chat-info-tab-voice"].label.hasPrefix("Voice messages"))
            snapshot(app, "\(device)-\(appearance)-chat-info")
            // Each tab has its empty state when nothing was shared.
            for (tab, empty) in [("files", "No files yet"), ("voice", "No voice messages yet"), ("links", "No links yet")] {
                let button = app.buttons["chat-info-tab-\(tab)"]
                button.tap()
                XCTAssertTrue(button.isSelected)
                if button.label == ["files": "Files", "voice": "Voice messages", "links": "Links"][tab] {
                    XCTAssertTrue(any(app, "chat-info-empty").label.contains(empty))
                }
            }
            app.buttons["chat-info-back"].tap()
            waitFor(any(app, "chat-messages"))
            waitFor(any(app, "message-field"))
            XCTAssertFalse(app.buttons["Chat options"].exists, "the old options popover is gone")
            app.terminate()
        }
    }

    func testClearChatAsksFirstClearsForEveryoneAndLeavesALine() {
        let app = launch(section: "chats")
        openChat(app, "christopher")
        openInfo(app)
        app.buttons["chat-info-clear"].tap()
        waitFor(app.staticTexts["Clear this chat for everyone? Messages will be deleted on all devices of everyone in this chat."])
        snapshot(app, "\(device)-light-chat-info-clear-confirmation")
        app.buttons["Clear for everyone"].tap()
        XCTAssertTrue(any(app, "chat-info").waitForNonExistence(timeout: 5))
        waitFor(any(app, "chat-messages"))
        // web chat-info.spec.ts: "You cleared the chat · <time>".
        waitFor(app.staticTexts["You cleared the chat"])
        snapshot(app, "\(device)-light-chat-cleared-line")
    }

    func testBlockFromInfoThenUnblockInSettings() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats")
            openChat(app, "lena")
            XCTAssertTrue(app.buttons["Call Lena"].exists)
            openInfo(app)
            let block = app.buttons["chat-info-block"]
            XCTAssertEqual(block.label, "Block Lena")
            block.tap()
            waitFor(app.staticTexts["Block Lena?"])
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'They won’t be told.'")).firstMatch.exists)
            snapshot(app, "\(device)-\(appearance)-chat-info-block-confirm")
            app.buttons["confirm-ok"].tap()
            waitFor(app.buttons["Unblock Lena"])

            app.buttons["chat-info-back"].tap()
            let note = any(app, "chat-blocked-text")
            waitFor(note)
            XCTAssertEqual(note.label, "You blocked Lena. You can’t message or call each other.")
            XCTAssertFalse(app.buttons["Call Lena"].exists, "no call button in a blocked chat")
            XCTAssertFalse(any(app, "message-field").exists, "no composer in a blocked chat")
            snapshot(app, "\(device)-\(appearance)-chat-blocked")

            app.buttons["open-menu"].tap()
            openSettingsGroup(app, "privacy")
            openSettingsSheet(app, "blocked-people-row")
            waitFor(any(app, "blocked-people"))
            let unblock = app.buttons["Unblock Lena"]
            waitFor(unblock)
            snapshot(app, "\(device)-\(appearance)-settings-blocked-people")
            unblock.tap()
            waitFor(any(app, "blocked-people-empty"))
            XCTAssertEqual(any(app, "blocked-people-empty").label, "No one is blocked.")
            XCTAssertTrue(any(app, "blocked-people-status").label.hasPrefix("Lena"))
            XCTAssertTrue(any(app, "blocked-people-status").label.hasSuffix("you can send a new “We’ve met”."))
            app.terminate()
        }
    }

    func testBlockedChatUnblocksFromTheNote() {
        let app = launch(section: "chats")
        openChat(app, "lena")
        openInfo(app)
        app.buttons["chat-info-block"].tap()
        app.buttons["confirm-ok"].tap()
        waitFor(app.buttons["Unblock Lena"])
        app.buttons["chat-info-back"].tap()
        app.buttons["chat-blocked-unblock"].tap()
        waitFor(any(app, "message-field"))
        waitFor(app.buttons["Call Lena"])
    }

    func testMediaAndLinksTabsAndTheViewerClosesLikeThePostViewer() {
        let app = launch(section: "chats", extra: ["-SHTestChatMedia"])
        openChat(app, "christopher")
        app.buttons["chat-add"].tap()
        waitFor(app.buttons["attach-file"])
        app.selectComposerAttachment("Photo Library", in: "chat-add", button: "attach-file")
        waitFor(any(app, "chat-media-composer"))
        waitFor(app.buttons["Preview attachment 3"])
        waitFor(app.buttons["Send"])
        app.buttons["Send"].tap()
        waitFor(any(app, "chat-media-grid"), timeout: 60)
        let field = any(app, "message-field")
        field.tap()
        typeText(into: field, "Look at https://example.org/menu and www.example.com/map.")
        app.buttons["send-message"].tap()

        openInfo(app)
        XCTAssertTrue(app.buttons["chat-info-tab-media"].label.hasPrefix("Media "), "the tab counts what was shared")
        let grid = any(app, "chat-info-grid")
        waitFor(grid)
        let photos = grid.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Photo from you'"))
        waitFor(photos.firstMatch)
        XCTAssertTrue(grid.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Video from you'")).firstMatch.exists)
        waitFor(any(app, "chat-info-duration"))
        snapshot(app, "\(device)-light-chat-info-media")

        app.buttons["chat-info-tab-links"].tap()
        let links = app.buttons.matching(identifier: "chat-info-link")
        waitFor(links.firstMatch)
        XCTAssertEqual(links.count, 2)
        XCTAssertEqual(links.element(boundBy: 0).value as? String, "https://example.org/menu")
        XCTAssertEqual(links.element(boundBy: 1).value as? String, "https://www.example.com/map")

        // A photo opens the chat's viewer; a swipe from left to right closes it.
        app.buttons["chat-info-tab-media"].tap()
        photos.firstMatch.tap()
        let viewer = any(app, "chat-media-viewer")
        waitFor(viewer)
        viewer.swipeRight()
        XCTAssertTrue(viewer.waitForNonExistence(timeout: 5))
    }

    func testViewerMovesUpAndDownAndClosesPastTheEnd() {
        let app = launch(section: "chats", extra: ["-SHTestChatMedia"])
        openChat(app, "christopher")
        app.buttons["chat-add"].tap()
        waitFor(app.buttons["attach-file"])
        app.selectComposerAttachment("Photo Library", in: "chat-add", button: "attach-file")
        waitFor(app.buttons["Preview attachment 3"])
        app.buttons["Send"].tap()
        waitFor(app.buttons["chat-media-tile-0"], timeout: 60)
        app.buttons["chat-media-tile-0"].tap()
        let viewer = any(app, "chat-media-viewer")
        waitFor(viewer)
        let position = { (text: String) in app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch }
        waitFor(position("1 of 3"))
        viewer.swipeUp()
        waitFor(position("2 of 3"))
        viewer.swipeUp()
        waitFor(position("3 of 3"))
        // Past the last item: the viewer closes.
        viewer.swipeUp()
        XCTAssertTrue(viewer.waitForNonExistence(timeout: 5))
    }

    func testProfileShareGivesThePublicLinkAndQRCode() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats")
            openChat(app, "lena")
            app.buttons["view-profile"].tap()
            let share = app.buttons["profile-share-open"]
            waitFor(share)
            // Share sits left of Message.
            let message = app.buttons["profile-message"]
            if message.exists { XCTAssertLessThan(share.frame.minX, message.frame.minX) }
            share.tap()
            waitFor(app.staticTexts["Share Lena’s profile"])
            let link = any(app, "profile-share-link")
            waitFor(link)
            let value = link.value as? String ?? ""
            // The shared share sheet shows the short link (`<host>/s/<code>`), without the scheme.
            XCTAssertNotNil(value.range(of: #"^[^/]+/s/[a-z0-9-]{3,15}$"#, options: .regularExpression), value)
            XCTAssertNil(value.range(of: #"#|k=|token|key"#, options: [.regularExpression, .caseInsensitive]), value)
            waitFor(app.buttons["profile-share-qr"])
            waitFor(app.buttons["profile-share-copy"])
            snapshot(app, "\(device)-\(appearance)-share-sheet-profile")
            app.buttons["profile-share-close"].tap()
            XCTAssertTrue(any(app, "profile-share").waitForNonExistence(timeout: 5))
            app.terminate()
        }
    }

    func testOwnProfileHasNoShare() {
        let app = launch(section: "profile")
        waitFor(any(app, "profile-tabs"))
        XCTAssertFalse(app.buttons["profile-share-open"].exists)
    }
}
