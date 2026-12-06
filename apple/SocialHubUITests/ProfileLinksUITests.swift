// Profile links (docs/specs/profile-links.md, owner decision 6 Dec 2026) in the fixture demo: a
// link opens straight onto the person's profile (no modal, no sign-up wall; a small "Get
// SocialHub" hint for visitors without SocialHub), Message slides up the name sheet (name and
// terms, no account) and the chat opens with the SocialHub card at the top; a demo account with
// the link messages at once; the owner's side of such a chat has one action, "We've met in person"
// (it asks to confirm, then sends the normal met request and waits for them to confirm);
// Settings → Your profile link copies and resets.
// Named screenshots (same state ids as the web proof in frontend/tests/real/profile-links.spec.ts):
// guest-opens-link, name-sheet, guest-info-card, owner-met-button, settings-profile-link.
//
// Written but unrun (owner rule, 28 Nov 2026: Apple tests are not run on the Mac); listed in
// apple/README.md "Written but unrun". Never in the cloud or on the dev server.
//
// Web counterparts: frontend/tests/real/profile-links.spec.ts, frontend/tests/flows/invite-links.spec.ts
import XCTest

final class ProfileLinksUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private let code = String(repeating: "A", count: 43)

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// The demo's sample user Amina's profile link (the demo has no server: her id stands in).
    private var link: String { "https://socialhub.glowingkitty.com/u/amina#c=\(code)" }

    func testAGuestOpensTheLinkAndChatsWithoutAnAccount() {
        let app = launch(section: "posts", extra: ["-SHGuestPreview", "-SHOpenURL", link])
        // Straight onto the profile in People: no modal, no wall; a small hint.
        waitFor(app.buttons["profile-get-socialhub"])
        XCTAssertTrue(app.buttons["tab-people"].isSelected)
        XCTAssertFalse(any(app, "invite-sheet").exists)
        XCTAssertFalse(app.staticTexts["Sign up to send Amina a connection request. Amina decides whether you’ve met."].exists)
        snapshot(app, "\(device)-light-guest-opens-link")

        // Message: the name sheet slides up (name and terms, no account).
        app.buttons["Message Amina"].tap()
        waitFor(any(app, "profile-link-sheet"))
        waitFor(app.staticTexts["Message Amina"])
        waitFor(app.staticTexts["End-to-end encrypted · No account needed"])
        // Start without a name or the terms: both are asked for.
        app.buttons["profile-link-start"].tap()
        waitFor(app.staticTexts["Accept the Terms of Use and the Privacy Policy to start the chat."])
        let name = app.textFields["profile-link-name"]
        name.tap()
        name.typeText("Anna")
        app.buttons["profile-link-consent"].tap()
        snapshot(app, "\(device)-light-name-sheet")
        app.buttons["profile-link-start"].tap()

        // The chat opens with the SocialHub card at the top.
        let card = any(app, "link-chat-guest-card")
        waitFor(card)
        XCTAssertTrue(any(app, "profile-link-sheet").waitForNonExistence(timeout: 3))
        waitFor(app.staticTexts["This is SocialHub"])
        waitFor(app.buttons["link-chat-sign-up"])
        snapshot(app, "\(device)-light-guest-info-card")
    }

    func testAnAccountWithTheLinkMessagesAtOnce() {
        let app = launch(section: "posts", extra: ["-SHOpenURL", link])
        let message = app.buttons["Message Amina"]
        waitFor(message)
        XCTAssertFalse(app.buttons["profile-get-socialhub"].exists, "accounts get no hint")
        message.tap()
        XCTAssertFalse(any(app, "profile-link-sheet").waitForExistence(timeout: 1), "no sheet for accounts")
        waitFor(any(app, "message-composer"))
        XCTAssertFalse(any(app, "link-chat-guest-card").exists, "accounts don't see the guest card")
    }

    func testAnUnknownLinkSaysWhy() {
        let app = launch(section: "posts", extra: ["-SHOpenURL", "https://socialhub.glowingkitty.com/u/nobody#c=\(code)"])
        waitFor(app.staticTexts["This link doesn’t work anymore. Ask them for their current profile link."])
    }

    func testTheOwnerSeesTwoActionsAndMetNeedsTheCode() {
        let app = launch(section: "chats", extra: ["-SHLinkChatReceived", "christopher"])
        let row = app.buttons["chat-christopher"]
        waitFor(row)
        row.tap()
        let top = any(app, "link-chat-top")
        waitFor(top)
        XCTAssertTrue(any(app, "link-chat-owner-text").label.hasSuffix("wrote via your profile link. You haven’t met in person."))
        snapshot(app, "\(device)-light-owner-met-button")

        // One action only: no "Share my private profile" (the private profile is for people you've met).
        XCTAssertFalse(app.buttons["link-chat-share"].exists)
        let met = app.buttons["link-chat-met"]
        XCTAssertEqual(met.label, "We’ve met in person")

        // "Not now" changes nothing.
        met.tap()
        waitFor(any(app, "link-chat-met-dialog"))
        XCTAssertTrue(any(app, "link-chat-met-body").label.hasPrefix("Only if you really have."))
        app.buttons["link-chat-met-close"].tap()
        XCTAssertTrue(any(app, "link-chat-met-dialog").waitForNonExistence(timeout: 3))
        XCTAssertTrue(met.isEnabled)

        // "Yes, we've met" sends the normal met request; the button then waits for them.
        met.tap()
        app.buttons["link-chat-met-confirm"].tap()
        let waiting = NSPredicate(format: "label BEGINSWITH %@", "Waiting for ")
        XCTAssertEqual(XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: waiting, object: met)], timeout: 5), .completed)
        XCTAssertFalse(met.isEnabled)
    }

    func testSettingsCopiesAndResetsTheLink() {
        let app = launch()
        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "privacy")
        let copy = app.buttons["profile-link-copy"]
        waitFor(copy)
        copy.tap()
        waitFor(app.staticTexts["Profile link copied."])
        app.buttons["profile-link-reset"].tap()
        waitFor(app.staticTexts["Reset your profile link?"])
        snapshot(app, "\(device)-light-settings-profile-link")
        app.buttons["Reset link"].firstMatch.tap()
        waitFor(app.staticTexts["Profile link reset. Links you shared before no longer work."])
    }
}
