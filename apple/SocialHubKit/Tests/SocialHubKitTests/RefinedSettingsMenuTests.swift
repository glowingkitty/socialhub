// The refined settings menu matches the web (frontend/src/lib/components/RefinedSettingsMenu.tsx).
import XCTest
@testable import SocialHubKit

final class RefinedSettingsMenuTests: XCTestCase {
    func testTheOrderIsTheWebs() {
        XCTAssertEqual(RefinedSettingsMenu.Section.allCases.map(\.groups), [
            [.account, .plan, .connected],
            [.privacy, .security, .notifications],
            [.appearance, .ai, .storage, .backups],
            [.reportProblem, .legal],
        ])
    }

    /// Nothing gets lost: every page is a row of the menu or lies inside one, and only once.
    func testEveryPageCanBeReachedOnce() {
        let rows = RefinedSettingsMenu.Section.allCases.flatMap(\.groups)
        let reached = rows + rows.flatMap(RefinedSettingsMenu.inside)
        XCTAssertEqual(reached.count, SettingsGroup.allCases.count)
        XCTAssertEqual(Set(reached), Set(SettingsGroup.allCases))
        for group in SettingsGroup.allCases {
            XCTAssertNotEqual(rows.contains(group), RefinedSettingsMenu.parent(of: group) != nil, group.rawValue)
        }
    }

    func testPagesInsideOthersKeepTheirColourAndOrder() {
        XCTAssertEqual(RefinedSettingsMenu.inside(.account), [.delete])
        // Account shows Delete account itself, under "Leave".
        XCTAssertEqual(RefinedSettingsMenu.rows(.account), [])
        XCTAssertTrue(AccountPage.allCases.contains(.delete))
        XCTAssertEqual(RefinedSettingsMenu.rows(.legal), [.removal, .about])
        XCTAssertEqual(RefinedSettingsMenu.inside(.storage), [.data])
        XCTAssertEqual(RefinedSettingsMenu.inside(.legal), [.removal, .about])
        XCTAssertEqual(RefinedSettingsMenu.section(of: .delete), .you)
        XCTAssertEqual(RefinedSettingsMenu.section(of: .data), .app)
        XCTAssertEqual(RefinedSettingsMenu.section(of: .about), .help)
        XCTAssertEqual(RefinedSettingsMenu.section(of: .security), .safety)
    }

    func testTheLastBackupsDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "UTC"))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 20, hour: 1)))
        func day(_ back: Int) throws -> String {
            RefinedSettingsMenu.backupDay(try XCTUnwrap(calendar.date(byAdding: .day, value: -back, to: now)), now: now, calendar: calendar)
        }
        XCTAssertEqual(try day(0), "Today")
        // Late yesterday is yesterday, not "2 hours ago".
        XCTAssertEqual(RefinedSettingsMenu.backupDay(now.addingTimeInterval(-7_200), now: now, calendar: calendar), "Yesterday")
        #if canImport(Darwin)
        // On Linux `L10nFormat.relative` counts from the real clock, not from `now`.
        XCTAssertEqual(try day(3), "3 days ago")
        #endif
        XCTAssertTrue(try day(12).contains("Dec"))
        XCTAssertTrue(try day(12).contains("8"))
    }
}
