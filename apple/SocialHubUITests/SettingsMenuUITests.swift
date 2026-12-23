// Settings behind ••• (owner request 28 Nov 2026): groups with icons, one "‹ Settings" back
// button per page, every former item reachable, Delete account as the last row acting at once.
// Screenshots: <device>-light-privacy-menu (in PrivacyUITests), settings-legal and
// settings-appearance (same state ids as frontend/scripts/apple-reference.mjs).
//
// Web counterparts: frontend/tests/flows/settings-menu.spec.ts, frontend/src/lib/components/SettingsMenu.tsx
// These run on simulators only on Marco's Mac (apple/README.md), never in the cloud or on the dev server.
import XCTest

final class SettingsMenuUITests: SocialHubUITestCase {
    // Web MENU_LAYOUT order (SettingsMenu.tsx): titled cards, most used first.
    private let groups = ["account", "plan", "privacy", "security", "notifications", "appearance", "ai", "connected", "storage", "backups", "data", "report-problem", "removal", "legal", "about"]

    func testGroupsInOrderWithOneBackButton() {
        let app = launch()
        app.buttons["open-menu"].tap()
        waitFor(app.descendants(matching: .any)["demo-menu"])
        let labels = groups.map { app.buttons["settings-group-\($0)"].label }
        XCTAssertEqual(labels, ["Account and profile", "Billing", "Privacy", "Security", "Notifications", "Appearance", "AI", "Connected accounts",
                                "Storage", "Backups", "Export and import", "Report a problem", "Request removal", "Legal", "About"])
        XCTAssertEqual(app.buttons["menu-delete-account"].label, "Delete account")
        for group in groups {
            openSettingsGroup(app, group)
            XCTAssertEqual(app.buttons.matching(identifier: "settings-back").count, 1, group)
            app.buttons["settings-back"].tap()
            waitFor(app.buttons["settings-group-\(group)"])
        }
    }

    func testLocalSummariesSwitchStartsOffAndDownloads() {
        let app = launch(extra: ["-SHTestSummaryDownload"])
        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "ai")
        // A shared settings switch row: a button with the toggle trait and On/Off as its value.
        let toggle = app.buttons["local-summaries"]
        waitFor(toggle)
        XCTAssertEqual(toggle.value as? String, "Off")
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Gemma 4 E2B")).firstMatch.exists)
        snapshot(app, "\(device)-light-settings-summary-model")
        toggle.tap()
        let cancel = app.buttons["summary-model-cancel-gemma-4-e2b"]
        waitFor(cancel)
        cancel.tap()
        XCTAssertEqual(toggle.value as? String, "Off")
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
        for item in ["menu-edit-profile", "menu-verify", "reply-reminders", "appearance-theme", "appearance-palette",
                     "appearance-cards", "menu-export-data", "menu-add-contact", "Contact data recovery",
                     "menu-legal-imprint", "menu-legal-terms", "menu-legal-privacy", "menu-legal-guidelines",
                     "population", "Search this section", "Reset demo data"] {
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
