import XCTest
@testable import SocialHubKit

/// Scheduling a post says so (owner, build 14): the bar says "Scheduling", and afterwards
/// "Scheduled for today at 19:30" (web post-schedule-copy.test.ts).
final class ScheduledPostCopyTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }
    private let locale = Locale(identifier: "en_GB")

    private func date(_ day: Int, _ hour: Int, _ minute: Int, year: Int = 2026, month: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    func testTodayTomorrowAndALaterDay() {
        let now = date(23, 17, 5)
        XCTAssertEqual(ComposerCopy.scheduledFor(date(23, 19, 30), now: now, calendar: calendar, locale: locale), "Scheduled for today at 19:30")
        XCTAssertEqual(ComposerCopy.scheduledFor(date(24, 9, 0), now: now, calendar: calendar, locale: locale), "Scheduled for tomorrow at 09:00")
        let later = ComposerCopy.scheduledFor(date(27, 15, 0), now: now, calendar: calendar, locale: locale)
        XCTAssertTrue(later.hasPrefix("Scheduled for "), later)
        XCTAssertTrue(later.contains("27") && later.hasSuffix(" at 15:00"), later)
        XCTAssertFalse(later.contains("2026"), "this year's date has no year")
        XCTAssertTrue(ComposerCopy.scheduledFor(date(2, 15, 0, year: 2027, month: 1), now: now, calendar: calendar, locale: locale).contains("2027"))
    }

    func testTheBarSaysSchedulingInsteadOfSharing() {
        XCTAssertEqual(ComposerCopy.postingBar(.sending, preparing: [], media: [], scheduling: true).label, L10n.Composer.barScheduling)
        XCTAssertEqual(ComposerCopy.postingBar(.checking, preparing: [], media: [], scheduling: true).label, L10n.Composer.barScheduling)
        XCTAssertEqual(ComposerCopy.postingBar(.sending, preparing: [], media: []).label, L10n.Composer.barSharing)
    }
}
