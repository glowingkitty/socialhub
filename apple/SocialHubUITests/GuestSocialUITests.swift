// Guest (no account) profile and social flows in the fixture guest mode (-SHGuestPreview): the
// person glyph instead of any "Guest" text, the username and consent sheet that blocks the
// device identity until accepted and stores the current document versions, Terms and Privacy
// pages, the share panel with the connection QR (no invite link for guests), the request cards
// with the People badge, in-app banners, the locked attach button and signup username suggestions.
// Named screenshots match frontend/scripts/apple-reference.mjs: guest-profile-button,
// guest-consent-sheet, guest-own-profile, guest-share, guest-request-cards,
// guest-banner, legal-terms.
//
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
//
// Web counterparts: frontend/tests/components/guest-social.spec.ts,
// frontend/tests/unit/guest-identity.spec.ts, frontend/tests/real/guest-connect.spec.ts
import XCTest

final class GuestSocialUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func guest(_ appearance: String = "light", section: String? = nil, _ extra: [String] = []) -> XCUIApplication {
        launch(appearance: appearance, section: section, extra: ["-SHGuestPreview"] + extra)
    }

    private func text(_ app: XCUIApplication, _ value: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label == %@", value)).firstMatch
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func acceptConsent(_ app: XCUIApplication, name: String = "Mika") {
        let field = app.textFields["local-profile-name"]
        waitFor(field)
        typeText(into: field, name)
        // Minimum age 16 (7 Dec 2026): the checkbox confirms it, like the web's; no birth date.
        XCTAssertEqual(app.buttons["local-profile-consent"].label, "I’m 16 or older and accept the Terms of Use and the Privacy Policy")
        app.buttons["local-profile-consent"].tap()
        app.buttons["local-profile-continue"].tap()
    }

    func testProfileButtonShowsGlyphInsteadOfGuestText() {
        for appearance in ["light", "dark"] {
            let app = guest(appearance)
            let profile = app.buttons["my-profile"]
            waitFor(profile)
            XCTAssertEqual(profile.label, "Your profile")
            XCTAssertFalse(text(app, "Guest").exists)
            XCTAssertFalse(text(app, "GU").exists)
            XCTAssertEqual(profile.frame.width, 67, accuracy: 2)
            snapshot(app, "\(device)-\(appearance)-guest-profile-button")
            app.terminate()
        }
    }

    func testConsentSheetBlocksIdentityUntilAcceptedAndStoresVersions() throws {
        // Known iPad issue from before the guest work: the own profile / share panel does not open
        // in the iPad split layout (36 iPad UI tests fail at 03eaaa2, e.g. testOwnProfileOpensFromTopBarAvatar).
        // Remove this skip when that is fixed.
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPad own-profile/share navigation: known pre-existing failure")
        let app = guest()
        app.buttons["share-profile"].tap()
        waitFor(any(app, "local-profile-title"))
        XCTAssertEqual(any(app, "local-profile-title").label, "Your profile")
        XCTAssertTrue(any(app, "local-profile-note").label.contains("Add your name before you share your QR code."))
        // Guests enter only their name (30 Nov 2026): no username field.
        XCTAssertFalse(app.textFields["local-profile-username"].exists)
        XCTAssertEqual(app.textFields["local-profile-name"].placeholderValue, "e.g. Marco")
        snapshot(app, "\(device)-light-guest-consent-sheet")

        // "Not now": nothing is created and the share panel stays closed.
        app.buttons["local-profile-cancel"].tap()
        XCTAssertTrue(any(app, "local-profile-title").waitForNonExistence(timeout: 3))
        XCTAssertFalse(any(app, "share-profile-page").exists)

        // Validation: the name first, then the required consent.
        app.buttons["share-profile"].tap()
        app.buttons["local-profile-continue"].tap()
        XCTAssertEqual(any(app, "local-profile-name-help").label, "Add the name you introduce yourself with.")
        let field = app.textFields["local-profile-name"]
        typeText(into: field, "Mika K.")
        XCTAssertEqual(field.value as? String, "Mika K.", "typed as is, no username rules")
        app.buttons["local-profile-continue"].tap()
        waitFor(any(app, "local-profile-consent-error"))
        XCTAssertFalse(any(app, "share-profile-page").exists, "No identity or QR before consent")

        app.buttons["local-profile-consent"].tap()
        app.buttons["local-profile-continue"].tap()
        waitFor(any(app, "share-profile-page"))
        waitFor(text(app, "Scan this code to connect"))
        app.terminate()

        // The stored profile and current versions skip the sheet on the next launch.
        let again = guest("light", ["-SHKeepLocalProfile"])
        again.buttons["my-profile"].tap()
        waitFor(any(again, "own-profile"))
        XCTAssertFalse(any(again, "local-profile-title").exists)
        again.terminate()

        // An older accepted version asks again.
        let stale = guest("light", ["-SHStaleConsent"])
        stale.buttons["my-profile"].tap()
        waitFor(any(stale, "local-profile-title"))
        XCTAssertEqual(any(stale, "local-profile-title").label, "Updated terms")
        XCTAssertEqual(stale.textFields["local-profile-name"].value as? String, "Mika")
    }

    func testTermsAndPrivacyAreReachable() {
        let app = guest()
        app.buttons["my-profile"].tap()
        let terms = app.links["Terms of Use"].firstMatch
        waitFor(terms)
        terms.tap()
        waitFor(any(app, "legal-terms"))
        waitFor(app.buttons["Close Terms of Use"])
        snapshot(app, "\(device)-light-legal-terms")
        app.buttons["Close Terms of Use"].tap()
        XCTAssertTrue(any(app, "legal-terms").waitForNonExistence(timeout: 3))
        waitFor(any(app, "local-profile-title"), timeout: 3)
        app.buttons["local-profile-cancel"].tap()

        app.buttons["open-menu"].tap()
        tapMenuItem(app, "menu-legal-privacy")
        waitFor(any(app, "legal-privacy"))
        waitFor(text(app, "Privacy Policy"))
        app.buttons["Close Privacy Policy"].tap()

        // Accounts see the same links in the menu.
        app.terminate()
        let account = launch()
        account.buttons["open-menu"].tap()
        tapMenuItem(account, "menu-legal-terms")
        waitFor(any(account, "legal-terms"))
    }

    func testOwnProfileAndShareUseTheOriginalScreens() throws {
        // Known iPad issue from before the guest work: the own profile / share panel does not open
        // in the iPad split layout (36 iPad UI tests fail at 03eaaa2, e.g. testOwnProfileOpensFromTopBarAvatar).
        // Remove this skip when that is fixed.
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPad own-profile/share navigation: known pre-existing failure")
        for appearance in ["light", "dark"] {
            let app = guest(appearance, ["-SHLocalProfile", "Mika"])
            app.buttons["my-profile"].tap()
            waitFor(any(app, "own-profile"))
            XCTAssertEqual(any(app, "profile-name").label, "Mika")
            waitFor(app.buttons["profile-tab-Posts"])
            waitFor(any(app, "post-composer"))
            XCTAssertFalse(text(app, "Guest profile").exists)
            XCTAssertFalse(app.buttons["Share your QR"].exists)
            snapshot(app, "\(device)-\(appearance)-guest-own-profile")

            app.buttons["share-profile"].tap()
            waitFor(any(app, "share-profile-page"))
            waitFor(any(app, "share-qr"))
            XCTAssertEqual(any(app, "share-qr").label, "Your SocialHub connection QR code")
            waitFor(text(app, "Scan this code to connect"))
            // No username under the QR; guests have no profile link (accounts only).
            XCTAssertFalse(any(app, "share-connection-name").exists)
            waitFor(any(app, "share-portrait-glyph"))
            XCTAssertFalse(app.buttons["share-select"].exists)
            XCTAssertFalse(app.buttons["share-copy-link"].exists)
            XCTAssertFalse(app.buttons["share-profile-link"].exists)
            XCTAssertFalse(app.buttons["share-profile-link-copy"].exists)
            XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'share-channel-'")).firstMatch.exists)
            XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Verified profile'")).firstMatch.exists)
            snapshot(app, "\(device)-\(appearance)-guest-share")
            app.terminate()
        }

        // The name is edited in place in About me (guests have no username; no Edit profile
        // button since 5 Dec 2026): tapping the header name starts editing it there.
        let app = guest("light", ["-SHLocalProfile", "Mika"])
        app.buttons["my-profile"].tap()
        waitFor(any(app, "own-profile"))
        XCTAssertFalse(app.buttons["edit-profile"].exists)
        app.buttons["profile-name"].tap()
        let field = app.textFields["name-private-input"]
        waitFor(field)
        XCTAssertFalse(any(app, "name-public").exists, "guests have only the private name")
        let current = (field.value as? String) ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count + 2) + "Mika K.")
        app.buttons["name-private-save"].tap()
        waitFor(any(app, "name-private-saved"))
        XCTAssertEqual(app.buttons["profile-name"].label, "Mika K.")
    }

    /// The request cards replaced the slim row (docs/specs/invite-links.md): the fixture guest's
    /// `-SHGuestRequests` stand in for live incoming requests and drive the People badge.
    func testRequestCardsAndBadgeForIncomingRequests() {
        let app = guest("light", ["-SHGuestRequests"])
        let card = any(app, "request-card")
        waitFor(card)
        XCTAssertFalse(app.buttons["pending-requests-row"].exists)
        XCTAssertEqual(card.label, "river_jo says you’ve met. Sent you a request.")
        XCTAssertEqual(any(app, "request-position").label, "Request 1 of 3")
        XCTAssertEqual(app.buttons["tab-people"].value as? String, "3")
        XCTAssertTrue(app.buttons["tab-people"].label.contains("3 connection requests"))
        // Reject is silent: the next card, the Block/Report follow-up, and the badge goes down.
        app.buttons["request-reject"].tap()
        waitFor(app.staticTexts["Rejected river_jo. You can undo this in Settings. Also block or report them?"])
        XCTAssertEqual(any(app, "request-follow-up").label, "Block or report river_jo")
        XCTAssertEqual(any(app, "request-card").label, "mika_42 says you’ve met. Sent you a request.")
        XCTAssertEqual(app.buttons["tab-people"].value as? String, "2")
        snapshot(app, "\(device)-light-guest-request-cards")

        // Accounts in the demo see the demo's requesters instead, and no badge.
        app.terminate()
        let account = launch()
        waitFor(any(account, "request-stack"))
        XCTAssertEqual(account.buttons["tab-people"].value as? String ?? "", "")
    }

    func testBannersDismissSwipeAutoDismissAndOpen() {
        let app = guest("light", ["-SHGuestBanners", "request"])
        let open = app.buttons["banner-open-request-preview"]
        waitFor(open)
        XCTAssertEqual(open.label, "Connection request: river_jo says you’ve met. Tap to see the request in People. Open")
        snapshot(app, "\(device)-light-guest-banner")
        app.buttons["banner-dismiss-request-preview"].tap()
        XCTAssertTrue(open.waitForNonExistence(timeout: 3))
        app.terminate()

        // Leaves by itself after 5 s.
        let auto = guest("light", ["-SHGuestBanners", "message"])
        let message = auto.buttons["banner-open-message-preview"]
        waitFor(message)
        XCTAssertTrue(message.label.hasPrefix("New message: mika_42"))
        XCTAssertTrue(message.waitForNonExistence(timeout: 9))
        auto.terminate()

        let stack = guest("light", ["-SHGuestBanners", "stack"])
        let front = stack.buttons["banner-open-request-preview"]
        let next = stack.buttons["banner-open-message-preview"]
        let last = stack.buttons["banner-open-accepted-preview-sam"]
        waitFor(front)
        let count = any(stack, "in-app-banner-count")
        XCTAssertEqual(count.label, "3 notifications")
        XCTAssertFalse(next.exists)
        XCTAssertFalse(last.exists)
        snapshot(stack, "\(device)-light-guest-banner-stack")
        stack.buttons["banner-dismiss-request-preview"].tap()
        waitFor(next)
        XCTAssertEqual(count.label, "2 notifications")
        next.swipeUp()
        waitFor(last)
        XCTAssertFalse(count.exists)
        XCTAssertTrue(last.waitForNonExistence(timeout: 9))
        stack.terminate()

        // Tapping a request banner opens People with the request cards at the top.
        let tap = guest("light", section: "chats", ["-SHGuestBanners", "request", "-SHGuestRequests"])
        let banner = tap.buttons["banner-open-request-preview"]
        waitFor(banner)
        banner.tap()
        waitFor(tap.buttons["request-accept"])
        XCTAssertTrue(tap.buttons["tab-people"].isSelected)
    }

    /// Voice messages count as files (docs/specs/chat-files.md): the microphone shows the same hint.
    func testVoiceRecordingIsLockedForGuests() {
        let app = guest("light", section: "chats", ["-SHLocalProfile", "river_jo"])
        let row = app.buttons["chat-christopher"]
        waitFor(row)
        row.tap()
        let mic = app.buttons["voice-record"]
        waitFor(mic)
        mic.tap()
        XCTAssertFalse(app.buttons["voice-pause"].exists)
        waitFor(any(app, "attach-hint"))
        XCTAssertEqual(any(app, "attach-hint").label, "Create an account to send files")
    }

    func testAttachButtonIsDisabledForGuests() {
        let app = guest("light", section: "chats", ["-SHLocalProfile", "river_jo"])
        let row = app.buttons["chat-christopher"]
        waitFor(row)
        row.tap()
        app.buttons["chat-add"].tap()
        let attach = app.buttons["attach-file"]
        waitFor(attach)
        XCTAssertEqual(attach.value as? String, "Not available")
        attach.tap()
        waitFor(any(app, "attach-hint"))
        XCTAssertEqual(any(app, "attach-hint").label, "Create an account to send files")
        // A tooltip: gone after about 3 seconds (Marco, 30 Nov 2026).
        XCTAssertTrue(any(app, "attach-hint").waitForNonExistence(timeout: 5))
        app.terminate()

        // Accounts keep the file picker.
        let account = launch(section: "chats")
        account.buttons["chat-christopher"].tap()
        account.buttons["chat-add"].tap()
        let accountAttach = account.buttons["attach-file"]
        waitFor(accountAttach)
        XCTAssertEqual(accountAttach.label, "Attach a local file")
        XCTAssertNotEqual(accountAttach.value as? String, "Not available")
    }

    func testSignupUsernameIsChosenThereAndSuggestsFreeOnes() {
        let app = guest("light", ["-SHLocalProfile", "Lena"])
        app.buttons["guest-signup"].tap()
        let field = app.textFields["signup-username"]
        waitFor(field)
        // Guests have no username to carry over (30 Nov 2026): it is chosen here.
        XCTAssertEqual(field.value as? String ?? "", "")
        typeText(into: field, "lena")
        let status = any(app, "signup-username-status")
        XCTAssertTrue(status.waitForExistence(timeout: 3))
        let taken = NSPredicate(format: "label == %@", "lena is already taken.")
        expectation(for: taken, evaluatedWith: status)
        waitForExpectations(timeout: 3)
        let suggestion = app.buttons["signup-suggestion-lena_2"]
        waitFor(suggestion)
        XCTAssertLessThanOrEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'signup-suggestion-'")).count, 3)
        suggestion.tap()
        expectation(for: NSPredicate(format: "label == %@", "lena_2 is available."), evaluatedWith: status)
        waitForExpectations(timeout: 3)
    }

    /// Migration (30 Nov 2026): a guest stored before private names (username only) keeps the
    /// username as their name, with no sheet, until they edit it.
    func testUsernameOnlyGuestKeepsItAsTheName() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPad own-profile/share navigation: known pre-existing failure")
        let app = guest("light", ["-SHLegacyUsername", "mika_old"])
        app.buttons["my-profile"].tap()
        waitFor(any(app, "own-profile"))
        XCTAssertFalse(any(app, "local-profile-title").exists)
        XCTAssertEqual(any(app, "profile-name").label, "mika_old")
        snapshot(app, "\(device)-light-guest-legacy-name")
    }
}
