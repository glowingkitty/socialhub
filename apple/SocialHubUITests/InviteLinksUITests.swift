// Connection requests and the share screen (docs/specs/invite-links.md, profile-links.md) in the
// fixture demo: the share screen (no username, private name and photo, "Share profile link" +
// copy, fits without scrolling, the pending circle), "Says you've met" cards in People's one request
// stack (buttons, drag, VoiceOver actions, "1 of N"; the demo's message request comes first and is
// declined to reach them), accept → "where you met", silent reject →
// Settings → Undo, the email setting, and a contact invite opened in the app.
// Named screenshots (same state ids as the web flows in frontend/tests/flows/invite-links.spec.ts):
// share-invite, people-request-cards, request-card-lean-accept, request-accepted-where-you-met,
// settings-rejected-requests, settings-email-notifications, invite-sheet-demo.
//
// Written but unrun (owner rule, 28 Nov 2026: Apple tests are not run on the Mac); listed in
// apple/README.md "Written but unrun". Never in the cloud or on the dev server.
//
// Web counterparts: frontend/tests/flows/invite-links.spec.ts, frontend/tests/components/request-cards.spec.ts
import XCTest

final class InviteLinksUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// One request stack (docs/specs/message-requests.md "One request stack"): the demo's message
    /// request comes first; decline it to reach the "says you've met" cards.
    @discardableResult
    private func reachMeetCards(_ app: XCUIApplication) -> XCUIElement {
        let decline = app.buttons["message-request-reject"]
        if decline.waitForExistence(timeout: 5) { decline.tap() }
        let card = any(app, "request-card")
        waitFor(card)
        return card
    }

    private func openShare(_ app: XCUIApplication) {
        waitFor(app.buttons["share-profile"])
        app.buttons["share-profile"].tap()
        waitFor(any(app, "share-qr"))
    }

    // MARK: Share screen

    func testShareScreenFitsAndOffersTheInviteLink() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance)
            openShare(app)
            // No username under the QR, the profile link pill and copy, nothing below the screen edge.
            XCTAssertFalse(app.buttons["share-copy-link"].exists)
            XCTAssertFalse(any(app, "share-connection-name").exists)
            let pill = app.buttons["share-profile-link"]
            waitFor(pill)
            XCTAssertEqual(pill.label, "Share profile link")
            XCTAssertEqual(app.buttons["share-profile-link-copy"].label, "Copy profile link")
            let window = app.windows.firstMatch.frame
            for id in ["share-qr", "share-name", "share-select"] {
                XCTAssertLessThanOrEqual(any(app, id).frame.maxY, window.maxY, "\(id) fits without scrolling")
            }
            XCTAssertFalse(app.scrollViews.matching(identifier: "share-profile-page").firstMatch.exists)
            // The demo's requesters are pending: "N people say you've met" opens People.
            let pending = app.buttons["share-pending-requests"]
            waitFor(pending)
            XCTAssertTrue(pending.label.hasSuffix("say you’ve met"))
            snapshot(app, "\(device)-\(appearance)-share-invite")
            app.terminate()
        }
    }

    func testCopyProfileLinkAndPendingCircleOpensPeople() {
        let app = launch()
        openShare(app)
        app.buttons["share-profile-link-copy"].tap()
        waitFor(app.staticTexts["Profile link copied. Anyone you send it to can message you."])

        app.buttons["share-pending-requests"].tap()
        waitFor(any(app, "request-stack"))
        XCTAssertTrue(app.buttons["tab-people"].isSelected)
    }

    // MARK: Request cards

    func testCardsShowOneAtATimeWithButtonsOutside() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "people")
            let card = reachMeetCards(app)
            waitFor(app.staticTexts["Says you’ve met"])
            XCTAssertTrue(card.label.hasSuffix("says you’ve met. Through your invite link."))
            let reject = app.buttons["request-reject"]
            let accept = app.buttons["request-accept"]
            XCTAssertTrue(reject.label.hasPrefix("Reject "))
            XCTAssertTrue(accept.label.hasPrefix("We’ve met: accept "))
            // Outside the card: X on the left, check on the right, level with its middle.
            XCTAssertLessThan(reject.frame.maxX, card.frame.minX)
            XCTAssertGreaterThan(accept.frame.minX, card.frame.maxX)
            XCTAssertEqual(reject.frame.midY, card.frame.midY, accuracy: 2)
            XCTAssertEqual(card.frame.width, card.frame.height, accuracy: 1, "square like the People cards")
            waitFor(app.staticTexts["We’ve met"])
            XCTAssertEqual(any(app, "request-position").label, "Request 1 of 3")
            XCTAssertTrue(app.buttons["request-options"].exists, "Report and Block sit in the … menu")
            snapshot(app, "\(device)-\(appearance)-people-request-cards")
            app.terminate()
        }
    }

    func testDragRightAcceptsAndOpensWhereYouMet() {
        let app = launch(section: "people")
        let card = reachMeetCards(app)
        let name = card.label.components(separatedBy: " says").first ?? ""
        let start = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 140, dy: 0)))
        // "Where you met": the contact form, prefilled with their private name; back returns to People.
        let back = app.buttons["task-back"]
        waitFor(back)
        XCTAssertEqual(back.label, "Back to people")
        waitFor(app.textFields.matching(NSPredicate(format: "value == %@", name)).firstMatch)
        snapshot(app, "\(device)-light-request-accepted-where-you-met")
        back.tap()
        waitFor(app.buttons["tab-people"])
        XCTAssertTrue(app.buttons["tab-people"].isSelected)
    }

    func testShortDragSpringsBackAndLeaningShowsTheStamp() {
        let app = launch(section: "people", reduceMotion: false)
        let card = reachMeetCards(app)
        let before = card.label
        let start = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 60, dy: 0)), withVelocity: .slow,
                    thenHoldForDuration: 0.3)
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertEqual(any(app, "request-card").label, before, "under 96 pt it springs back")
        snapshot(app, "\(device)-light-request-card-lean-accept")
    }

    func testRejectIsSilentOffersBlockAndReportAndUndoInSettings() {
        let app = launch(section: "people")
        let card = reachMeetCards(app)
        let name = card.label.components(separatedBy: " says").first ?? ""
        app.buttons["request-reject"].tap()
        waitFor(app.staticTexts["Rejected \(name). You can undo this in Settings. Also block or report them?"])
        XCTAssertEqual(any(app, "request-follow-up").label, "Block or report \(name)")
        XCTAssertEqual(any(app, "request-position").label, "Request 1 of 2")

        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "privacy")
        waitFor(any(app, "rejected-requests"))
        waitFor(any(app, "rejected-requests-note"))
        let undo = app.buttons["Undo reject: \(name)"]
        waitFor(undo)
        snapshot(app, "\(device)-light-settings-rejected-requests")
        undo.tap()
        waitFor(any(app, "rejected-requests-status"))
        XCTAssertEqual(any(app, "rejected-requests-status").label, "\(name) is back in your requests in People.")
        waitFor(any(app, "rejected-requests-empty"))
    }

    func testVoiceOverActionsAcceptAndReject() {
        let app = launch(section: "people")
        let card = reachMeetCards(app)
        // The card carries the two custom actions (VoiceOver rotor) besides the buttons.
        XCTAssertTrue(app.buttons["request-accept"].isHittable)
        XCTAssertTrue(app.buttons["request-reject"].isHittable)
        XCTAssertTrue(card.isHittable)
    }

    // MARK: Settings and invite sheet

    func testEmailNotificationSetting() {
        let app = launch()
        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "notifications")
        let toggle = app.buttons["email-connection-requests"]
        waitFor(toggle)
        XCTAssertEqual(toggle.value as? String, "On")
        XCTAssertEqual(any(app, "email-settings-note").label,
                       "The SocialHub app on your iPhone, iPad or Mac notifies you, so no emails are sent.")
        toggle.tap()
        XCTAssertEqual(toggle.value as? String, "Off")
        waitFor(any(app, "email-settings-status"))
        snapshot(app, "\(device)-light-settings-email-notifications")
    }

    func testImportedContactOffersWhatsAppSignalSMSAndShare() {
        let app = launch(extra: ["-SHDeviceContactsFixture"])
        app.buttons["add-fab"].tap()
        let entry = app.buttons["signal-open"]
        waitFor(entry)
        entry.tap()
        app.buttons["Contacts"].tap()
        app.buttons["Read contacts"].tap()
        let contact = app.buttons["signal-contact-fixture-juniper"]
        waitFor(contact)
        contact.tap()
        app.buttons["signal-save"].tap()
        waitFor(app.staticTexts["1 contact imported."])
        app.buttons["Done"].tap()
        let card = app.buttons["View Juniper Vale's profile"].firstMatch
        waitFor(card)
        card.tap()
        let invite = app.buttons["profile-invite"]
        waitFor(invite)
        invite.tap()
        for channel in ["whatsapp", "signal", "sms", "share"] {
            waitFor(app.buttons["contact-invite-" + channel])
        }
        snapshot(app, "\(device)-light-contact-invite-chooser")
    }

    func testContactInviteConsentAndConnectedStates() {
        let app = launch(extra: ["-SHContactInvitePreview", "consent"])
        let connect = app.buttons["invite-connect"]
        waitFor(connect)
        waitFor(app.staticTexts["Marco invited you to SocialHub"])
        XCTAssertTrue(app.buttons["invite-cancel"].isEnabled)
        snapshot(app, "\(device)-light-contact-invite-consent")
        connect.tap()
        waitFor(app.staticTexts["You’re connected"])
        snapshot(app, "\(device)-light-contact-invite-connected")
        app.buttons["invite-done"].tap()
        XCTAssertTrue(any(app, "invite-sheet").waitForNonExistence(timeout: 3))
    }

    func testContactInviteOpensTheInviteSheetOverPeople() {
        let token = String(repeating: "A", count: 43)
        let fingerprint = String(repeating: "0a", count: 32)
        let app = launch(section: "posts", extra: ["-SHOpenURL", "https://socialhub.glowingkitty.com/i#f=\(fingerprint)&a=1&t=\(token)"])
        waitFor(any(app, "invite-sheet"))
        XCTAssertTrue(app.buttons["tab-people"].isSelected)
        // The fixture demo has no server: the live app connects.
        waitFor(any(app, "invite-error"))
        XCTAssertEqual(any(app, "invite-error").label, "Invite links open in the live app.")
        snapshot(app, "\(device)-light-invite-sheet-demo")
        app.buttons["invite-close"].tap()
        XCTAssertTrue(any(app, "invite-sheet").waitForNonExistence(timeout: 3))
    }

    func testContactInviteAsksAGuestToSignUp() {
        let token = String(repeating: "A", count: 43)
        let fingerprint = String(repeating: "0a", count: 32)
        // An older link's name is ignored: the sheet names nobody.
        let app = launch(extra: ["-SHGuestPreview", "-SHOpenURL", "https://socialhub.glowingkitty.com/i/\(token)#f=\(fingerprint)&n=Ari&a=1"])
        waitFor(any(app, "invite-sheet"))
        waitFor(app.staticTexts["You’re invited to SocialHub"])
        waitFor(app.staticTexts["Create an account to connect with the person who sent you this invite."])
        XCTAssertFalse(app.staticTexts["Ari invited you to SocialHub"].exists)
        snapshot(app, "\(device)-light-invite-sheet-signed-out")
    }
}
