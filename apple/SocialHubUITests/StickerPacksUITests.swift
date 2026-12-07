// Sticker library UI tests (docs/specs/stickers.md): the sticker tab's pack bar (built-in packs,
// own packs, Manage sticker packs; Recently used after a pick), Manage packs (create, rename,
// reorder, delete with confirmation), the guest notice, and the Telegram import's errors (an
// invalid link; the fixture demo answers "Telegram import works in the live app."), sending an
// own sticker and a received one's Add this pack and Report sticker (`-SHStickerFixture`). Named
// screenshots chat-stickers / sticker-packs / sticker-packs-new / sticker-packs-import, the same
// state ids as frontend/scripts/apple-reference.mjs.
//
// Web counterparts: frontend/tests/flows/stickers*.spec.ts, frontend/scripts/apple-reference.mjs
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
import XCTest

final class StickerPacksUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func openStickerTab(_ app: XCUIApplication) {
        let row = app.buttons["chat-christopher"]
        waitFor(row)
        row.tap()
        waitFor(app.buttons["emoji-toggle"])
        app.buttons["emoji-toggle"].tap()
        waitFor(app.descendants(matching: .any).matching(identifier: "emoji-panel").firstMatch)
        app.buttons["panel-tab-stickers"].tap()
        waitFor(app.buttons["sticker-packs-manage"])
    }

    private func openManage(_ app: XCUIApplication) {
        app.buttons["sticker-packs-manage"].tap()
        waitFor(app.descendants(matching: .any).matching(identifier: "sticker-packs").firstMatch)
    }

    private func createPack(_ app: XCUIApplication, _ name: String) {
        app.buttons["sticker-new-pack"].tap()
        let field = app.textFields["sticker-pack-name"]
        waitFor(field)
        typeText(into: field, name)
        app.buttons["sticker-create-pack"].tap()
        waitFor(app.textFields["sticker-pack-rename-field"])
        XCTAssertEqual(app.staticTexts["sticker-packs-title"].label, name)
    }

    func testPickerTabsAndRecentlyUsed() {
        let app = launch(section: "chats")
        openStickerTab(app)
        snapshot(app, "\(device)-light-chat-stickers")
        XCTAssertFalse(app.buttons["sticker-pack-recent"].exists, "No Recently used tab before a pick")
        let sticker = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'sticker-hello-'")).firstMatch
        waitFor(sticker)
        sticker.tap()
        waitFor(app.buttons["sticker-pack-recent"])
        app.buttons["sticker-pack-recent"].tap()
        waitFor(app.staticTexts["Recently used"])
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'sticker-hello-'")).firstMatch.exists)
    }

    func testManageCreateRenameReorderDelete() {
        let app = launch(section: "chats")
        openStickerTab(app)
        openManage(app)
        waitFor(app.staticTexts["Your packs"])
        waitFor(app.descendants(matching: .any).matching(identifier: "sticker-packs-empty").firstMatch)
        snapshot(app, "\(device)-light-sticker-packs")

        app.buttons["sticker-new-pack"].tap()
        waitFor(app.textFields["sticker-pack-name"])
        waitFor(app.staticTexts["Add only stickers you have the right to use. Your packs stay private in your library: they aren’t published or shared with anyone, except the stickers you send in your chats."])
        snapshot(app, "\(device)-light-sticker-packs-new")
        app.buttons["sticker-packs-back"].tap()

        createPack(app, "First")
        waitFor(app.staticTexts["Photos, cut-outs, PNG, WebP or GIF. Each becomes a 512 px square sticker; transparency is kept."])
        // Rename (typing at the end of the current name).
        let rename = app.textFields["sticker-pack-rename-field"]
        typeText(into: rename, " pack")
        app.buttons["sticker-pack-rename"].tap()
        expectation(for: NSPredicate(format: "label == 'First pack'"), evaluatedWith: app.staticTexts["sticker-packs-title"])
        waitForExpectations(timeout: 5)

        app.buttons["sticker-packs-back"].tap()
        createPack(app, "Second")
        app.buttons["sticker-packs-back"].tap()

        // Reorder: Second moves above First pack.
        waitFor(app.buttons["sticker-pack-up-1"])
        XCTAssertFalse(app.buttons["sticker-pack-up-0"].isEnabled)
        app.buttons["sticker-pack-up-1"].tap()
        let firstRow = app.buttons["sticker-own-pack-0"]
        expectation(for: NSPredicate(format: "label BEGINSWITH 'Second'"), evaluatedWith: firstRow)
        waitForExpectations(timeout: 5)

        // The picker shows both own packs after the built-in ones.
        app.buttons["sticker-packs-close"].tap()
        XCTAssertTrue(app.buttons["sticker-packs-manage"].waitForExistence(timeout: 3))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "label IN {'Second', 'First pack'}")).count, 2)

        // Delete with confirmation; "Keep it" first.
        openManage(app)
        app.buttons["sticker-own-pack-0"].tap()
        app.buttons["sticker-delete-pack"].tap()
        waitFor(app.staticTexts["sticker-delete-question"])
        XCTAssertTrue(app.staticTexts["sticker-delete-question"].label.contains("Delete “Second” and its 0 stickers on all your devices?"))
        app.buttons["sticker-delete-keep"].tap()
        XCTAssertTrue(app.staticTexts["sticker-delete-question"].waitForNonExistence(timeout: 2))
        app.buttons["sticker-delete-pack"].tap()
        app.buttons["sticker-delete-confirm"].tap()
        waitFor(app.staticTexts["Your packs"])
        let rows = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'sticker-own-pack-'"))
        expectation(for: NSPredicate(format: "count == 1"), evaluatedWith: rows)
        waitForExpectations(timeout: 5)
    }

    func testTelegramImportErrors() {
        let app = launch(section: "chats")
        openStickerTab(app)
        openManage(app)
        app.buttons["sticker-import-telegram"].tap()
        let field = app.textFields["sticker-import-link"]
        waitFor(field)
        snapshot(app, "\(device)-light-sticker-packs-import")

        typeText(into: field, "https://t.me/somechannel")
        app.buttons["sticker-find-pack"].tap()
        let error = app.staticTexts["sticker-packs-error"]
        waitFor(error)
        XCTAssertEqual(error.label, "This Telegram link isn’t a sticker pack. Private chat, group or channel links can’t be imported.")

        app.buttons["sticker-packs-back"].tap()
        app.buttons["sticker-import-telegram"].tap()
        waitFor(app.textFields["sticker-import-link"])
        typeText(into: app.textFields["sticker-import-link"], "not a link!")
        app.buttons["sticker-find-pack"].tap()
        waitFor(error)
        XCTAssertEqual(error.label, "That isn’t a Telegram sticker link. Paste a link like t.me/addstickers/name, or just the name.")

        app.buttons["sticker-packs-back"].tap()
        app.buttons["sticker-import-telegram"].tap()
        typeText(into: app.textFields["sticker-import-link"], "t.me/addstickers/Cats")
        app.buttons["sticker-find-pack"].tap()
        waitFor(error)
        XCTAssertEqual(error.label, "Telegram import works in the live app.")
    }

    func testGuestsSeeTheNoticeAndBuiltInPacksOnly() {
        let app = launch(section: "chats", extra: ["-SHGuestPreview"])
        openStickerTab(app)
        openManage(app)
        waitFor(app.descendants(matching: .any).matching(identifier: "sticker-guest-notice").firstMatch)
        waitFor(app.staticTexts["Create an account to make your own sticker packs or import them from Telegram. As a guest you can send the built-in stickers."])
        XCTAssertFalse(app.buttons["sticker-new-pack"].exists)
        XCTAssertFalse(app.buttons["sticker-import-telegram"].exists)
        XCTAssertFalse(app.staticTexts["Your packs"].exists)
        waitFor(app.staticTexts["Built-in"])
        snapshot(app, "\(device)-light-sticker-packs-guest")
    }

    // MARK: Own stickers in chats (web stickers-chat.spec.ts)

    func testSendingAnOwnSticker() {
        let app = launch(section: "chats", extra: ["-SHStickerFixture"])
        openStickerTab(app)
        let tab = app.buttons["Test pack"]
        waitFor(tab)
        tab.tap()
        waitFor(app.staticTexts["Test pack"])
        let cell = app.buttons["own-sticker-0"]
        waitFor(cell)
        XCTAssertEqual(cell.label, "Send sticker: 🟣 from Test pack")
        cell.tap()
        let sent = app.descendants(matching: .any).matching(identifier: "message-own")
            .containing(NSPredicate(format: "label == 'Sticker: 🟣 from Test pack'")).firstMatch
        waitFor(sent)
        // My own sticker offers no Add this pack and no report.
        XCTAssertFalse(sent.buttons["sticker-more"].exists)
        // Recently used now holds it.
        waitFor(app.buttons["sticker-pack-recent"])
        snapshot(app, "\(device)-light-chat-sticker-own-sent")
    }

    func testReceivedStickerAddPackAndReport() {
        let app = launch(section: "chats", extra: ["-SHStickerFixture"])
        let row = app.buttons["chat-christopher"]
        waitFor(row)
        row.tap()
        let received = app.descendants(matching: .any).matching(identifier: "message")
            .containing(NSPredicate(format: "label == 'Sticker: 🟣 from Test pack'")).firstMatch
        waitFor(received)
        snapshot(app, "\(device)-light-chat-sticker-received")

        // Add this pack opens the Telegram import with the shared link.
        app.buttons["sticker-add-pack"].tap()
        let link = app.textFields["sticker-import-link"]
        waitFor(link)
        XCTAssertEqual(link.value as? String, "https://t.me/addstickers/TestPack")
        app.buttons["sticker-packs-close"].tap()
        XCTAssertTrue(link.waitForNonExistence(timeout: 3))

        // ⋯ menu > Report sticker: the message report dialog; afterwards "Reported", disabled.
        let more = app.buttons["sticker-more"]
        waitFor(more)
        XCTAssertEqual(more.label, "More for this sticker")
        more.tap()
        let item = app.buttons["Report sticker"]
        waitFor(item)
        item.tap()
        waitFor(app.descendants(matching: .any).matching(identifier: "report-dialog").firstMatch)
        waitFor(app.staticTexts["Report sticker"])
        // A message: the priority reasons, impersonation included (docs/specs/removal-requests.md).
        for reason in ["intimate_image", "sextortion", "fake_image", "impersonation", "child_safety"] {
            XCTAssertTrue(app.buttons["report-reason-\(reason)"].exists, reason)
        }
        app.buttons["report-reason-spam"].tap()
        app.buttons["report-send"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "report-dialog").firstMatch.waitForNonExistence(timeout: 5))
        more.tap()
        let done = app.buttons["Reported"]
        waitFor(done)
        XCTAssertFalse(done.isEnabled)
    }
}
