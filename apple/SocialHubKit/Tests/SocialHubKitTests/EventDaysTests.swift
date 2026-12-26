import XCTest
@testable import SocialHubKit

final class EventDaysTests: XCTestCase {
    private let zone = TimeZone(identifier: "Europe/Berlin")!

    override func setUp() {
        L10n.use(defaults: UserDefaults(suiteName: "EventDaysTests-\(UUID().uuidString)")!)
    }

    private func at(_ value: String) -> Date { ItemDates.date(value)! }
    private func text(_ date: Date) -> String { ItemDates.rfc3339(date, timeZone: zone) }
    private func evening(_ end: String = "2026-12-05T21:00:00+01:00") -> EventDays {
        EventDays(start: at("2026-12-05T18:00:00+01:00"), end: at(end), timeZone: zone)
    }

    func testAnotherDayKeepsTheTimes() {
        var days = evening()
        days.pick(at("2026-12-12T00:00:00+01:00"))
        XCTAssertEqual(text(days.start), "2026-12-12T18:00:00+01:00")
        XCTAssertEqual(text(days.end), "2026-12-12T21:00:00+01:00")
        XCTAssertNil(days.range)
    }

    func testAnotherDayAcrossTheClockChangeKeepsTheTimes() {
        var days = evening()
        days.pick(at("2027-06-05T00:00:00+02:00"))
        XCTAssertEqual(text(days.start), "2027-06-05T18:00:00+02:00")
        XCTAssertEqual(text(days.end), "2027-06-05T21:00:00+02:00")
    }

    func testSeveralDays() {
        var days = evening()
        days.setSeveral(true)
        days.pick(at("2026-12-07T00:00:00+01:00"))
        XCTAssertEqual(text(days.start), "2026-12-05T18:00:00+01:00")
        XCTAssertEqual(text(days.end), "2026-12-07T21:00:00+01:00")
        XCTAssertTrue(days.contains(at("2026-12-06T12:00:00+01:00")))
        XCTAssertFalse(days.contains(at("2026-12-08T12:00:00+01:00")))
        XCTAssertNotNil(days.range)
        // The third tap starts again.
        days.pick(at("2026-12-09T00:00:00+01:00"))
        XCTAssertEqual(text(days.end), "2026-12-09T21:00:00+01:00")
        days.pick(at("2026-12-10T00:00:00+01:00"))
        days.setSeveral(false)
        XCTAssertEqual(text(days.end), "2026-12-09T21:00:00+01:00")
    }

    func testAnEndBeforeTheStartMeansAfterMidnight() {
        var days = evening("2026-12-05T02:00:00+01:00")
        days.settle()
        XCTAssertEqual(text(days.end), "2026-12-06T02:00:00+01:00")
        // Opened again it is still one day, so an earlier end brings it back.
        days = EventDays(start: days.start, end: days.end, timeZone: zone)
        XCTAssertFalse(days.several)
        XCTAssertFalse(days.contains(at("2026-12-06T12:00:00+01:00")))
        days.end = at("2026-12-06T23:00:00+01:00")
        days.settle()
        XCTAssertEqual(text(days.end), "2026-12-05T23:00:00+01:00")
    }

    func testALastDayCanBeAddedToAnEveningPastMidnight() {
        var days = evening("2026-12-06T01:00:00+01:00")
        days.setSeveral(true)
        days.end = at("2026-12-06T01:00:00+01:00")
        days.pick(at("2026-12-07T00:00:00+01:00"))
        XCTAssertEqual(text(days.start), "2026-12-05T18:00:00+01:00")
        XCTAssertEqual(text(days.end), "2026-12-07T01:00:00+01:00")
    }

    func testAnEventOverTwoDaysIsOpenedAsSeveral() {
        XCTAssertTrue(evening("2026-12-06T20:00:00+01:00").several)
        XCTAssertTrue(evening("2026-12-08T09:00:00+01:00").several)
        var days = evening("2026-12-08T09:00:00+01:00")
        days.settle()
        XCTAssertEqual(text(days.end), "2026-12-08T09:00:00+01:00")
    }

    func testMonths() {
        let december = MonthGrid(of: at("2026-12-05T18:00:00+01:00"), timeZone: zone)
        XCTAssertEqual(december.days.count, 31)
        XCTAssertEqual(december.blank, 1) // 1 December 2026 is a Tuesday.
        XCTAssertEqual(december.name(now: december.days[0]), "December")
        let february = december.moved(by: 2)
        XCTAssertEqual(february.days.count, 28)
        XCTAssertEqual(february.blank, 0)
        XCTAssertTrue(february.name(now: december.days[0]).contains("2027"))
        XCTAssertEqual(december.number(december.days[4]), "5")
        XCTAssertTrue(december.spoken(december.days[4]).contains("Saturday"))
    }
}
