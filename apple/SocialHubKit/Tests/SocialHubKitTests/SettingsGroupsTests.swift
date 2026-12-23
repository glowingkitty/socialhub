// Settings groups match the web (frontend/src/lib/components/SettingsMenu.tsx, tests/flows/settings-menu.spec.ts).
import XCTest
@testable import SocialHubKit

final class SettingsGroupsTests: XCTestCase {
    func testGroupsAndOrderMatchTheWeb() {
        XCTAssertEqual(SettingsGroup.allCases.map(\.label), [
            "Account and profile", "Billing", "Privacy", "Security", "Notifications", "Appearance", "AI", "Connected accounts",
            "Storage", "Backups", "Export and import", "Report a problem", "Request removal", "Legal", "About", "Delete account",
        ])
        XCTAssertEqual(SettingsMenuSection.allCases.map { $0.groups.count }, [2, 2, 4, 3, 4, 1])
        XCTAssertEqual(SettingsMenuSection.allCases.compactMap(\.title), ["Privacy and safety", "App", "Your data", "Help and legal"])
        XCTAssertEqual(SettingsGroup.allCases.filter(\.actsAtOnce), [.delete])
    }

    func testEveryIconParses() {
        for group in SettingsGroup.allCases {
            XCTAssertFalse(SVGPath.parse(group.iconPath).isEmpty, group.label)
        }
    }

    func testFormerItemsLiveInTheirGroups() {
        XCTAssertEqual(SettingsGroup.holding("menu-legal-privacy"), .legal)
        XCTAssertEqual(SettingsGroup.holding("menu-export-data"), .data)
        XCTAssertEqual(SettingsGroup.holding("Import contacts"), .data)
        XCTAssertEqual(SettingsGroup.holding("Contact data recovery"), .data)
        XCTAssertEqual(SettingsGroup.holding("menu-verify"), .privacy)
        XCTAssertEqual(SettingsGroup.holding("menu-add-passkey"), .privacy)
        XCTAssertEqual(SettingsGroup.holding("menu-sign-out"), .account)
        XCTAssertEqual(SettingsGroup.holding("reply-reminders-3"), .notifications)
        XCTAssertEqual(SettingsGroup.holding("appearance-1"), .appearance)
        XCTAssertEqual(SettingsGroup.holding("auto-download-video-cellular"), .storage)
        XCTAssertEqual(SettingsGroup.holding("Use Lagoon palette"), .appearance)
        XCTAssertEqual(SettingsGroup.holding("population-0"), .about)
        XCTAssertEqual(SettingsGroup.holding("security-change-password"), .security)
        XCTAssertEqual(SettingsGroup.holding("app-lock-switch"), .security)
        XCTAssertEqual(SettingsGroup.holding("Reset demo data"), .about)
        XCTAssertEqual(SettingsGroup.holding("removal-request-send"), .removal)
        XCTAssertEqual(SettingsGroup.holding("sensitive-content-note"), .privacy)
        XCTAssertNil(SettingsGroup.holding("menu-delete-account"))
    }
}
