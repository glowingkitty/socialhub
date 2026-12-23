// Message requests and public profiles in People (docs/specs/message-requests.md) in the fixture
// demo: the one request stack (Jonas's "Wants to message you" card first, his first message under
// it, "1 of 4", Report and Block in the card's "…" menu and once more right after a decline, then
// "Says you've met" with where and when), accept → the chat that
// starts with "Message request", silent decline → Settings → Undo, Block asks first, Message on a
// stranger's public profile opening a request chat (hint, text only, the first message as the
// request, "Request sent · waiting for …"), the Settings group "Message requests and People", and
// no email toggle for them (requests arrive quietly).
// Named screenshots (state ids matching the web components spec
// frontend/tests/components/people-requests.spec.ts and frontend/scripts/apple-reference.mjs):
// people-message-request-card, people-requests-menu, people-requests-follow-up, message-request-accepted-chat,
// message-request-block-confirm, request-chat-draft, request-chat-waiting,
// settings-message-requests.
//
// Written but unrun (owner rule, 28 Nov 2026: Apple tests are not run on the Mac); listed in
// apple/README.md "Written but unrun". Never in the cloud or on the dev server.
//
// Web counterparts: frontend/tests/components/people-requests.spec.ts,
// frontend/tests/real/message-requests.spec.ts, frontend/tests/real/guest-preview.spec.ts
import XCTest

