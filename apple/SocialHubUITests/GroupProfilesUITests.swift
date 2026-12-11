// Profiles from a group chat (Marco, 6 Dec 2026; docs/specs/group-chats.md "Profiles from a group")
// in the fixture demo: a member's name or photo on their message opens their regular profile with
// Block and Report; the demo's guest Anna (asks to join first) has the guest card ("Guest", the
// placeholder picture, no tabs, share or "We've met") and Message opens a one-to-one chat; Block
// asks first, then shows Unblock.
// Named screenshots (same state ids as frontend/scripts/apple-reference.mjs): group-member-profile,
// group-guest-profile.
//
// Written but unrun (owner rule, 28 Nov 2026: Apple tests are not run on the Mac); listed in
// apple/README.md "Written but unrun". Never in the cloud or on the dev server.
//
// Web counterparts: frontend/tests/flows/group-profiles.spec.ts,
// frontend/tests/real/group-profiles.spec.ts
import XCTest

final class GroupProfilesUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func label(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", text)).firstMatch
    }

    private func authorName(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == 'message-author-name' AND label ==[c] %@",
                                         "Open \(name)\u{2019}s profile")).firstMatch
    }

    private func openFridayMakers(_ app: XCUIApplication) {
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Friday Makers")).firstMatch
        waitFor(row)
        row.tap()
        waitFor(app.buttons["group-info-open"])
    }

    func testAMembersNameOrPhotoOpensTheirProfileWithBlockAndReport() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats")
            openFridayMakers(app)
            let name = authorName(app, "christopher")
            waitFor(name)
            name.tap()
            waitFor(any(app, "person-profile"))
            waitFor(app.staticTexts["Christopher"])
            // Connected: no "Guest" tag; Block and Report are there.
            XCTAssertFalse(any(app, "profile-tag").exists)
            XCTAssertFalse(app.buttons["profile-block"].exists)
            app.buttons["profile-tab-About me"].tap()
            waitFor(app.buttons["profile-block"])
            waitFor(app.buttons["profile-report"])
            snapshot(app, "\(device)-\(appearance)-group-member-profile")
            guard appearance == "light" else { app.terminate(); continue }

            app.buttons["profile-report"].tap()
            waitFor(any(app, "report-dialog"))
            app.buttons["report-cancel"].tap()
            XCTAssertTrue(any(app, "report-dialog").waitForNonExistence(timeout: 2))

            // The photo opens the same kind of profile (it is hidden from VoiceOver like the web's
            // `aria-hidden` avatar, so it is tapped by position: left of the bubble, at its bottom).
            app.buttons["breadcrumb"].tap()
            waitFor(app.buttons["group-info-open"])
            let row = app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier BEGINSWITH 'chat-message-row-'"))
                .containing(.button, identifier: "message-author-name").firstMatch
            waitFor(row)
            row.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 1)).withOffset(CGVector(dx: 16, dy: -16)).tap()
            waitFor(any(app, "person-profile"))
            app.buttons["profile-tab-About me"].tap()
            waitFor(app.buttons["profile-report"])
            app.terminate()
        }
    }

    func testAGuestsProfileIsTheGuestCardAndMessageOpensAOneToOneChat() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats")
            // A new group with a link; the demo's guest, Anna, asks to join and is accepted.
            waitFor(app.buttons["add-fab"])
            app.buttons["add-fab"].tap()
            waitFor(app.buttons["chooser-new-group"])
            app.buttons["chooser-new-group"].tap()
            let field = app.textFields["new-group-name"]
            waitFor(field)
            field.tap()
            typeText(into: field, "Board games")
            app.buttons["new-group-next"].tap()
            waitFor(app.buttons["new-group-skip"])
            app.buttons["new-group-skip"].tap()
            waitFor(app.buttons["group-info-open"])
            waitFor(any(app, "group-chat-invite"))
            any(app, "group-chat-invite").tap()
            waitFor(app.buttons["group-invite-close"])
            app.buttons["group-invite-close"].tap()
            let accept = app.buttons.matching(NSPredicate(format: "label == %@", "Accept Anna")).firstMatch
            XCTAssertTrue(accept.waitForExistence(timeout: 10))
            accept.tap()
            waitFor(label(app, "Hi all, thanks for having me!"))

            authorName(app, "Anna").tap()
            waitFor(any(app, "person-profile"))
            waitFor(any(app, "profile-tag"))
            XCTAssertEqual(any(app, "profile-tag").label, "Guest")
            waitFor(any(app, "profile-guest-card"))
            XCTAssertTrue(any(app, "profile-guest-card").label.contains("joined without an account"))
            // No tabs, share or "We've met" for a guest; Block and Report are there.
            XCTAssertFalse(any(app, "profile-tabs").exists)
            XCTAssertFalse(app.buttons["profile-share-open"].exists)
            XCTAssertFalse(app.buttons["profile-we-met"].exists)
            XCTAssertFalse(app.buttons["profile-follow"].exists, "guests have no posts to follow")
            waitFor(app.buttons["profile-report"])
            snapshot(app, "\(device)-\(appearance)-group-guest-profile")
            guard appearance == "light" else { app.terminate(); continue }

            // Message: a one-to-one chat with the guest.
            app.buttons["profile-message"].tap()
            let message = app.descendants(matching: .any).matching(identifier: "message-field").firstMatch
            waitFor(message)
            message.tap()
            typeText(into: message, "Hi Anna, welcome!")
            waitFor(app.buttons["send-message"])
            app.buttons["send-message"].tap()
            waitFor(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Hi Anna, welcome!'")).firstMatch)
            XCTAssertFalse(app.buttons["group-info-open"].exists, "a one-to-one chat, not the group")
            app.terminate()
        }
    }

    func testBlockingFromAMembersProfileAsksFirstThenShowsUnblock() {
        let app = launch(section: "chats")
        openFridayMakers(app)
        let name = authorName(app, "ellie")
        waitFor(name)
        name.tap()
        app.buttons["profile-tab-About me"].tap()
        waitFor(app.buttons["profile-block"])
        app.buttons["profile-block"].tap()
        waitFor(app.staticTexts["Block Ellie?"])
        app.buttons["confirm-ok"].tap()
        waitFor(app.staticTexts["Ellie is blocked. They won\u{2019}t be told."])
        waitFor(app.buttons["profile-unblock"])
        app.buttons["profile-unblock"].tap()
        waitFor(app.staticTexts["Ellie is unblocked."])
        waitFor(app.buttons["profile-block"])
    }
}
