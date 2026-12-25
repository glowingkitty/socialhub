// Cross-posting through Buffer (docs/specs/crossposting.md) in the composer's bare-preview states
// (`-SHComposerPreview crosspostPicker|crosspostPublic|crosspostPrivate`, synthetic example.org
// channels; no core calls), and Settings → Connected accounts → Buffer in the fixture demo (which
// can't use Buffer and says why). Named screenshots match the web reference states
// post-composer-crosspost*. Key checks, limits and sending are tested in Rust against a mocked
// Buffer API (crates/socialhub-server/tests/crosspost.rs).
//
// Web counterparts: frontend/tests/components/crosspost.spec.ts,
// frontend/src/lib/components/PostComposer.preview.ts (crosspost*), BufferSettings.preview.ts (demo)
// These run on simulators only on Marco's Mac, never in the cloud or on the dev server.
import UIKit
import XCTest

final class CrosspostUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// Waits for an element; when it never comes, the failure carries the screen's accessibility
    /// tree so a Mac run shows what was there instead.
    private func expect(_ app: XCUIApplication, _ identifier: String, file: StaticString = #filePath, line: UInt = #line) {
        let found = element(app, identifier).waitForExistence(timeout: 10)
        if !found { XCTFail("Missing \(identifier). Screen:\n\(app.debugDescription.prefix(6000))", file: file, line: line) }
    }

    private func preview(_ variant: String, appearance: String = "light") -> XCUIApplication {
        let app = launch(appearance: appearance, section: "posts", extra: ["-SHComposerPreview", variant, "-SHTestCameraAvailable"])
        waitFor(element(app, "post-composer"))
        return app
    }


    func testOwnPostDetailsShowsAccountPlatformOpenAndUnfinishedDelivery() {
        let app = launch(section: "posts", extra: ["-SHPostsPreview", "ownCrossposts"], media: "full")
        let latest = app.buttons["latest-own-row"].firstMatch
        waitFor(latest)
        latest.tap()
        let details = app.buttons["post-audience-icon-crosspost-details-preview"]
        for _ in 0..<8 where !details.isHittable { app.swipeUp() }
        waitFor(details)
        details.tap()
        expect(app, "crosspost-status")
        waitFor(app.staticTexts["Only you see this"])
        for (service, account) in [("instagram", "@ada.makes"), ("mastodon", "@ada@example.social"), ("bluesky", "ada.example.org")] {
            waitFor(app.staticTexts[account])
            let open = app.buttons["crosspost-open-ch_\(service)"]
            waitFor(open)
            XCTAssertTrue(open.isEnabled)
            XCTAssertTrue(open.label.contains(account))
        }
        XCTAssertFalse(app.buttons["crosspost-open-ch_bluesky_queued"].exists)
        XCTAssertFalse(app.buttons["crosspost-open-ch_linkedin"].exists)
        waitFor(app.staticTexts["Failed: LinkedIn posts cannot exceed 3000 characters."])
        XCTAssertFalse(app.staticTexts["Sent to Buffer to post now"].exists)
        waitFor(app.staticTexts["Checking whether it was posted… Buffer took too long to answer."])
        XCTAssertFalse(app.buttons["crosspost-retry-ch_threads"].exists)
        snapshot(app, "\(device)-light-own-crosspost-details")
    }

    func testAudienceCanSelectAChannelFromTheSecondAccount() {
        let app = preview("crosspostMultiAccount")
        let studio = element(app, "crosspost-channel-ch_studio")
        expect(app, "crosspost-channel-ch_studio")
        XCTAssertTrue(studio.label.contains("Buffer key ending 3c2b"))
        XCTAssertEqual(element(app, "crosspost-channel-ch_mastodon").value as? String, "On")
        XCTAssertEqual(studio.value as? String, "Off")
        snapshot(app, "\(device)-light-buffer-multi-audience")
        studio.tap()
        XCTAssertEqual(studio.value as? String, "On")
    }

    func testSettingsShowsTwoBufferConnections() {
        let app = launch(section: "posts", extra: ["-SHBufferAccounts"])
        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "connected")
        expect(app, "buffer-add-account")
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "buffer-connected").count, 2)
        snapshot(app, "\(device)-light-buffer-multi-account")
    }

    func testManagedChannelsAppearInTheAudience() {
        let app = preview("crosspostDirect")
        let discord = element(app, "crosspost-channel-preview_discord")
        let telegram = element(app, "crosspost-channel-preview_telegram")
        waitFor(discord)
        snapshot(app, "\(device)-light-crosspost-direct-audience")
        discord.tap()
        telegram.tap()
        XCTAssertEqual(discord.value as? String, "On")
        XCTAssertEqual(telegram.value as? String, "On")
    }

    func testManagedChannelsRequireImmediateDelivery() {
        let app = preview("crosspostDirectQueue")
        expect(app, "crosspost-channel-preview_discord")
        XCTAssertFalse(element(app, "crosspost-channel-preview_discord").isEnabled)
        XCTAssertFalse(element(app, "crosspost-channel-preview_telegram").isEnabled)
    }

    func testManagedConnectionsAppearInSettings() {
        let app = launch(section: "posts", extra: ["-SHCrosspostDirect"])
        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "connected")
        expect(app, "crosspost-connect-discord")
        expect(app, "crosspost-connect-telegram")
        snapshot(app, "\(device)-light-crosspost-direct-settings")
        element(app, "crosspost-connect-telegram").tap()
        expect(app, "crosspost-telegram-channel")
        XCTAssertFalse(element(app, "buffer-connect").isEnabled)
    }

    func testPickerShowsWhatEachPlatformWouldRefuse() {
        let app = preview("crosspostPicker")
        expect(app, "crosspost-picker")
        expect(app, "post-crosspost-text-limit")
        XCTAssertTrue(element(app, "post-crosspost-text-limit").label.contains("Bluesky allows 300 characters"))
        let mastodon = element(app, "crosspost-channel-ch_mastodon")
        XCTAssertFalse(mastodon.isEnabled)
        XCTAssertEqual(mastodon.value as? String, "Off")
        expect(app, "post-crosspost-attachment")
        XCTAssertTrue(element(app, "post-crosspost-attachment").label.contains("Remove photo 5"))
        XCTAssertFalse(element(app, "crosspost-mode-queue").exists)
        snapshot(app, "\(device)-light-post-composer-crosspostPicker")
        element(app, "crosspost-done").tap()
        XCTAssertFalse(element(app, "share-post").isEnabled)
    }

    func testCompactComposerKeepsActionsAndAttachmentsInOneRow() {
        let app = preview("composerCompact")
        let attachmentRow = element(app, "post-attachment-row")
        let audience = element(app, "post-audience")
        let post = element(app, "share-post")
        expect(app, "post-attachment-row")
        XCTAssertTrue(post.isEnabled)
        for id in ["post-add-media", "post-camera", "post-location", "post-audience"] {
            let item = element(app, id)
            XCTAssertTrue(item.isHittable, "\(id) must fit without wrapping")
            XCTAssertEqual(item.frame.midY, post.frame.midY, accuracy: 3)
        }
        if device == "iphone" { XCTAssertLessThan(audience.frame.width, 51) }
        let thumbs = attachmentRow.descendants(matching: .any).matching(identifier: "post-media-open").allElementsBoundByIndex
        XCTAssertEqual(thumbs.count, 5)
        for thumb in thumbs { XCTAssertEqual(thumb.frame.midY, thumbs[0].frame.midY, accuracy: 3) }
        snapshot(app, "\(device)-light-post-composer-composerCompact")
        if device == "iphone" {
            attachmentRow.swipeLeft()
            XCTAssertTrue(thumbs.last?.isHittable == true)
        }
        audience.tap()
        expect(app, "composer-audience-sheet")
        XCTAssertEqual(element(app, "audience-met").label, "People I’ve met")
        expect(app, "crosspost-picker")
        expect(app, "post-crosspost-attachment")
        XCTAssertFalse(element(app, "crosspost-mode-now").exists)
        snapshot(app, "\(device)-light-post-composer-composerCompactSheet")
    }

    func testPublicDraftShowsWhereItAlsoGoes() {
        let app = preview("crosspostPublic")
        expect(app, "post-crosspost-summary")
        XCTAssertEqual(element(app, "post-crosspost-summary").label, "Also posting to Mastodon, Bluesky via Buffer.")
        snapshot(app, "\(device)-light-post-composer-crosspostPublic")
    }

    func testPrivateAudiencesHideBufferDestinations() {
        let app = preview("crosspostPrivate")
        XCTAssertFalse(element(app, "crosspost-picker").exists)
        snapshot(app, "\(device)-light-post-composer-crosspostPrivate")
        element(app, "post-audience").tap()
        XCTAssertFalse(element(app, "crosspost-picker").exists)
        element(app, "audience-public").tap()
        expect(app, "crosspost-picker")
        let bluesky = element(app, "crosspost-channel-ch_bluesky")
        bluesky.tap()
        XCTAssertEqual(bluesky.value as? String, "Off")
        element(app, "audience-close").tap()
        XCTAssertFalse(bluesky.exists)
        element(app, "post-audience").tap()
        element(app, "audience-public").tap()
        XCTAssertEqual(bluesky.value as? String, "Off")
    }

    func testPhotoLocationStartsSearchWithoutSelectingAPlace() {
        let app = preview("photoLocation")
        element(app, "post-location").tap()
        expect(app, "place-search")
        XCTAssertFalse(element(app, "post-location-remove").exists)
        snapshot(app, "\(device)-light-post-composer-photoLocation")
    }

    func testSettingsSaysBufferNeedsAnAccountInTheDemo() {
        let app = launch(section: "posts")
        app.buttons["open-menu"].tap()
        waitFor(element(app, "demo-menu"))
        openSettingsGroup(app, "connected")
        expect(app, "buffer-unavailable")
        snapshot(app, "\(device)-light-settings-connected-demo")
    }

    /// Owner bug (TestFlight): tapping the key field opened the keyboard and closed it at once. The
    /// field keeps focus while the keyboard takes space, typing works, and Paste fills a cleaned key.
    func testKeyFieldKeepsTheKeyboardAndPasteFillsTheKey() {
        let app = launch(section: "posts", extra: ["-SHBufferForm"])
        app.buttons["open-menu"].tap()
        waitFor(element(app, "demo-menu"))
        openSettingsGroup(app, "connected")
        let field = element(app, "buffer-key")
        expect(app, "buffer-key")
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5), "the keyboard opens")
        // Still there once it has taken its space (the menu no longer swaps its page).
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(app.keyboards.firstMatch.exists, "the keyboard stays open")
        XCTAssertEqual(field.value(forKey: "hasKeyboardFocus") as? Bool, true)
        field.typeText("buf_typed_key_1234")
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        snapshot(app, "\(device)-light-settings-buffer-key-typing")
        XCTAssertTrue(element(app, "buffer-connect").isEnabled)
        element(app, "buffer-connect").tap()
        expect(app, "buffer-status")
        XCTAssertEqual(element(app, "buffer-status").label, "Key format OK.")

        // Paste: copied with quotes and a line break, filled in cleaned in one tap.
        UIPasteboard.general.string = "  \"buf_synthetic_key_9b2c\"\n"
        let paste = element(app, "buffer-paste")
        expect(app, "buffer-paste")
        paste.tap()
        XCTAssertFalse(element(app, "buffer-error").waitForExistence(timeout: 2))
        element(app, "buffer-connect").tap()
        expect(app, "buffer-status")
        XCTAssertEqual(element(app, "buffer-status").label, "Key format OK.")
        // A sentence instead of a key is caught before anything is sent.
        UIPasteboard.general.string = "my key is buf_synthetic_key_9b2c"
        paste.tap()
        expect(app, "buffer-error")
        XCTAssertTrue(element(app, "buffer-error").label.contains("spaces or line breaks"))
        snapshot(app, "\(device)-light-settings-buffer-paste-wrong")
    }
}
