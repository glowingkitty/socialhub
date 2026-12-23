// "Your scheduled post" (web tests/flows/scheduled-own-posts.spec.ts).
import XCTest
@testable import SocialHubKit

final class ScheduledPostsTests: XCTestCase {
    private func date(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }
    private var berlin: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    func testOnlyWaitingPostsSoonestFirst() {
        let now = date("2026-12-23T10:00:00Z")
        let items = [
            ScheduledItem(id: "later", chatId: nil, due: date("2026-12-25T09:00:00Z"), text: "later"),
            ScheduledItem(id: "soon", chatId: nil, due: date("2026-12-23T18:30:00Z"), text: "soon"),
            ScheduledItem(id: "message", chatId: "c1", due: date("2026-12-23T12:00:00Z"), text: "a chat message"),
            ScheduledItem(id: "past", chatId: nil, due: date("2026-12-23T09:00:00Z"), text: "gone out"),
            ScheduledItem(id: "failed", chatId: nil, due: date("2026-12-24T09:00:00Z"), status: .failed, text: "failed"),
        ]
        XCTAssertEqual(ScheduledPosts.upcoming(items, now: now).map(\.id), ["soon", "later"])
    }

    func testTodayTomorrowAndADayInTheLocalTimeZone() {
        let locale = Locale(identifier: "en_US_POSIX")
        let now = date("2026-12-23T10:00:00Z")
        XCTAssertTrue(ScheduledPosts.when(date("2026-12-23T18:30:00Z"), now: now, calendar: berlin, locale: locale).hasPrefix("Today at "))
        XCTAssertTrue(ScheduledPosts.when(date("2026-12-24T08:00:00Z"), now: now, calendar: berlin, locale: locale).hasPrefix("Tomorrow at "))
        // 23:30 UTC on the 24th is already the 25th in Berlin.
        let day = ScheduledPosts.when(date("2026-12-24T23:30:00Z"), now: now, calendar: berlin, locale: locale)
        XCTAssertFalse(day.hasPrefix("Tomorrow"))
        XCTAssertTrue(day.contains("25"), day)
    }
}
