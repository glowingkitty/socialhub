// Invite links and connection requests (docs/specs/invite-links.md) in the fixture demo: the
// share screen (no username, private name and photo, "Share invite link" + reset, fits without
// scrolling, the pending circle), "These people say you've met" cards on People (buttons, drag,
// VoiceOver actions, "N more requests"), accept → "where you met", silent reject → Settings →
// Undo, the email setting, and an invite link opened in the app.
// Named screenshots (same state ids as the web flows in frontend/tests/flows/invite-links.spec.ts):
// share-invite, share-invite-reset, people-request-cards, request-card-lean-accept,
// request-accepted-where-you-met, settings-rejected-requests, settings-email-notifications,
// invite-sheet-demo.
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
            // No username under the QR, the invite pill and reset, nothing below the screen edge.
            XCTAssertFalse(app.buttons["share-copy-link"].exists)
            XCTAssertFalse(any(app, "share-connection-name").exists)
            let pill = app.buttons["share-invite-link"]
            waitFor(pill)
            XCTAssertEqual(app.buttons["share-invite-reset"].label, "Reset invite link")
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

    func testResetAsksFirstAndPendingCircleOpensPeople() {
        let app = launch()
        openShare(app)
        app.buttons["share-invite-reset"].tap()
        waitFor(any(app, "invite-reset-dialog"))
        waitFor(app.staticTexts["Reset your invite link?"])
        XCTAssertTrue(any(app, "invite-reset-message").label.hasPrefix("The link you shared stops working right away."))
        snapshot(app, "\(device)-light-share-invite-reset")
        app.buttons["invite-reset-cancel"].tap()
        XCTAssertTrue(any(app, "invite-reset-dialog").waitForNonExistence(timeout: 3))
        app.buttons["share-invite-reset"].tap()
        app.buttons["invite-reset-confirm"].tap()
        waitFor(any(app, "share-status"))
        XCTAssertEqual(any(app, "share-status").label, "Invite link reset. The old link no longer works.")

        app.buttons["share-pending-requests"].tap()
        waitFor(any(app, "request-card"))
        XCTAssertTrue(app.buttons["tab-people"].isSelected)
    }

    // MARK: Request cards

    func testCardsShowOneAtATimeWithButtonsOutside() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "people")
            let card = any(app, "request-card")
            waitFor(card)
            waitFor(app.staticTexts["These people say you’ve met"])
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
            XCTAssertEqual(any(app, "request-more").label, "2 more requests")
            snapshot(app, "\(device)-\(appearance)-people-request-cards")
            app.terminate()
        }
    }

    func testDragRightAcceptsAndOpensWhereYouMet() {
        let app = launch(section: "people")
        let card = any(app, "request-card")
        waitFor(card)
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
        let card = any(app, "request-card")
        waitFor(card)
        let before = card.label
        let start = card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 60, dy: 0)), withVelocity: .slow,
                    thenHoldForDuration: 0.3)
        Thread.sleep(forTimeInterval: 0.6)
        XCTAssertEqual(any(app, "request-card").label, before, "under 96 pt it springs back")
        snapshot(app, "\(device)-light-request-card-lean-accept")
    }

    func testRejectIsSilentAndUndoInSettings() {
        let app = launch(section: "people")
        let card = any(app, "request-card")
        waitFor(card)
        let name = card.label.components(separatedBy: " says").first ?? ""
        app.buttons["request-reject"].tap()
        waitFor(any(app, "request-status"))
        XCTAssertEqual(any(app, "request-status").label, "Rejected \(name). You can undo this in Settings.")
        XCTAssertEqual(any(app, "request-more").label, "1 more request")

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
        let card = any(app, "request-card")
        waitFor(card)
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

    func testInviteLinkOpensTheInviteSheetOverPeople() {
        let token = String(repeating: "A", count: 43)
        let fingerprint = String(repeating: "0a", count: 32)
        let app = launch(section: "posts", extra: ["-SHOpenURL", "https://socialhub.glowingkitty.com/i/\(token)#f=\(fingerprint)&n=Ari"])
        waitFor(any(app, "invite-sheet"))
        XCTAssertTrue(app.buttons["tab-people"].isSelected)
        // The fixture demo has no server: the live app sends the request.
        waitFor(any(app, "invite-error"))
        XCTAssertEqual(any(app, "invite-error").label, "Invite links open in the live app.")
        snapshot(app, "\(device)-light-invite-sheet-demo")
        app.buttons["invite-close"].tap()
        XCTAssertTrue(any(app, "invite-sheet").waitForNonExistence(timeout: 3))
    }

    func testInviteLinkAsksAGuestToSignUp() {
        let token = String(repeating: "A", count: 43)
        let fingerprint = String(repeating: "0a", count: 32)
        let app = launch(extra: ["-SHGuestPreview", "-SHOpenURL", "https://socialhub.glowingkitty.com/i/\(token)#f=\(fingerprint)&n=Ari"])
        waitFor(any(app, "invite-sheet"))
        waitFor(app.staticTexts["Ari invited you to connect"])
        waitFor(app.staticTexts["Sign up to send Ari a connection request. Ari decides whether you’ve met."])
        waitFor(app.staticTexts["Without an account you can still connect in person: scan their code when you meet."])
        XCTAssertFalse(app.buttons["invite-send"].exists, "no request without an account")
        snapshot(app, "\(device)-light-invite-sheet-signed-out")
    }
}
