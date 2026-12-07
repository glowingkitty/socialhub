// "Protect your account so you never lose your chats" (docs/specs/login.md): the floating card
// in the fixture demo (`-SHProtectCard` turns it on under -SHUITest; the demo account has a
// connection and no passkey or recovery key), "Not now", and the dialog with the passkey option
// first, then a recovery key saved with the last-4 check. The sign-out ask ("Before you sign
// out", "Sign out anyway") needs a live account (Log out exists only there) and is covered by
// the web real-backend spec; its view shares this dialog.
// Screenshots: <device>-light-protect-card, -protect-dialog (web AccountProtection preview
// states card and dialog).
//
// Web counterparts: frontend/src/lib/components/AccountProtection.tsx (ProtectAccountCard,
// ProtectAccountDialog), frontend/src/lib/protect-account.ts
// These run on simulators only on Marco's Mac (apple/README.md), never in the cloud or on the dev server.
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
        let app = launch(section: "people", extra: ["-SHProtectCard"])
        waitFor(element(app, "protect-card"))
        waitFor(label(app, "Protect your account so you never lose your chats"))
        snapshot(app, "\(device)-light-protect-card")
        app.buttons["protect-card-not-now"].tap()
        XCTAssertTrue(element(app, "protect-card").waitForNonExistence(timeout: 5))
    }

    func testDialogOffersAPasskeyFirstThenSavesARecoveryKey() {
        let app = launch(section: "people", extra: ["-SHProtectCard"])
        waitFor(element(app, "protect-card"))
        app.buttons["protect-card-primary"].tap()
        waitFor(element(app, "protect-account-sheet"))
        waitFor(label(app, "Protect your account"))
        let passkey = element(app, "protect-option-passkey"), recovery = element(app, "protect-option-recovery")
        waitFor(passkey)
        waitFor(recovery)
        XCTAssertLessThan(passkey.frame.minY, recovery.frame.minY, "passkey first on Apple")
        waitFor(app.buttons["protect-not-now"])
        snapshot(app, "\(device)-light-protect-dialog")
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
