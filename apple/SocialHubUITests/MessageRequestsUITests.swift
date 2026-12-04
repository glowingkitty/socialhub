// Message requests and public profiles in People (docs/specs/message-requests.md) in the fixture
// demo: the "Wants to message you" card (Jonas, his first message under the card, Report and
// Block below, above and apart from "These people say you've met"), accept → the chat that
// starts with "Message request", silent decline → Settings → Undo, Block asks first, the
// Message request sheet (counter, sent state, a refusal in words), the Settings group "Message
// requests and People" and the email toggle "New message requests".
// Named screenshots (state ids matching the web components spec
// frontend/tests/components/message-request-cards.spec.ts; frontend/scripts/apple-reference.mjs
// has no message-request entries yet): people-message-request-card, message-request-accepted-chat,
// message-request-block-confirm, message-request-sheet, message-request-sheet-sent,
// message-request-sheet-refused, settings-message-requests, settings-email-message-requests.
//
// Written but unrun (owner rule, 28 Nov 2026: Apple tests are not run on the Mac); listed in
// apple/README.md "Written but unrun". Never in the cloud or on the dev server.
//
// Web counterparts: frontend/tests/components/message-request-cards.spec.ts,
// frontend/tests/real/message-requests.spec.ts, frontend/tests/real/guest-preview.spec.ts
import XCTest

final class MessageRequestsUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    // MARK: People cards

    func testMessageRequestCardIsDistinctAndShowsTheFirstMessage() {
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
            // Outside the card like the connection requests, level with its middle.
            XCTAssertLessThan(decline.frame.maxX, card.frame.minX)
            XCTAssertGreaterThan(accept.frame.minX, card.frame.maxX)
            XCTAssertTrue(app.buttons["message-request-report"].exists)
            XCTAssertTrue(app.buttons["message-request-block"].exists)
            // Its own stack, above "These people say you've met".
            let meet = any(app, "request-card")
            if meet.waitForExistence(timeout: 3) {
                XCTAssertLessThan(card.frame.maxY, meet.frame.minY)
            }
            snapshot(app, "\(device)-\(appearance)-people-message-request-card")
            app.terminate()
        }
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

    func testDeclineIsSilentAndUndoInSettings() {
        let app = launch(section: "people")
        waitFor(any(app, "message-request-card"))
        app.buttons["message-request-reject"].tap()
        waitFor(any(app, "message-request-status"))
        XCTAssertEqual(any(app, "message-request-status").label, "Declined Jonas. You can undo this in Settings.")

        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "privacy")
        let settings = any(app, "message-request-settings")
        waitFor(settings)
        let undo = app.buttons["Undo decline: Jonas"]
        waitFor(undo)
        snapshot(app, "\(device)-light-settings-message-requests")
        undo.tap()
        waitFor(any(app, "message-request-settings-status"))
        XCTAssertEqual(any(app, "message-request-settings-status").label, "Jonas is back in your requests in People.")
    }

    func testBlockAsksFirstThenRemovesTheRequest() {
        let app = launch(section: "people")
        waitFor(any(app, "message-request-card"))
        app.buttons["message-request-block"].tap()
        let dialog = any(app, "message-request-block-dialog")
        waitFor(dialog)
        waitFor(app.staticTexts["Jonas can’t send you message requests or see you in People anymore. They aren’t told."])
        snapshot(app, "\(device)-light-message-request-block-confirm")
        app.buttons["message-request-block-cancel"].tap()
        XCTAssertTrue(any(app, "message-request-card").exists, "Cancel keeps the request")
        app.buttons["message-request-block"].tap()
        app.buttons["message-request-block-confirm"].tap()
        waitFor(any(app, "message-request-tools-status"))
        XCTAssertEqual(any(app, "message-request-tools-status").label, "Jonas is blocked. They can’t send you requests anymore.")
        XCTAssertFalse(any(app, "message-request-card").exists)
    }

    func testReportOpensTheReportDialogForTheMessage() {
        let app = launch(section: "people")
        waitFor(any(app, "message-request-card"))
        app.buttons["message-request-report"].tap()
        waitFor(any(app, "report-dialog"))
        waitFor(app.staticTexts["Report message request"])
    }

    // MARK: Sheet

    func testSheetCountsSendsOnceAndExplainsARefusal() {
        let app = launch(extra: ["-SHMessageRequestSheetPreview", "default"])
        waitFor(any(app, "message-request-sheet"))
        waitFor(app.staticTexts["Message Jonas"])
        waitFor(app.staticTexts["They’ll see your first message and choose whether to reply. You can send one request."])
        let send = app.buttons["message-request-send"]
        XCTAssertFalse(send.isEnabled, "nothing to send yet")
        let field = any(app, "message-request-input")
        typeText(into: field, "  Hello there  ")
        XCTAssertEqual(any(app, "message-request-count").label, "11/500")
        snapshot(app, "\(device)-light-message-request-sheet")
        send.tap()
        waitFor(any(app, "message-request-sent"))
        XCTAssertEqual(any(app, "message-request-sent").label,
                       "Request sent. Jonas will see your message and choose whether to reply.")
        XCTAssertEqual(any(app, "preview-action").label, "send:Hello there")
        XCTAssertTrue(app.buttons["message-request-done"].exists)
        snapshot(app, "\(device)-light-message-request-sheet-sent")
        app.terminate()

        let failing = launch(extra: ["-SHMessageRequestSheetPreview", "failing"])
        let input = any(failing, "message-request-input")
        waitFor(input)
        typeText(into: input, "Hi")
        failing.buttons["message-request-send"].tap()
        waitFor(any(failing, "message-request-error"))
        XCTAssertEqual(any(failing, "message-request-error").label, "They don’t take message requests right now.")
        snapshot(failing, "\(device)-light-message-request-sheet-refused")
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
        waitFor(any(app, "declined-message-requests-empty"))
    }

    func testEmailToggleForMessageRequests() {
        let app = launch()
        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "notifications")
        let toggle = app.buttons["email-message-requests"]
        waitFor(toggle)
        XCTAssertEqual(toggle.label, "New message requests")
        XCTAssertEqual(toggle.value as? String, "On")
        toggle.tap()
        waitFor(any(app, "email-settings-status"))
        XCTAssertEqual(toggle.value as? String, "Off")
        snapshot(app, "\(device)-light-settings-email-message-requests")
    }
}
