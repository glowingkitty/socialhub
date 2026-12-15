// Settings → Security in the fixture demo (docs/specs/account-security.md, docs/specs/login.md):
// the sections (Account protection first), the two sample devices, the sign-out confirmation,
// change password with "Confirm it’s you", the recovery key shown once with the save flow
// (Download PDF, Copy, the last 4 characters gate Done), the "Login on a new device" choice
// (authenticator setup, the password-only warning) and the app lock switch (the Face ID check
// passes under -SHUITest).
// Screenshots: <device>-light-security-settings, -security-signout-confirm, -app-lock-settings,
// -security-recovery-save, -security-authenticator-setup, -security-second-factor-off
// (same state ids as frontend/scripts/apple-reference.mjs).
//
// Web counterparts: frontend/tests/flows/security-settings.spec.ts,
// frontend/src/lib/components/SecuritySettings.tsx
// These run on simulators only on Marco's Mac (apple/README.md), never in the cloud or on the dev server.
import XCTest

final class SecuritySettingsUITests: SocialHubUITestCase {
    private func openSecurity(_ app: XCUIApplication) {
        app.buttons["open-menu"].tap()
        waitFor(app.descendants(matching: .any)["demo-menu"])
        openSettingsGroup(app, "security")
        waitFor(app.descendants(matching: .any)["security-settings"])
    }

    private func label(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label == %@", text)).firstMatch
    }

    /// Scrolls the settings menu until the element can be tapped.
    private func reveal(_ app: XCUIApplication, _ element: XCUIElement) {
        let menu = app.descendants(matching: .any).matching(identifier: "demo-menu").firstMatch
        waitFor(element)
        for _ in 0..<8 where !element.isHittable { menu.swipeUp(velocity: .slow) }
    }

    func testSectionsAndSampleDevices() {
        let app = launch()
        openSecurity(app)
        for heading in ["Account protection", "Devices", "Password and passkeys", "Login on a new device", "Recovery key",
                        "Security alerts", "App lock"] {
            waitFor(label(app, heading))
        }
        // The demo account: email code, no passkey, no recovery key.
        waitFor(app.descendants(matching: .any)["protection-summary-partly"])
        waitFor(label(app, "Add a passkey or a recovery key so you never lose your chats."))
        waitFor(label(app, "New devices: email code"))
        waitFor(app.descendants(matching: .any)["security-device-demo-this"])
        waitFor(app.descendants(matching: .any)["security-device-demo-iphone"])
        XCTAssertFalse(app.buttons["security-sign-out-demo-this"].exists, "this device has no Sign out")
        snapshot(app, "\(device)-light-security-settings")
    }

    func testSignOutADeviceAsksFirst() {
        let app = launch()
        openSecurity(app)
        app.buttons["security-sign-out-demo-iphone"].tap()
        waitFor(app.descendants(matching: .any)["security-sign-out-sheet"])
        waitFor(label(app, "Sign out iPhone?"))
        waitFor(label(app, "Signing out can’t take back data a device already downloaded."))
        snapshot(app, "\(device)-light-security-signout-confirm")
        app.buttons["security-sign-out-confirm"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["security-device-demo-iphone"].waitForNonExistence(timeout: 5))
        XCTAssertFalse(app.buttons["security-sign-out-others"].exists)
    }

    func testChangePasswordChecksBothFields() {
        let app = launch()
        openSecurity(app)
        app.buttons["security-change-password"].tap()
        waitFor(app.descendants(matching: .any)["security-password-sheet"])
        typeText(into: app.secureTextFields["security-new-password"], "correct horse battery")
        typeText(into: app.secureTextFields["security-repeat-password"], "correct horse batterz")
        app.buttons["security-password-save"].tap()
        waitFor(label(app, "The passwords don’t match."))
        snapshot(app, "\(device)-light-security-password-mismatch")
    }

