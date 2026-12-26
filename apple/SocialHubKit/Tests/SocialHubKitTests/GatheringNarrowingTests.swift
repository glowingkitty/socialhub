// The same cases as the web's gathering-filters.spec.ts.
import XCTest
@testable import SocialHubKit

final class GatheringNarrowingTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }()

    private func at(_ day: Int, _ hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    private func days(_ when: EventWhen, now: Date) -> [Int] {
        (21...28).filter { when.matches(start: at($0), end: nil, now: now, calendar: calendar) }
    }

    func testWhen() {
        let wednesday = at(23, 15)
        XCTAssertEqual(days(.today, now: wednesday), [23])
        XCTAssertEqual(days(.tomorrow, now: wednesday), [24])
        XCTAssertEqual(days(.weekend, now: wednesday), [26, 27])
        XCTAssertEqual(days(.week, now: wednesday), [23, 24, 25, 26, 27])
        XCTAssertEqual(days(.weekend, now: at(27, 9)), [27])
        XCTAssertEqual(days(.week, now: at(27, 9)), [27])
        XCTAssertTrue(EventWhen.today.matches(start: at(21), end: at(24), now: wednesday, calendar: calendar))
        XCTAssertFalse(EventWhen.today.matches(start: nil, end: nil, now: wednesday, calendar: calendar))
    }

    func testDistance() {
        let here = GeoPoint(latitude: 52.52, longitude: 13.40)
        let near = GeoPoint(latitude: 52.57, longitude: 13.40)
        XCTAssertTrue(GatheringDistance.matches(0, from: nil, to: nil))
        XCTAssertTrue(GatheringDistance.matches(10, from: here, to: near))
        XCTAssertFalse(GatheringDistance.matches(5, from: here, to: near))
        XCTAssertFalse(GatheringDistance.matches(10, from: here, to: nil))
        XCTAssertFalse(GatheringDistance.matches(10, from: nil, to: near))
        XCTAssertEqual(GatheringDistance.stops.last, 0)
    }

    func testOpenNow() {
        let wednesday = at(23, 15)
        XCTAssertTrue(SpaceNarrowing.isOpen("We 14:00-18:00", now: wednesday, calendar: calendar))
        XCTAssertFalse(SpaceNarrowing.isOpen("We 16:00-18:00", now: wednesday, calendar: calendar))
        XCTAssertFalse(SpaceNarrowing.isOpen("Open today · Community kitchen", now: wednesday, calendar: calendar))
    }

    func testHowManyAreOn() {
        XCTAssertEqual(EventNarrowing().count, 0)
        var event = EventNarrowing()
        event.when = .weekend
        event.distance = 5
        event.friends = true
        event.interested = true
        XCTAssertEqual(event.count, 4)
        var space = SpaceNarrowing()
        space.types = ["Library", "Makerspace"]
        space.open = true
        XCTAssertEqual(space.count, 3)
    }
}
