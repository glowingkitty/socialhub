// Device-owned chat history (docs/specs/chat-history.md) in the fixture demo: Settings → Storage &
// data → Chat history with a backup file and its backup key shown once (the last 4 characters
// confirm it), opt-in cloud backup with its size against the cap and the "Turn off and delete"
// confirmation, approving a new iPad by its code, bringing history to this device from another
// device (the code, then the demo's other device approves), the chat list banner after signing in
// on a new device (`-SHHistorySetupDue`), and the native media cap chips. The demo's stand-in is
// DemoHistory in the kit. Restoring from a file needs the system file picker, which XCUITest
// doesn't drive; the kit's DemoHistoryTests cover the restore with right and wrong keys.
// Named screenshots: settings-chat-history, chat-history-key, chat-history-setup,
// chat-history-code, chats-history-banner (web states of the same names in
// frontend/scripts/apple-reference.mjs).
//
// Web counterparts: frontend/tests/flows/chat-history.spec.ts,
// frontend/tests/components/chat-history-previews.spec.ts
// Written but unrun: Apple tests are not run on the Mac (owner rule, 28 Nov 2026); listed in
// apple/README.md "Written but unrun".
import XCTest

final class ChatHistoryUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func openStorage(_ app: XCUIApplication) {
        app.buttons["open-menu"].tap()
        waitFor(any(app, "demo-menu"))
        openSettingsGroup(app, "backups")
        waitFor(any(app, "chat-history-settings"))
    }

    /// Scrolls the settings menu until the element can be tapped.
    private func reveal(_ app: XCUIApplication, _ element: XCUIElement, down: Bool = true) {
        let menu = any(app, "demo-menu")
        for _ in 0..<8 where !element.isHittable {
            if down { menu.swipeUp(velocity: .slow) } else { menu.swipeDown(velocity: .slow) }
        }
    }

    func testBackupFileKeyCloudBackupAndANewDevice() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats")
            openStorage(app)
            waitFor(app.staticTexts["Chat history"])
            XCTAssertEqual(any(app, "history-file-line").label, "No backup file yet.")
            XCTAssertEqual(any(app, "history-device-kept").label, "This device keeps your history. It is never removed to free space.")
            snapshot(app, "\(device)-\(appearance)-settings-chat-history")

            // The key is shown once and must be confirmed before the file is made.
            app.buttons["history-file-make"].tap()
            let key = any(app, "history-key")
            waitFor(key)
            let text = (key.value as? String) ?? ""
            XCTAssertEqual(text.count, 43, "a 256-bit key in base64url")
            let done = app.buttons["history-key-done"]
            XCTAssertFalse(done.isEnabled)
            let confirm = app.textFields["history-key-confirm"]
            confirm.tap()
            confirm.typeText(String(text.suffix(4)))
            snapshot(app, "\(device)-\(appearance)-chat-history-key")
            XCTAssertTrue(done.isEnabled)
            done.tap()
            // The file goes to the system (skipped under UI tests); then the question.
            waitFor(app.buttons["history-saved-yes"])
            app.buttons["history-saved-yes"].tap()
            waitFor(app.staticTexts["Last backup file: today"])

            // Cloud backup is opt-in, uses the same key and shows its size against the cap.
            // A switch row (toggle trait): XCUITest sees a switch, not a button.
            let cloud = any(app, "history-cloud-switch")
            reveal(app, cloud)
            XCTAssertEqual(cloud.value as? String, "Off")
            cloud.tap()
            waitFor(app.staticTexts["Cloud backup saved."])
            XCTAssertEqual(cloud.value as? String, "On")
            let line = any(app, "history-cloud-line")
            waitFor(line)
            XCTAssertTrue(line.label.hasPrefix("Last cloud backup: today · "), line.label)
            cloud.tap()
            waitFor(app.buttons["history-off-confirm"])
            app.buttons["history-off-confirm"].tap()
            XCTAssertTrue(line.waitForNonExistence(timeout: 3))
            XCTAssertEqual(cloud.value as? String, "Off")

            // A new iPad asks; the code here must match the one on the iPad.
            let approve = app.buttons["history-approve-demo-transfer-ipad"]
            reveal(app, approve)
            waitFor(approve)
            XCTAssertEqual(approve.label, "Send history to the iPad, code 482 913")
            approve.tap()
            waitFor(app.staticTexts["History sent to the iPad."])
            waitFor(any(app, "history-devices-none"))
            app.terminate()
        }
    }

    func testBringingHistoryToThisDeviceFromAnotherDevice() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats")
            openStorage(app)
            let bring = app.buttons["history-bring-here"]
            reveal(app, bring)
            bring.tap()
            waitFor(any(app, "history-setup-file"))
            XCTAssertTrue(any(app, "history-setup-skip").exists)
            snapshot(app, "\(device)-\(appearance)-chat-history-setup")
            any(app, "history-setup-transfer").tap()
            let code = any(app, "history-setup-code")
            waitFor(code)
            XCTAssertEqual(code.label, "Code 305 771")
            snapshot(app, "\(device)-\(appearance)-chat-history-code")
            // The demo's other device approves; the history arrives and the dialog closes.
            waitFor(app.staticTexts["128 messages moved to this device."], timeout: 15)
            XCTAssertTrue(code.waitForNonExistence(timeout: 3))
            app.terminate()
        }
    }

    func testTheChatListOffersTheHistoryOnceAfterSigningInOnANewDevice() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats", extra: ["-SHHistorySetupDue"])
            let banner = any(app, "history-banner")
            waitFor(banner)
            XCTAssertEqual(any(app, "history-banner-text").label, "Bring your chat history to this device from another device or a backup.")
            XCTAssertEqual(app.buttons["history-banner-close"].label, "Close chat history banner")
            snapshot(app, "\(device)-\(appearance)-chats-history-banner")
            app.buttons["history-banner-choose"].tap()
            waitFor(any(app, "history-setup-skip"))
            any(app, "history-setup-skip").tap()
            XCTAssertTrue(any(app, "history-setup").waitForNonExistence(timeout: 3))
            XCTAssertFalse(banner.exists, "chosen once, the banner is done")
            app.terminate()
        }
    }

    func testTheMediaCapStartsAtTenGigabytes() {
        let app = launch(appearance: "light", section: "chats", extra: ["-SHMediaSyncPreview"])
        app.buttons["open-menu"].tap()
        waitFor(any(app, "demo-menu"))
        openSettingsGroup(app, "storage")
        // A row with the size; the sizes open in a sheet, the note sits under "Learn more".
        let row = app.buttons["media-cap-row"]
        reveal(app, row)
        XCTAssertEqual(row.value as? String, "10 GB", "10 GB to start")
        row.tap()
        let ten = app.buttons["media-cap-10"]
        waitFor(ten)
        XCTAssertTrue(ten.isSelected)
        app.buttons["media-cap-5"].tap()
        XCTAssertTrue(app.buttons["media-cap-5"].waitForNonExistence(timeout: 3), "choosing closes the sheet")
        XCTAssertEqual(row.value as? String, "5 GB")
        row.tap()
        app.buttons["media-cap-10"].tap()
        closeSettingsSheet(app)
        openSettingsSheet(app, "storage-device-more")
        XCTAssertEqual(any(app, "media-cap-note").label,
                       "When it’s full, the oldest photos, videos, voice messages and files are removed from this device first. Your messages always stay.")
        app.terminate()
    }
}
