// Settings → Security in the fixture demo (docs/specs/account-security.md): the five sections,
// the two sample devices, the sign-out confirmation, change password with "Confirm it’s you",
// the recovery key shown once, and the app lock switch (the Face ID check passes under -SHUITest).
// Screenshots: <device>-light-security-settings, -security-signout-confirm, -app-lock-settings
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

    func testSectionsAndSampleDevices() {
        let app = launch()
        openSecurity(app)
        for heading in ["Devices", "Password and passkeys", "Recovery key", "Security alerts", "App lock"] {
            waitFor(label(app, heading))
        }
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
    }

    func testRecoveryKeyIsShownOnce() {
        let app = launch()
        openSecurity(app)
        app.buttons["security-recovery-create"].tap()
        // The demo asks "Confirm it’s you" first, like the web demo (any 6-digit code).
        waitFor(app.descendants(matching: .any)["reauth-sheet"])
        waitFor(label(app, "Confirm it’s you"))
        app.buttons["reauth-send-code"].tap()
        typeText(into: app.textFields["reauth-code"], "123456")
        app.buttons["reauth-confirm"].tap()
        waitFor(app.descendants(matching: .any)["security-recovery-sheet"])
        waitFor(label(app, "Your new recovery key"))
        app.buttons["security-recovery-done"].tap()
        waitFor(label(app, "You have a recovery key."))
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
