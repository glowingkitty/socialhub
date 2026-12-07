// Live guest flows against the real API (live mode: no `-SHFixtures`): the consent sheet before
// any device identity, the own profile with the chosen username, the server-signed connection QR
// that rotates, and the Terms and Privacy pages. Each run registers one new non-attested guest
// device on the configured server, so the class only runs when the test runner's environment
// has SH_LIVE_UI_TESTS=1 (xcodebuild: `TEST_RUNNER_SH_LIVE_UI_TESTS=1`). The journal stays in a
// temporary folder and the key in memory (`-SHUITest`), never this device's real identity.
//
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
//
// Web counterparts: frontend/tests/real/guest-connect.spec.ts
import XCTest

final class LiveGuestUITests: SocialHubUITestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipUnless(ProcessInfo.processInfo.environment["SH_LIVE_UI_TESTS"] == "1",
                          "Live API UI tests are off (set SH_LIVE_UI_TESTS=1 for the test runner).")
    }

    private func liveApp(section: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHReduceMotion", "-SHSeed", Self.seed, "-SHAppearance", "light"]
        if let section { app.launchArguments += ["-SHSection", section] }
        app.launchEnvironment["SH_LIVE_UI_TESTS"] = "1"
        // Accounts this run creates are test accounts: hidden, erased a day later (docs/specs/test-accounts.md).
        // The server's test-account secret (xcodebuild: TEST_RUNNER_SOCIALHUB_TEST_ACCOUNT_SECRET); `1` on development servers.
        app.launchEnvironment["SOCIALHUB_TEST_ACCOUNT"] = ProcessInfo.processInfo.environment["SOCIALHUB_TEST_ACCOUNT_SECRET"] ?? "1"
        app.launch()
        return app
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// A fresh private name per run (guests enter only their name since 30 Nov 2026).
    private var username: String { "Live UI " + String(UUID().uuidString.lowercased().filter(\.isLetter).prefix(8)) }

    private func acceptConsent(_ app: XCUIApplication, name: String) {
        let field = app.textFields["local-profile-name"]
        waitFor(field)
        typeText(into: field, name)
        app.buttons["local-profile-consent"].tap()
        app.buttons["local-profile-continue"].tap()
    }

    func testConsentThenOwnProfileShowsTheName() {
        let app = liveApp()
        let name = username
        app.buttons["my-profile"].tap()
        waitFor(any(app, "local-profile-title"))
        XCTAssertEqual(any(app, "local-profile-title").label, "Your profile")
        acceptConsent(app, name: name)
        waitFor(any(app, "own-profile"), timeout: 20)
        XCTAssertEqual(any(app, "profile-name").label, name)
        snapshot(app, "\(device)-light-live-guest-own-profile")
    }

    /// docs/specs/generated-avatars.md (web tests/real/profile-images.spec.ts): before the device
    /// identity the person glyph; afterwards the generated avatar of the guest's public key on the
    /// own profile and the share page, with the name as its label.
    func testAGuestWithoutAPhotoShowsItsGeneratedAvatar() {
        let app = liveApp()
        let name = username
        app.buttons["my-profile"].tap()
        acceptConsent(app, name: name)
        waitFor(any(app, "own-profile"), timeout: 20)
        waitFor(any(app, "profile-generated-avatar"))
        snapshot(app, "\(device)-light-live-guest-generated-avatar")
        app.buttons["share-profile"].tap()
        waitFor(any(app, "share-portrait-generated"))
        XCTAssertEqual(any(app, "share-portrait-generated").label, name)
        XCTAssertFalse(any(app, "share-portrait-glyph").exists)
        snapshot(app, "\(device)-light-live-guest-share-generated-avatar")
    }

    func testShareShowsTheLiveConnectionQRAndItRefreshes() {
        let app = liveApp()
        let name = username
        app.buttons["my-profile"].tap()
        acceptConsent(app, name: name)
        waitFor(any(app, "own-profile"), timeout: 20)
        app.buttons["share-profile"].tap()
        waitFor(any(app, "share-profile-page"))
        // The first code needs the device registered with the server (guest_connect).
        let qr = any(app, "share-qr")
        waitFor(qr, timeout: 30)
        XCTAssertEqual(qr.label, "Your SocialHub connection QR code")
        XCTAssertEqual(qr.value as? String, "Code 1")
        // No username under the QR (docs/specs/invite-links.md); a guest has no profile link.
        XCTAssertFalse(any(app, "share-connection-name").exists)
        XCTAssertFalse(app.buttons["share-profile-link"].exists)
        snapshot(app, "\(device)-light-live-guest-share")
        // The server-signed code rotates after `refresh_in_ms` (well under two minutes).
        let refreshed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Code 2"), object: qr)
        XCTAssertEqual(XCTWaiter().wait(for: [refreshed], timeout: 150), .completed, "the connection QR never refreshed")
    }

    /// Marco's bug (6 Dec 2026): a pasted Signal username link said "Couldn’t save. Try again."
    /// with a live account (the app stored a key the core refuses). Every Signal form and the other
    /// messengers save through the live core and server; a real mistake gets its own sentence.
    /// Web counterpart: frontend/tests/real/own-about.spec.ts "every messenger form saves".
    func testEveryMessengerFormSavesLive() {
        let app = liveApp()
        app.buttons["my-profile"].tap()
        acceptConsent(app, name: username)
        waitFor(any(app, "own-profile"), timeout: 20)
        let tab = app.buttons["profile-tab-About me"]
        waitFor(tab)
        tab.tap()
        waitFor(any(app, "own-shared-messengers"), timeout: 20)
        let hash = "Zq3n0wW1g8yVb7Hc2mKx5pLr9tUaE4sDjQf6Nh-_iYoBvTzCkGlXuSe1RdA0Ow2JrjWhp528GHd66K6gLGm5AhKSrzpZ3xS9g"
        let forms: [(String, String)] = [
            ("signal", "signal.me/#eu/\(hash)"), ("signal", "name.01"), ("signal", "+49 151 2345678"),
            ("whatsapp", "https://wa.me/4915123456789"), ("telegram", "https://t.me/forms_example"),
            ("instagram", "@forms.example"), ("bluesky", "@forms.bsky.social"),
            ("mastodon", "@forms@mastodon.social"), ("phone", "+49 30 1234567"),
            ("email", "forms@example.org"), ("other", "https://example.org/forms"),
        ]
        for (index, (field, value)) in forms.enumerated() {
            // A guest may change its profile 5 times a minute (server `profile_updates`): pause
            // after every 4 saves so the check is about the formats, not the limit.
            if index > 0 && index % 4 == 0 { Thread.sleep(forTimeInterval: 62) }
            let add = app.buttons["private-add"]
            waitFor(add, timeout: 20)
            add.tap()
            app.buttons["private-type-\(field)"].tap()
            typeText(into: app.textFields["private-input"], value)
            app.buttons["private-save"].tap()
            let status = any(app, "own-shared-status")
            let saved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label BEGINSWITH %@", "Saved."), object: status)
            XCTAssertEqual(XCTWaiter().wait(for: [saved], timeout: 30), .completed, "\(field) \(value): \(status.label)")
            XCTAssertFalse(any(app, "private-error").exists, "\(field) \(value)")
            if index == 0 { snapshot(app, "\(device)-light-live-signal-link-saved") }
        }
        // A real mistake: its own sentence, never "Couldn’t save. Try again."
        app.buttons["private-add"].tap()
        app.buttons["private-type-signal"].tap()
        typeText(into: app.textFields["private-input"], "robin")
        app.buttons["private-save"].tap()
        let error = any(app, "private-error")
        waitFor(error)
        XCTAssertTrue(error.label.contains("name.42"), error.label)
        snapshot(app, "\(device)-light-live-signal-mistake")
    }

    func testTermsAndPrivacyOpenFromTheConsentSheetAndTheMenu() {
        let app = liveApp()
        app.buttons["my-profile"].tap()
        let terms = app.links["Terms of Use"].firstMatch
        waitFor(terms)
        terms.tap()
        waitFor(any(app, "legal-terms"))
        app.buttons["Close Terms of Use"].tap()
        XCTAssertTrue(any(app, "legal-terms").waitForNonExistence(timeout: 3))
        app.buttons["local-profile-cancel"].tap()
        app.buttons["open-menu"].tap()
        tapMenuItem(app, "menu-legal-privacy")
        waitFor(any(app, "legal-privacy"))
        app.buttons["Close Privacy Policy"].tap()
    }

    func testGuestSeesTheIntroAndNoFixtureChats() {
        let app = liveApp(section: "chats")
        // Live chats only: the fixture conversations are not shown in live mode.
        XCTAssertFalse(app.buttons["chat-christopher"].waitForExistence(timeout: 3))
        app.terminate()
        let people = liveApp(section: "people")
        waitFor(people.buttons["guest-signup"])
    }

    /// docs/specs/chat-list.md (web tests/real/chat-list-cache.spec.ts): an online guest's Chats
    /// shows skeleton rows (`chats-loading`) until the first sync, never "No matching
    /// conversations." before it; once the server confirmed an empty list, the empty state.
    func testChatsNeverClaimEmptyBeforeTheFirstSync() {
        let app = liveApp()
        app.buttons["my-profile"].tap()
        waitFor(any(app, "local-profile-title"))
        acceptConsent(app, name: username)
        waitFor(any(app, "own-profile"), timeout: 20)
        app.terminate()

        let chats = liveApp(section: "chats")
        let loading = any(chats, "chats-loading")
        let empty = any(chats, "chats-empty")
        let deadline = Date().addingTimeInterval(30)
        var captured = false
        while Date() < deadline, !empty.exists {
            if loading.exists {
                XCTAssertFalse(empty.exists, "the empty state never shows next to the skeleton")
                if !captured { captured = true; snapshot(chats, "\(device)-light-live-chats-loading") }
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        }
        waitFor(empty, timeout: 30)
        XCTAssertFalse(loading.exists)
    }
}
