// The composer's schedule time (web tests/unit/post-schedule.spec.ts).
import XCTest
@testable import SocialHubKit

final class PostScheduleTests: XCTestCase {
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }
    private func date(_ value: String) -> Date { ISO8601DateFormatter().date(from: value)! }

    func testTheSuggestionIsTheNextFullHourAtLeastAnHourAway() {
        XCTAssertEqual(PostSchedule.defaultTime(now: date("2026-12-23T14:20:00Z"), calendar: utc), date("2026-12-23T16:00:00Z"))
        XCTAssertEqual(PostSchedule.defaultTime(now: date("2026-12-23T14:00:00Z"), calendar: utc), date("2026-12-23T15:00:00Z"))
    }

    func testOnlyTimesMoreThanAMinuteAheadAndWithin30DaysAreUsed() {
        let now = date("2026-12-23T14:00:00Z")
        XCTAssertNil(PostSchedule.usable(now.addingTimeInterval(30), now: now))
        XCTAssertNotNil(PostSchedule.usable(now.addingTimeInterval(120), now: now))
        XCTAssertNotNil(PostSchedule.usable(now.addingTimeInterval(30 * 86_400), now: now))
        XCTAssertNil(PostSchedule.usable(now.addingTimeInterval(30 * 86_400 + 1), now: now))
    }
}

final class ScheduleCollisionTests: XCTestCase {
    private func date(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }

    func testNearbyPostsArePointedOutNeverItselfWithTheNextFreeTime() {
        let now = date("2026-12-23T10:00:00Z")
        let posts = [
            NearbyPost(id: "a", at: date("2026-12-23T15:00:00Z"), text: "Market"),
            NearbyPost(id: "b", at: date("2026-12-23T16:30:00Z"), text: "Talk"),
            NearbyPost(id: "c", at: date("2026-12-23T09:00:00Z"), text: "Published an hour ago"),
        ]
        let hit = PostSchedule.collision(at: date("2026-12-23T15:00:00Z"), posts: posts, now: now)!
        XCTAssertEqual(hit.closest.id, "a")
        XCTAssertTrue(hit.sameMinute)
        XCTAssertEqual(hit.others, 1)
        XCTAssertEqual(hit.suggestion, date("2026-12-23T18:30:00Z"))
        let moved = PostSchedule.collision(at: date("2026-12-23T15:00:00Z"), posts: posts, now: now, excluding: "a")!
        XCTAssertEqual(moved.closest.id, "b")
        XCTAssertEqual(moved.apartMinutes, 90)
        XCTAssertEqual(PostSchedule.collision(at: date("2026-12-23T10:30:00Z"), posts: posts, now: now)?.closest.id, "c")
        XCTAssertNil(PostSchedule.collision(at: date("2026-12-24T12:00:00Z"), posts: posts, now: now))
    }

    func testTheDaysLimitIsKnownWhenTheDateIsPicked() {
        let posts = (0..<10).map { NearbyPost(id: "p\($0)", at: date(String(format: "2026-12-25T%02d:00:00Z", 8 + $0)), text: "") }
        XCTAssertTrue(PostSchedule.dayFull(at: date("2026-12-25T20:00:00Z"), posts: posts, limit: 10))
        XCTAssertFalse(PostSchedule.dayFull(at: date("2026-12-25T20:00:00Z"), posts: posts, limit: 10, excluding: "p0"))
        XCTAssertFalse(PostSchedule.dayFull(at: date("2026-12-26T08:00:00Z"), posts: posts, limit: 10))
    }

    /// Time zone and clock change: the comparison is in absolute time, so a Berlin DST night
    /// changes nothing (2 hours stay 2 hours).
    func testComparisonIsInAbsoluteTimeAcrossAClockChange() {
        let now = date("2027-03-27T10:00:00Z")
        let posts = [NearbyPost(id: "a", at: date("2027-03-28T00:30:00Z"), text: "Night")]
        // 02:00 UTC is 04:00 Berlin summer time; 90 minutes after the other post either way.
        XCTAssertEqual(PostSchedule.collision(at: date("2027-03-28T02:00:00Z"), posts: posts, now: now)?.apartMinutes, 90)
    }

    func testTonightAndTomorrowAreSuggested() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        func time(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
        }
        XCTAssertEqual(PostSchedule.suggested(now: time(27, 15), calendar: calendar).tonight, time(27, 20))
        XCTAssertEqual(PostSchedule.suggested(now: time(27, 19, 56), calendar: calendar).tonight, time(27, 22))
        XCTAssertNil(PostSchedule.suggested(now: time(27, 21, 58), calendar: calendar).tonight)
        XCTAssertEqual(PostSchedule.suggested(now: time(27, 23), calendar: calendar).tomorrow, time(28, 9))
    }
}