final class MessageRequestsUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    // MARK: People: the one request stack (docs/specs/message-requests.md "One request stack")

    func testMessageRequestCardIsFirstInTheOneStackWithItsMessageAndCount() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "people")
            let card = any(app, "message-request-card")
            waitFor(card)
            waitFor(app.staticTexts["Wants to message you"])
            XCTAssertEqual(card.label, "Jonas wants to message you.")
            XCTAssertEqual(any(app, "message-request-text").label,
                           "First message: Hi! Our Sunday canal loop passes your street. Want to join us this week?")
            let decline = app.buttons["message-request-reject"]
            let accept = app.buttons["message-request-accept"]
            XCTAssertEqual(decline.label, "Decline message request from Jonas")
            XCTAssertEqual(accept.label, "Accept message request from Jonas")
            // Outside the card, level with its middle.
            XCTAssertLessThan(decline.frame.maxX, card.frame.minX)
            XCTAssertGreaterThan(accept.frame.minX, card.frame.maxX)
            // One card at a time: "says you've met" waits behind it; "1 of 4" under it.
            XCTAssertFalse(any(app, "request-card").exists)
            XCTAssertEqual(any(app, "request-position").label, "Request 1 of 4")
            // No visible Report / Block: they sit in the "…" menu.
            XCTAssertFalse(app.buttons["message-request-report"].exists)
            XCTAssertFalse(app.buttons["message-request-block"].exists)
            XCTAssertEqual(app.buttons["request-options"].label, "More options for Jonas")
            snapshot(app, "\(device)-\(appearance)-people-message-request-card")
            app.terminate()
        }
    }

    func testTheOptionsMenuHasReportAndBlock() {
        let app = launch(section: "people")
        waitFor(any(app, "message-request-card"))
        app.buttons["request-options"].tap()
        waitFor(app.buttons["request-menu-report"])
        XCTAssertTrue(app.buttons["request-menu-block"].exists)
        snapshot(app, "\(device)-light-people-requests-menu")
    }

    func testAcceptOpensTheChatStartingWithTheRequest() {
        let app = launch(section: "people")
        waitFor(any(app, "message-request-card"))
        app.buttons["message-request-accept"].tap()
        // Chats, with the chat open; its first message carries the "Message request" label.
        waitFor(any(app, "message-request-label"))
        XCTAssertTrue(app.buttons["tab-chats"].isSelected)
        snapshot(app, "\(device)-light-message-request-accepted-chat")
        app.buttons["tab-people"].tap()
        XCTAssertFalse(any(app, "message-request-card").waitForExistence(timeout: 2), "accepted requests leave People")
    }

    func testDeclineOffersBlockAndReportThenUndoInSettings() {
        let app = launch(section: "people")
        waitFor(any(app, "message-request-card"))
        app.buttons["message-request-reject"].tap()
        // The follow-up: the decline's status, then Report and Block once for that person.
        let follow = any(app, "request-follow-up")
        waitFor(follow)
        XCTAssertEqual(follow.label, "Block or report Jonas")
        XCTAssertEqual(any(app, "request-status").label, "Declined Jonas. You can undo this in Settings. Also block or report them?")
        XCTAssertTrue(app.buttons["request-follow-up-report"].exists)
        XCTAssertTrue(app.buttons["request-follow-up-block"].exists)
        // The next card moved forward: the first "says you've met", with where and when.
        waitFor(any(app, "request-card"))
        waitFor(any(app, "request-met-where"))
        XCTAssertEqual(any(app, "request-position").label, "Request 1 of 3")
        snapshot(app, "\(device)-light-people-requests-follow-up")

        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "privacy")
        let settings = any(app, "message-request-settings")
        waitFor(settings)
        // Declined message requests: a row with the count that opens the list in a sheet.
        openSettingsSheet(app, "declined-message-requests-row")
        let undo = app.buttons["Undo decline: Jonas"]
        waitFor(undo)
        snapshot(app, "\(device)-light-settings-message-requests")
        undo.tap()
        waitFor(any(app, "declined-message-requests-status"))
        XCTAssertEqual(any(app, "declined-message-requests-status").label, "Jonas is back in your requests in People.")
    }

    func testBlockFromTheMenuAsksFirstThenRemovesTheRequest() {
        let app = launch(section: "people")
        waitFor(any(app, "message-request-card"))
        app.buttons["request-options"].tap()
        app.buttons["request-menu-block"].tap()
        let dialog = any(app, "request-block-dialog")
        waitFor(dialog)
        waitFor(app.staticTexts["Jonas can’t send you message requests or see you in People anymore. They aren’t told."])
        snapshot(app, "\(device)-light-message-request-block-confirm")
        app.buttons["request-block-cancel"].tap()
        XCTAssertTrue(any(app, "message-request-card").exists, "Cancel keeps the request")
        app.buttons["request-options"].tap()
        app.buttons["request-menu-block"].tap()
        app.buttons["request-block-confirm"].tap()
        waitFor(any(app, "people-requests-status"))
        XCTAssertEqual(any(app, "people-requests-status").label, "Jonas is blocked. They can’t send you requests anymore.")
        XCTAssertFalse(any(app, "message-request-card").exists)
    }

    func testBlockFromTheFollowUpAfterDeclining() {
        let app = launch(section: "people")
        waitFor(any(app, "message-request-card"))
        app.buttons["message-request-reject"].tap()
        waitFor(app.buttons["request-follow-up-block"])
        app.buttons["request-follow-up-block"].tap()
        waitFor(any(app, "request-block-dialog"))
        XCTAssertFalse(any(app, "request-follow-up").exists, "the follow-up is offered once")
        app.buttons["request-block-confirm"].tap()
        waitFor(any(app, "people-requests-status"))
        XCTAssertEqual(any(app, "people-requests-status").label, "Jonas is blocked. They can’t send you requests anymore.")
        // The next card ("says you've met") stays.
        XCTAssertTrue(any(app, "request-card").exists)
    }

    func testReportFromTheMenuOpensTheReportDialogForTheMessage() {
        let app = launch(section: "people")
        waitFor(any(app, "message-request-card"))
        app.buttons["request-options"].tap()
        app.buttons["request-menu-report"].tap()
        waitFor(any(app, "report-dialog"))
        waitFor(app.staticTexts["Report message request"])
    }

    // MARK: Request chat (web people-requests.spec.ts "a message request is written in a chat")

    func testMessageOnAStrangersProfileOpensARequestChat() {
        let app = launch(section: "people", extra: ["-SHPublicStranger", "amina", "-SHOpenPerson", "amina"])
        let message = app.buttons["Message Amina"]
        waitFor(message)
        XCTAssertFalse(app.buttons["profile-we-met"].exists, "no We've met on a stranger's public profile")
        message.tap()
        // A normal chat with the hint above a text-only composer; no calls or chat options.
        waitFor(any(app, "chat-screen"))
        let hint = any(app, "request-chat-hint")
        waitFor(hint)
        XCTAssertEqual(hint.label, "Amina hasn’t met you yet: your first message goes as a request (text only, up to 500 characters).")
        XCTAssertFalse(app.buttons["chat-info-open"].exists)
        XCTAssertFalse(any(app, "request-chat-waiting").exists)
        snapshot(app, "\(device)-light-request-chat-draft")

        let field = any(app, "message-field")
        typeText(into: field, "Hi! Fancy a coffee?")
        app.buttons["send-message"].tap()
        // Sent: the request is my bubble marked "Message request", the waiting line replaces the composer.
        let waiting = any(app, "request-chat-waiting")
        waitFor(waiting)
        XCTAssertEqual(waiting.label, "Request sent · waiting for Amina. You can write more once they accept.")
        waitFor(any(app, "message-request-label"))
        waitFor(app.staticTexts["Hi! Fancy a coffee?"])
        XCTAssertFalse(field.exists, "no composer while the request waits")
        snapshot(app, "\(device)-light-request-chat-waiting")

        // The chat is in Chats.
        app.buttons["tab-chats"].tap()
        waitFor(app.staticTexts["Hi! Fancy a coffee?"])
    }

    // MARK: Settings

    func testSettingsTogglesSave() {
        let app = launch()
        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "privacy")
        let allow = app.buttons["allow-message-requests"]
        waitFor(allow)
        XCTAssertEqual(allow.value as? String, "On")
        let hide = app.buttons["hide-from-people"]
        XCTAssertEqual(hide.value as? String, "Off")
        hide.tap()
        waitFor(any(app, "message-request-settings-status"))
        XCTAssertEqual(any(app, "message-request-settings-status").label, "Saved.")
        XCTAssertEqual(hide.value as? String, "On")
        openSettingsSheet(app, "declined-message-requests-row")
        waitFor(any(app, "declined-message-requests-empty"))
        closeSettingsSheet(app)
    }

    func testMessageRequestsAreQuietWithoutAnEmailToggle() {
        // Requests arrive quietly (owner, 6 Dec 2026): no email toggle, no push, no banner.
        let app = launch()
        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "notifications")
        waitFor(app.buttons["email-connection-requests"])
        XCTAssertFalse(app.buttons["email-message-requests"].exists)
        openSettingsSheet(app, "email-settings-more")
        XCTAssertTrue(any(app, "email-settings-note").label.hasSuffix("Message requests arrive quietly, without email.")
                      || any(app, "email-settings-note").label.hasPrefix("The SocialHub app"))
    }
}