    func testPasskeyCanBeRenamedAndRemoved() {
        let app = launch()
        openSecurity(app)
        let add = app.buttons["security-add-passkey"]
        reveal(app, add)
        add.tap()
        waitFor(app.descendants(matching: .any)["reauth-sheet"])
        app.buttons["reauth-send-code"].tap()
        typeText(into: app.textFields["reauth-code"], "123456")
        app.buttons["reauth-confirm"].tap()

        let rename = app.buttons["passkey-rename"]
        reveal(app, rename)
        rename.tap()
        let field = app.textFields["passkey-name"]
        waitFor(field)
        snapshot(app, "\(device)-light-security-passkey-rename")
        typeText(into: field, " Travel")
        app.buttons["passkey-confirm"].tap()
        waitFor(label(app, "Passkey 1 Travel"))

        let remove = app.buttons["passkey-remove"]
        reveal(app, remove)
        remove.tap()
        waitFor(app.descendants(matching: .any)["passkey-remove-sheet"])
        snapshot(app, "\(device)-light-security-passkey-remove")
        app.buttons["passkey-confirm"].tap()
        XCTAssertTrue(remove.waitForNonExistence(timeout: 5))
    }

    func testBackupCodesAreShownOnceAndRegenerationRequiresConfirmation() {
        let app = launch()
        openSecurity(app)
        let generate = app.buttons["backup-codes-generate"]
        reveal(app, generate)
        generate.tap()
        waitFor(app.descendants(matching: .any)["reauth-sheet"])
        app.buttons["reauth-send-code"].tap()
        typeText(into: app.textFields["reauth-code"], "123456")
        app.buttons["reauth-confirm"].tap()
        let saved = app.descendants(matching: .any)["backup-codes-save-sheet"]
        waitFor(saved)
        XCTAssertEqual(app.staticTexts.matching(identifier: "backup-code-value").count, 5)
        snapshot(app, "\(device)-light-security-backup-codes-save")
        app.buttons["backup-codes-done"].tap()
        XCTAssertTrue(saved.waitForNonExistence(timeout: 5))
        reveal(app, generate)
        generate.tap()
        waitFor(app.descendants(matching: .any)["backup-codes-replace-sheet"])
    }

    func testRecoveryKeyIsShownOnceAndSavedWithTheLastFourCharacters() {
        let app = launch()
        openSecurity(app)
        reveal(app, app.buttons["security-recovery-create"])
        app.buttons["security-recovery-create"].tap()
        // The demo asks "Confirm it’s you" first, like the web demo (any 6-digit code).
        waitFor(app.descendants(matching: .any)["reauth-sheet"])
        waitFor(label(app, "Confirm it’s you"))
        app.buttons["reauth-send-code"].tap()
        typeText(into: app.textFields["reauth-code"], "123456")
        app.buttons["reauth-confirm"].tap()
        waitFor(app.descendants(matching: .any)["security-recovery-sheet"])
        waitFor(label(app, "Your new recovery key"))
        let key = app.descendants(matching: .any)["security-recovery-key"]
        waitFor(key)
        let text = (key.value as? String) ?? ""
        XCTAssertNotNil(text.range(of: #"^([0-9A-Z]{4}-){12}[0-9A-Z]{4}$"#, options: .regularExpression))
        waitFor(app.buttons["recovery-download-pdf"])
        waitFor(app.buttons["security-recovery-copy"])
        let done = app.buttons["security-recovery-done"]
        XCTAssertFalse(done.isEnabled, "Done waits for the last 4 characters")
        let field = app.textFields["recovery-confirm-last4"]
        typeText(into: field, String(text.suffix(4)) == "XXXX" ? "YYYY" : "XXXX")
        XCTAssertFalse(done.isEnabled)
        snapshot(app, "\(device)-light-security-recovery-save")
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4))
        typeText(into: field, String(text.suffix(4)).lowercased())
        XCTAssertTrue(done.isEnabled)
        done.tap()
        waitFor(label(app, "You have a recovery key."))
        waitFor(label(app, "Your account is protected."))
    }

