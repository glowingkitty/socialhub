// Guest (no account) profile and social flows in the fixture guest mode (-SHGuestPreview): the
// person glyph instead of any "Guest" text, the username and consent sheet that blocks the
// device identity until accepted and stores the current document versions, Terms and Privacy
// pages, the original share panel with the connection QR, the requests row with the People
// badge, in-app banners, the locked attach button and signup username suggestions.
// Named screenshots match frontend/scripts/apple-reference.mjs: guest-profile-button,
// guest-consent-sheet, guest-own-profile, guest-share, guest-requests-row,
// guest-requests-sheet, guest-banner, legal-terms.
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
            // A guest has no username: no handle under the QR (and none in it).
            XCTAssertEqual(any(app, "share-connection-name").label, "socialhub")
            waitFor(any(app, "share-portrait-glyph"))
            XCTAssertFalse(app.buttons["share-select"].exists)
            XCTAssertFalse(app.buttons["share-copy-link"].exists)
            XCTAssertFalse(app.buttons["share-meeting-request"].exists)
            XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'share-channel-'")).firstMatch.exists)
            XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Verified profile'")).firstMatch.exists)
            snapshot(app, "\(device)-\(appearance)-guest-share")
            app.terminate()
        }

        // Edit profile changes the private name (guests have no username).
        let app = guest("light", ["-SHLocalProfile", "Mika"])
        app.buttons["my-profile"].tap()
        waitFor(any(app, "own-profile"))
        app.buttons["edit-profile"].tap()
        waitFor(any(app, "rename-help"))
        XCTAssertEqual(any(app, "rename-help").label, "You choose a public username when you create an account.")
        let field = app.textFields["rename-name"]
        // Focus the field (wait for the keyboard), clear "Mika" and type the new name.
        waitFor(field)
        // Works with the software or a hardware keyboard: wait for the field's own focus.
        var focused = false
        for _ in 0..<5 where !focused {
            field.tap()
            Thread.sleep(forTimeInterval: 0.3)
            focused = (field.value(forKey: "hasKeyboardFocus") as? Bool) ?? false
        }
        XCTAssertTrue(focused, "the rename field did not take keyboard focus")
        let current = (field.value as? String) ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count + 2) + "Mika K.")
        app.buttons["rename-save"].tap()
        waitFor(any(app, "toast"))
        XCTAssertEqual(any(app, "profile-name").label, "Mika K.")
    }

    func testRequestsRowBadgeAndSheetKeepTheGridVisible() {
        let app = guest("light", ["-SHGuestRequests"])
        let row = app.buttons["pending-requests-row"]
        waitFor(row)
        XCTAssertEqual(row.label, "3 people want to connect")
        XCTAssertLessThanOrEqual(row.frame.height, 56)
        XCTAssertEqual(app.buttons["tab-people"].value as? String, "3")
        XCTAssertTrue(app.buttons["tab-people"].label.contains("3 connection requests"))
        // The first People card (the order follows the widening circles), right below the row.
        let card = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'person-'")).firstMatch
        waitFor(card)
        XCTAssertLessThan(row.frame.maxY, card.frame.minY)
        XCTAssertLessThan(card.frame.minY, app.windows.firstMatch.frame.height, "The grid stays on screen")
        snapshot(app, "\(device)-light-guest-requests-row")

        row.tap()
        waitFor(app.buttons["accept-r1"])
        app.buttons["accept-r1"].tap()
        waitFor(any(app, "pending-requests-status"))
        XCTAssertEqual(any(app, "pending-requests-status").label, "Connected with river_jo.")
        app.buttons["decline-r2"].tap()
        XCTAssertEqual(any(app, "pending-requests-status").label, "Declined mika_42.")
        snapshot(app, "\(device)-light-guest-requests-sheet")
        app.buttons["pending-requests-close"].tap()
        waitFor(row)
        XCTAssertEqual(row.label, "sam wants to connect")
        XCTAssertEqual(app.buttons["tab-people"].value as? String, "1")

        // Accounts and guests without requests have no row and no badge.
        app.terminate()
        let account = launch()
        waitFor(account.buttons["person-lena"])
        XCTAssertFalse(account.buttons["pending-requests-row"].exists)
        XCTAssertEqual(account.buttons["tab-people"].value as? String ?? "", "")
    }

    func testBannersDismissSwipeAutoDismissAndOpen() {
        let app = guest("light", ["-SHGuestBanners", "request"])
        let open = app.buttons["banner-open-request-preview"]
        waitFor(open)
        XCTAssertEqual(open.label, "Connection request: river_jo wants to connect. Tap to review the request. Open")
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

        // Swipe up dismisses; at most three show.
        let stack = guest("light", ["-SHGuestBanners", "stack"])
        waitFor(stack.buttons["banner-open-accepted-preview-sam"])
        XCTAssertEqual(stack.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'banner-open-'")).count, 3)
        stack.buttons["banner-open-request-preview"].swipeUp()
        XCTAssertTrue(stack.buttons["banner-open-request-preview"].waitForNonExistence(timeout: 3))
        stack.terminate()

        // Tapping a request banner opens the requests sheet on People.
        let tap = guest("light", section: "chats", ["-SHGuestBanners", "request", "-SHGuestRequests"])
        let banner = tap.buttons["banner-open-request-preview"]
        waitFor(banner)
        banner.tap()
        waitFor(tap.buttons["accept-r1"])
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
        XCTAssertFalse(app.buttons["voice-stop"].exists)
        waitFor(any(app, "attach-hint"))
        XCTAssertEqual(any(app, "attach-hint").label, "Create an account to send files")
    }

    func testAttachButtonIsDisabledForGuests() {
        let app = guest("light", section: "chats", ["-SHLocalProfile", "river_jo"])
        let row = app.buttons["chat-christopher"]
        waitFor(row)
        row.tap()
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
