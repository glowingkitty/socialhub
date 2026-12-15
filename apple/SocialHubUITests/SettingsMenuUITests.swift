// Settings behind ••• (owner request 28 Nov 2026): groups with icons, one "‹ Settings" back
// button per page, every former item reachable, Delete account as the last row acting at once.
// Screenshots: <device>-light-privacy-menu (in PrivacyUITests), settings-legal and
// settings-appearance (same state ids as frontend/scripts/apple-reference.mjs).
//
// Web counterparts: frontend/tests/flows/settings-menu.spec.ts, frontend/src/lib/components/SettingsMenu.tsx
// These run on simulators only on Marco's Mac (apple/README.md), never in the cloud or on the dev server.
import XCTest

final class SettingsMenuUITests: SocialHubUITestCase {
    private let groups = ["report-problem", "account", "plan", "privacy", "security", "notifications", "connected", "appearance", "ai", "storage", "backups", "data", "legal", "removal", "about"]

    func testGroupsInOrderWithOneBackButton() {
        let app = launch()
        app.buttons["open-menu"].tap()
        waitFor(app.descendants(matching: .any)["demo-menu"])
        let labels = groups.map { app.buttons["settings-group-\($0)"].label }
        XCTAssertEqual(labels, ["Report a problem", "Account and profile", "Billing", "Privacy and security", "Security", "Notifications and reminders", "Connected accounts", "Appearance",
                                "AI", "Storage & data", "Backups", "Data: export and import", "Legal", "Request removal of content", "About"])
        XCTAssertEqual(app.buttons["menu-delete-account"].label, "Delete account")
        for group in groups {
            openSettingsGroup(app, group)
            XCTAssertEqual(app.buttons.matching(identifier: "settings-back").count, 1, group)
            app.buttons["settings-back"].tap()
            waitFor(app.buttons["settings-group-\(group)"])
        }
    }

    func testSummaryModelChoicesAndDownloadProgress() {
        let app = launch(extra: ["-SHTestSummaryDownload"])
        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "ai")
        let off = app.buttons["summary-model-off"]
        waitFor(off)
        XCTAssertTrue(off.isSelected)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Qwen3.5 0.8B")).firstMatch.exists)
        snapshot(app, "\(device)-light-settings-summary-model")
        let download = app.buttons["summary-model-download-qwen3.5-0.8b"]
        download.tap()
        let confirm = app.buttons["confirm-ok"]
        waitFor(confirm)
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "580 MB")).firstMatch.exists)
        confirm.tap()
        let cancel = app.buttons["summary-model-cancel-qwen3.5-0.8b"]
        waitFor(cancel)
        cancel.tap()
        waitFor(download)
    }

    func testStrangerPhotoProtectionIsOnByDefault() {
        let app = launch()
        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "privacy")
        let protection = app.buttons["block-stranger-nudes"]
        waitFor(protection)
        XCTAssertEqual(protection.value as? String, "On")
        snapshot(app, "\(device)-light-settings-privacy")
        protection.tap()
        XCTAssertEqual(protection.value as? String, "Off")
        protection.tap()
        XCTAssertEqual(protection.value as? String, "On")
    }

    func testEveryFormerItemIsInItsGroup() {
        let app = launch()
        app.buttons["open-menu"].tap()
        for item in ["menu-edit-profile", "menu-verify", "reply-reminders-3", "appearance-0", "palette-0", "Use Lagoon palette",
                     "card-style-0", "menu-export-data", "menu-add-contact", "Contact data recovery",
                     "menu-legal-imprint", "menu-legal-terms", "menu-legal-privacy", "menu-legal-guidelines",
                     "population-0", "Search this section", "Reset demo data"] {
            openSettingsGroup(app, SettingsGroupID.holding(item))
            waitFor(app.buttons[item].firstMatch)
        }
        openSettingsGroup(app, "data")
        XCTAssertFalse(app.buttons["Import contacts"].exists)
    }

    func testDeleteAccountOpensItsConfirmation() {
        let app = launch()
        app.buttons["open-menu"].tap()
        tapMenuItem(app, "menu-delete-account")
        waitFor(app.descendants(matching: .any)["delete-account-sheet"])
    }

    func testSettingsScreenshots() {
        let app = launch()
        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "legal")
        snapshot(app, "\(device)-light-settings-legal")
        openSettingsGroup(app, "appearance")
        snapshot(app, "\(device)-light-settings-appearance")
    }

    func testPrivacyPolicyExplainsPublicHashMatching() {
        let app = launch()
        app.buttons["open-menu"].tap()
        tapMenuItem(app, "menu-legal-privacy")
        let policy = app.scrollViews["legal-privacy"]
        waitFor(policy)
        let statement = policy.staticTexts.containing(
            NSPredicate(format: "label CONTAINS %@", "accesses Shield by Project Arachnid")
        ).firstMatch
        for _ in 0..<18 where !statement.isHittable { policy.swipeUp() }
        XCTAssertTrue(statement.isHittable)
        waitFor(policy.staticTexts.containing(
            NSPredicate(format: "label CONTAINS %@", "Only those hashes are sent")
        ).firstMatch)
        snapshot(app, "\(device)-light-legal-privacy-csam")
    }
}
