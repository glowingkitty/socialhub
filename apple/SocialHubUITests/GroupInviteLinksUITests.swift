// Group invite links (docs/specs/group-invite-links.md) in the fixture demo: "Invite via link" in
// group info (the link, its QR code, Copy and Share, how long it works and how many may join,
// Reset and Turn off with confirmation), and opening a link: the join sheet over the blurred chat
// with the name and terms for a guest without a profile, one tap when signed in, the joined line,
// and the waiting and expired states.
// Named screenshots (same state ids as frontend/scripts/apple-reference.mjs): group-invite-link,
// group-invite-link-off, group-join-guest, group-join-signed-in, group-join-waiting,
// group-join-expired, group-join-sheet.
//
// Written but unrun (owner rule, 28 Nov 2026: Apple tests are not run on the Mac); listed in
// apple/README.md "Written but unrun". Never in the cloud or on the dev server.
//
// Web counterparts: frontend/tests/flows/group-invite-links.spec.ts,
// frontend/tests/real/group-invite-links.spec.ts
import XCTest

final class GroupInviteLinksUITests: SocialHubUITestCase {
    private let link = "https://socialhub-ui-demo.vercel.app/g/Kq3v8TzR1nWm0YpXa5cHf7Ld2Sg9Bj4Ue6Ni1Oo3PrX#k=Zt5Gh8Jk2Lm4Nb6Vc1Xz3Qw7Er9Ty0Ui5Op8As2DfYZ"

    override func setUp() {
        continueAfterFailure = false
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func choose(_ app: XCUIApplication, _ row: String, _ option: String) {
        any(app, row).tap()
        let item = app.buttons[option].firstMatch
        waitFor(item)
        item.tap()
    }

    private func openLinkView(_ app: XCUIApplication) {
        waitFor(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Friday Makers")).firstMatch)
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Friday Makers")).firstMatch.tap()
        waitFor(app.buttons["group-info-open"])
        app.buttons["group-info-open"].tap()
        waitFor(app.buttons["group-invite-link"])
        app.buttons["group-invite-link"].tap()
        waitFor(any(app, "group-link-qr"))
    }

    func testAdminMakesLimitsResetsAndTurnsOffTheLink() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats")
            openLinkView(app)
            let url = any(app, "group-link-qr")
            waitFor(url)
            let link = { url.value as? String ?? "" }
            XCTAssertTrue(link().contains("/g/"), "the link names its token")
            XCTAssertTrue(link().contains("#k="), "the key is in the fragment")
            waitFor(any(app, "group-link-qr"))
            XCTAssertTrue(any(app, "group-link-meta").label.hasPrefix("Expires in"))
            snapshot(app, "\(device)-\(appearance)-group-invite-link")
            guard appearance == "light" else { app.terminate(); continue }

            choose(app, "group-link-max", "Up to 10")
            waitFor(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label ENDSWITH %@", "group-link-meta", "of 10")).firstMatch)
            choose(app, "group-link-expiry", "Never")
            waitFor(app.descendants(matching: .any).matching(NSPredicate(format: "identifier == %@ AND label BEGINSWITH %@", "group-link-meta", "Never expires")).firstMatch)

            let first = link()
            app.buttons["group-link-reset"].tap()
            waitFor(app.buttons["group-link-reset-confirm"])
            app.buttons["group-link-reset-confirm"].tap()
            waitFor(app.buttons["group-link-reset"])
            XCTAssertNotEqual(link(), first, "Reset makes a new link")

            app.buttons["group-link-copy"].tap()
            waitFor(app.staticTexts["Invite link copied"])

            app.buttons["group-link-revoke"].tap()
            waitFor(app.buttons["group-link-revoke-confirm"])
            app.buttons["group-link-revoke-confirm"].tap()
            waitFor(app.buttons["group-link-make"])
            snapshot(app, "\(device)-light-group-invite-link-off")
            app.terminate()
        }
    }

    /// Already a member with the group's settings open: the link just shows the chat.
    func testMemberOpeningTheLinkFromSettingsSeesTheChat() {
        let app = launch(section: "chats")
        openLinkView(app)
        let code = any(app, "group-link-qr")
        waitFor(code)
        guard let url = (code.value as? String).flatMap(URL.init(string:)) else { return XCTFail("the QR code carries the link") }
        app.open(url)
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: any(app, "group-info"))
        expectation(for: gone, evaluatedWith: any(app, "group-join-sheet"))
        waitForExpectations(timeout: 10)
        XCTAssertTrue(app.buttons["group-info-open"].isHittable, "the group chat is visible")
        snapshot(app, "\(device)-light-group-link-as-member")
    }

    func testMembersDontSeeInviteViaLink() {
        let app = launch(section: "chats", extra: ["-SHOpenURL", link])
        // Join the sample group (signed in: one tap), whose admin is someone else.
        waitFor(app.buttons["group-join-join"])
        app.buttons["group-join-join"].tap()
        waitFor(app.buttons["group-info-open"])
        app.buttons["group-info-open"].tap()
        waitFor(any(app, "group-info"))
        XCTAssertFalse(app.buttons["group-invite-link"].exists, "only admins invite via link")
    }

