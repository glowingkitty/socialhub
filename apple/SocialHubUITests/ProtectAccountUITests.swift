// The in-chat recovery-key recommendation. Web states: protect-card and recovery-prompt-dialog.
import XCTest

final class ProtectAccountUITests: SocialHubUITestCase {
    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func label(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label == %@", text)).firstMatch
    }

    func testCardIsOffInTestsUnlessAsked() {
        let app = launch(section: "people")
        waitFor(app.buttons["open-menu"])
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(element(app, "protect-card").exists)
    }

    func testNotNowHidesTheCard() {
        let app = launch(section: "chats", extra: ["-SHProtectCard"])
        let chat = app.buttons["chat-christopher"]
        waitFor(chat)
        chat.tap()
        waitFor(element(app, "protect-card"))
        waitFor(label(app, "Protect your chat history"))
        snapshot(app, "\(device)-light-protect-card")
        app.buttons["protect-card-not-now"].tap()
        XCTAssertTrue(element(app, "protect-card").waitForNonExistence(timeout: 5))
    }

    func testDialogOffersAndSavesARecoveryKey() {
        let app = launch(section: "chats", extra: ["-SHProtectCard"])
        let chat = app.buttons["chat-christopher"]
        waitFor(chat)
        chat.tap()
        waitFor(element(app, "protect-card"))
        app.buttons["protect-card-primary"].tap()
        waitFor(element(app, "protect-account-sheet"))
        waitFor(label(app, "Protect your chat history"))
        let recovery = element(app, "protect-option-recovery")
        waitFor(recovery)
        XCTAssertFalse(element(app, "protect-option-passkey").exists)
        waitFor(app.buttons["protect-not-now"])
        snapshot(app, "\(device)-light-recovery-prompt-dialog")
        recovery.tap()
        // The demo asks "Confirm it’s you" first (any 6-digit code).
        waitFor(element(app, "reauth-sheet"))
        app.buttons["reauth-send-code"].tap()
        typeText(into: app.textFields["reauth-code"], "123456")
        app.buttons["reauth-confirm"].tap()
        waitFor(element(app, "protect-recovery-sheet"))
        waitFor(label(app, "Your recovery key"))
        let key = (element(app, "security-recovery-key").value as? String) ?? ""
        XCTAssertFalse(app.buttons["security-recovery-done"].isEnabled)
        typeText(into: app.textFields["recovery-confirm-last4"], String(key.suffix(4)))
        app.buttons["security-recovery-done"].tap()
        XCTAssertTrue(element(app, "protect-recovery-sheet").waitForNonExistence(timeout: 5))
        XCTAssertFalse(element(app, "protect-card").exists)
    }
}