    func testSecondFactorAuthenticatorThenPasswordOnlyAfterTheWarning() {
        let app = launch()
        openSecurity(app)
        waitFor(label(app, "New devices: email code"))
        let authenticator = app.buttons["second-factor-authenticator"]
        reveal(app, authenticator)
        XCTAssertTrue(app.buttons["second-factor-email"].isSelected)
        authenticator.tap()
        waitFor(app.descendants(matching: .any)["authenticator-setup-sheet"])
        waitFor(label(app, "Set up an authenticator app"))
        waitFor(app.descendants(matching: .any)["authenticator-qr"])
        let key = app.descendants(matching: .any)["authenticator-key"]
        waitFor(key)
        XCTAssertNotNil(((key.value as? String) ?? "").range(of: #"^[A-Z2-7 ]+$"#, options: .regularExpression))
        snapshot(app, "\(device)-light-security-authenticator-setup")
        typeText(into: app.textFields["authenticator-code"], "123456")
        app.buttons["authenticator-confirm"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["authenticator-setup-sheet"].waitForNonExistence(timeout: 5))
        waitFor(label(app, "New devices: authenticator app"))

        reveal(app, app.buttons["second-factor-off"])
        app.buttons["second-factor-off"].tap()
        waitFor(app.descendants(matching: .any)["second-factor-off-sheet"])
        waitFor(label(app, "Turn off the second step?"))
        waitFor(label(app, "Anyone with your password can log in to your account and read your messages. Not recommended."))
        snapshot(app, "\(device)-light-security-second-factor-off")
        typeText(into: app.secureTextFields["second-factor-off-password"], "the account password 2026")
        app.buttons["second-factor-off-confirm"].tap()
        // A fresh confirmation first.
        waitFor(app.descendants(matching: .any)["reauth-sheet"])
        app.buttons["reauth-send-code"].tap()
        typeText(into: app.textFields["reauth-code"], "123456")
        app.buttons["reauth-confirm"].tap()
        waitFor(label(app, "New devices: password only"))
        waitFor(label(app, "Anyone with your password can log in. Turn on a second step."))
        // Back on in one tap.
        reveal(app, app.buttons["second-factor-email"])
        app.buttons["second-factor-email"].tap()
        waitFor(label(app, "New devices: email code"))
    }

    func testAppLockTurnsOnAndOffersTimes() {
        let app = launch()
        openSecurity(app)
        let toggle = app.buttons["app-lock-switch"]
        let menu = app.descendants(matching: .any).matching(identifier: "demo-menu").firstMatch
        for _ in 0..<6 where !toggle.isHittable { menu.swipeUp(velocity: .slow) }
        toggle.tap()
        for (index, text) in ["Immediately", "After 1 minute", "After 5 minutes", "After 15 minutes", "After 1 hour"].enumerated() {
            XCTAssertEqual(app.buttons["app-lock-after-\(index)"].label, text)
        }
        XCTAssertTrue(app.buttons["app-lock-after-2"].isSelected, "5 minutes by default")
        waitFor(label(app, "Unlock with Face ID, Touch ID or your device passcode."))
        snapshot(app, "\(device)-light-app-lock-settings")
        // On at the next launch: the lock screen comes first.
        app.terminate()
        let again = launch(extra: ["-SHKeepAppLock"])
        waitFor(again.descendants(matching: .any)["app-lock-screen"])
        waitFor(label(again, "SocialHub is locked"))
        waitFor(again.buttons["app-lock-log-out"])
        again.buttons["app-lock-unlock"].tap()
        XCTAssertTrue(again.descendants(matching: .any)["app-lock-screen"].waitForNonExistence(timeout: 5))
        // The next launch without -SHKeepAppLock starts with the lock off again.
    }
}
