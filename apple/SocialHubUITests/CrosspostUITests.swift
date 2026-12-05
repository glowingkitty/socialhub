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
import XCTest

final class CrosspostUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func preview(_ variant: String, appearance: String = "light") -> XCUIApplication {
        let app = launch(appearance: appearance, section: "posts", extra: ["-SHComposerPreview", variant])
        waitFor(element(app, "post-composer"))
        return app
    }

    func testPickerShowsWhatEachPlatformWouldRefuse() {
        for appearance in ["light", "dark"] {
            let app = preview("crosspostPicker", appearance: appearance)
            waitFor(element(app, "crosspost-picker"))
            waitFor(element(app, "crosspost-problem-ch_bluesky"))
            XCTAssertTrue(element(app, "crosspost-problem-ch_bluesky").label.contains("Bluesky allows 300 characters"))
            XCTAssertTrue(element(app, "crosspost-problem-ch_instagram").label.contains("Instagram needs a photo or video."))
            XCTAssertFalse(element(app, "crosspost-problem-ch_mastodon").exists)
            // Only the channels that would accept it are counted.
            XCTAssertEqual(element(app, "post-crosspost").label, "Also post to: 1 Buffer channel")
            snapshot(app, "\(device)-\(appearance)-post-composer-crosspostPicker")
            if appearance == "light" {
                element(app, "crosspost-channel-ch_linkedin").tap()
                XCTAssertEqual(element(app, "post-crosspost").label, "Also post to: 2 Buffer channels")
                element(app, "crosspost-mode-queue").tap()
                element(app, "crosspost-done").tap()
                waitFor(element(app, "post-crosspost-summary"))
                XCTAssertEqual(element(app, "post-crosspost-summary").label,
                               "Also posting to Mastodon, LinkedIn via Buffer (queue). 2 channels will be skipped: see Also post to.")
            }
            app.terminate()
        }
    }

    func testPublicDraftShowsWhereItAlsoGoes() {
        let app = preview("crosspostPublic")
        element(app, "post-text-input").tap()
        waitFor(element(app, "post-crosspost-summary"))
        XCTAssertEqual(element(app, "post-crosspost-summary").label, "Also posting to Mastodon, Bluesky via Buffer.")
        XCTAssertEqual(element(app, "post-crosspost").label, "Also post to: 2 Buffer channels")
        snapshot(app, "\(device)-light-post-composer-crosspostPublic")
    }

    func testMetPostsCantBeCrossPosted() {
        let app = preview("crosspostPrivate")
        element(app, "post-text-input").tap()
        let button = element(app, "post-crosspost")
        waitFor(button)
        XCTAssertFalse(button.isEnabled)
        waitFor(element(app, "post-crosspost-reason"))
        XCTAssertEqual(element(app, "post-crosspost-reason").label,
                       "Also post to… is for public posts only: it would make this post public.")
        snapshot(app, "\(device)-light-post-composer-crosspostPrivate")
        // Switching to Everyone enables it with the account's default channels.
        element(app, "post-audience").tap()
        element(app, "audience-public").tap()
        XCTAssertTrue(button.isEnabled)
        XCTAssertEqual(button.label, "Also post to: 2 Buffer channels")
    }

    func testSettingsSaysBufferNeedsAnAccountInTheDemo() {
        let app = launch(section: "posts")
        app.buttons["open-menu"].tap()
        waitFor(element(app, "demo-menu"))
        openSettingsGroup(app, "connected")
        waitFor(element(app, "buffer-settings"))
        XCTAssertTrue(element(app, "buffer-unavailable").exists)
        snapshot(app, "\(device)-light-settings-connected-demo")
    }
}
