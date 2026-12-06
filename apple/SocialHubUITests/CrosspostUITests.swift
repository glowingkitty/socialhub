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
        let app = launch(appearance: appearance, section: "posts", extra: ["-SHComposerPreview", variant])
        waitFor(element(app, "post-composer"))
        return app
    }

    func testPickerShowsWhatEachPlatformWouldRefuse() {
        for appearance in ["light", "dark"] {
            let app = preview("crosspostPicker", appearance: appearance)
            expect(app, "post-crosspost")
            var trace: [String] = ["preview: picker \(element(app, "crosspost-picker").waitForExistence(timeout: 3))"]
            if !element(app, "crosspost-picker").exists {
                let button = element(app, "post-crosspost")
                trace.append("button enabled \(button.isEnabled) hittable \(button.isHittable) frame \(button.frame)")
                button.tap()
                for step in 0..<12 {
                    trace.append("\(step * 250)ms picker \(element(app, "crosspost-picker").exists) summary \(element(app, "post-crosspost-summary").exists)")
                    Thread.sleep(forTimeInterval: 0.25)
                }
            }
            if !element(app, "crosspost-picker").exists {
                XCTFail("picker trace: " + trace.joined(separator: "; ") + "; composer: \(element(app, "post-composer").value ?? "-")")
            }
            expect(app, "crosspost-picker")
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
        expect(app, "post-crosspost-summary")
        XCTAssertEqual(element(app, "post-crosspost-summary").label, "Also posting to Mastodon, Bluesky via Buffer.")
        XCTAssertEqual(element(app, "post-crosspost").label, "Also post to: 2 Buffer channels")
        snapshot(app, "\(device)-light-post-composer-crosspostPublic")
    }

    func testMetPostsCantBeCrossPosted() {
        let app = preview("crosspostPrivate")
        expect(app, "post-crosspost")
        let button = element(app, "post-crosspost")
        XCTAssertFalse(button.isEnabled)
        expect(app, "post-crosspost-reason")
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