    func testSignedInJoinsWithOneTapAndSeesTheJoinedLine() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats", extra: ["-SHOpenURL", link])
            waitFor(any(app, "group-join-sheet"))
            waitFor(app.staticTexts["Climbing crew"])
            XCTAssertFalse(app.textFields["group-join-name"].exists, "signed in: no name or terms")
            snapshot(app, "\(device)-\(appearance)-group-join-sheet")
            if appearance == "light" {
                app.buttons["group-join-join"].tap()
                waitFor(app.buttons["group-info-open"])
                waitFor(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "You joined via invite link")).firstMatch)
                XCTAssertFalse(any(app, "group-join-sheet").exists)
            }
            app.terminate()
        }
    }

    func testGuestGivesANameAndAcceptsTheTermsInTheSheet() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats", extra: ["-SHGuestPreview", "-SHOpenURL", link])
            let field = app.textFields["group-join-name"]
            waitFor(field)
            snapshot(app, "\(device)-\(appearance)-group-join-guest")
            if appearance == "light" {
                // Join needs the name and the terms first.
                app.buttons["group-join-join"].tap()
                waitFor(app.staticTexts[ "Accept the Terms of Use and the Privacy Policy to join."])
                typeText(into: field, "Anna")
                app.buttons["group-join-consent"].tap()
                app.buttons["group-join-join"].tap()
                waitFor(app.buttons["group-info-open"])
                XCTAssertFalse(any(app, "group-join-sheet").exists)
            }
            app.terminate()
        }
    }

    func testNotNowClosesTheSheet() {
        let app = launch(section: "chats", extra: ["-SHOpenURL", link])
        waitFor(app.buttons["group-join-cancel"])
        app.buttons["group-join-cancel"].tap()
        XCTAssertFalse(any(app, "group-join-sheet").waitForExistence(timeout: 1))
    }

    func testWaitingAndExpiredStates() {
        for appearance in ["light", "dark"] {
            for (variant, state) in [("guest", "group-join-guest"), ("signedIn", "group-join-signed-in"),
                                     ("waiting", "group-join-waiting"), ("waitingRoom", "group-join-waiting-room"),
                                     ("full", "group-join-full"), ("expired", "group-join-expired")] {
                let app = launch(appearance: appearance, section: "chats", extra: ["-SHGroupJoinPreview", variant])
                waitFor(any(app, "group-join-panel"))
                switch variant {
                case "waiting":
                    waitFor(any(app, "group-join-waiting"))
                    XCTAssertTrue(any(app, "group-join-waiting").label.hasPrefix("Asked to join. Waiting for an admin"))
                case "waitingRoom":
                    waitFor(any(app, "group-join-waiting"))
                    XCTAssertTrue(any(app, "group-join-waiting").label.hasPrefix("Accepted. Group is full (20/20)"))
                case "full":
                    waitFor(any(app, "group-join-full"))
                    XCTAssertEqual(any(app, "group-join-full").label, "Group is full (20/20). Ask an admin to make room.")
                    XCTAssertFalse(app.buttons["group-join-join"].isEnabled)
                case "expired":
                    waitFor(any(app, "group-join-problem"))
                    XCTAssertEqual(any(app, "group-join-problem").label, "This invite link has expired. Ask an admin of the group for a new one.")
                default: waitFor(app.buttons["group-join-join"])
                }
                snapshot(app, "\(device)-\(appearance)-\(state)-preview")
                app.terminate()
            }
        }
    }

    // Marco's corrections, 5 Dec 2026: approval by default with Accept / Decline at the top of the
    // chat, or "Anyone with the link can join"; the 20-member cap (web group-invite-links.spec.ts).

    func testApprovalByDefaultThenOpenJoining() {
        let app = launch(section: "chats")
        openLinkView(app)
        XCTAssertEqual(any(app, "group-link-approval").value as? String, "Approve each person who joins", "the default")
        app.buttons["group-info-close"].tap()
        // The demo sends one request a moment after the link is made.
        let accept = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "group-join-accept-")).firstMatch
        waitFor(accept, timeout: 10)
        waitFor(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "wants to join via invite link")).firstMatch)
        snapshot(app, "\(device)-light-group-join-request")
        accept.tap()
        waitFor(app.descendants(matching: .any).matching(NSPredicate(format: "label ENDSWITH %@", "joined via invite link")).firstMatch)
        XCTAssertFalse(accept.exists)

        // "Anyone with the link can join": the next person is added without a request.
        app.buttons["group-chat-invite"].tap()
        waitFor(any(app, "group-link-approval"))
        choose(app, "group-link-approval", "Anyone with the link can join")
        waitFor(app.buttons["group-link-reset"])
        XCTAssertEqual(any(app, "group-link-approval").value as? String, "Anyone with the link can join")
        app.buttons["group-link-reset"].tap()
        app.buttons["group-link-reset-confirm"].tap()
        app.buttons["group-invite-close"].tap()
        let joined = app.descendants(matching: .any).matching(NSPredicate(format: "label ENDSWITH %@", "joined via invite link"))
        let deadline = Date().addingTimeInterval(10)
        while joined.count < 2 && Date() < deadline { Thread.sleep(forTimeInterval: 0.3) }
        XCTAssertEqual(joined.count, 2)
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "group-join-accept-")).firstMatch.exists)
    }

    func testDeclineAddsNobody() {
        let app = launch(section: "chats")
        openLinkView(app)
        app.buttons["group-info-close"].tap()
        let decline = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "group-join-decline-")).firstMatch
        waitFor(decline, timeout: 10)
        decline.tap()
        waitFor(app.staticTexts["Request declined"])
        XCTAssertFalse(decline.exists)
    }

    func testAFullGroupLinkSaysSo() {
        let full = "https://socialhub-ui-demo.vercel.app/g/Kq3v8TzR1nWm0YpXa5cHf7Ld2Sg9Bj4Ue6Ni1OoFULL#k=Zt5Gh8Jk2Lm4Nb6Vc1Xz3Qw7Er9Ty0Ui5Op8As2DfYZ"
        let app = launch(section: "chats", extra: ["-SHOpenURL", full])
        waitFor(any(app, "group-join-full"))
        XCTAssertEqual(any(app, "group-join-full").label, "Group is full (20/20). Ask an admin to make room.")
        XCTAssertFalse(app.buttons["group-join-join"].isEnabled)
    }
}
