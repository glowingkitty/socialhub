import XCTest
@testable import SocialHubKit

/// Interested: ordering, the softer reminder, the calendar file and the people met
/// (web tests/unit/joined.spec.ts and event-people.spec.ts).
final class EventMarksTests: XCTestCase {
    private let now = ItemDates.date("2026-12-16T07:00:00+01:00")!
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    private func event(_ id: String, _ start: String, going: Bool = false, interested: Bool = false) -> EventItem {
        var item = EventItem(host: nil, hostId: nil, id: id, title: id, venue: "Hall", spaceId: "", date: "", time: "",
                             image: "", description: "", category: "", attendees: [], going: going, address: "Street 1",
                             x: 0, y: 0, latitude: nil, longitude: nil)
        item.interested = interested
        item.startsAt = start
        return item
    }

    func testInterestedEventsFollowTheGoingOnes() {
        let events = [event("maybe", "2026-12-16T18:00:00+01:00", interested: true),
                      event("later", "2026-12-20T18:00:00+01:00", going: true),
                      event("neither", "2026-12-17T18:00:00+01:00")]
        XCTAssertEqual(Joined.upcoming(events, now: now).map(\.id), ["later", "maybe"])
        XCTAssertEqual(Joined.joinedFirst(events).map(\.id), ["later", "maybe", "neither"])
    }

    func testInterestedGetsOneSofterReminderAndLeavingRemovesIt() {
        let maybe = event("maybe", "2026-12-16T18:00:00+01:00", interested: true)
        let reminders = Joined.reminders([maybe], now: now, calendar: calendar) { _ in "18:00" }
        XCTAssertEqual(reminders.map(\.kind), [.morning])
        XCTAssertTrue(reminders[0].interested)
        let going = event("maybe", "2026-12-16T18:00:00+01:00", going: true)
        XCTAssertEqual(Joined.reminders([going], now: now, calendar: calendar) { _ in "18:00" }.map(\.kind), [.morning, .soon])
        XCTAssertEqual(Joined.reminders([event("maybe", "2026-12-16T18:00:00+01:00")], now: now, calendar: calendar) { _ in "" }, [])
    }

    func testCalendarFileIsTentativeAndFreeForInterestedAndUpdatesOneEntry() {
        let base = "BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:x@socialhub.events\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n"
        let maybe = EventMarks.availability(base, interested: true, now: Date(timeIntervalSince1970: 60))
        XCTAssertTrue(maybe.contains("STATUS:TENTATIVE") && maybe.contains("TRANSP:TRANSPARENT"))
        let going = EventMarks.availability(maybe, interested: false, now: Date(timeIntervalSince1970: 120))
        XCTAssertTrue(going.contains("STATUS:CONFIRMED") && going.contains("TRANSP:OPAQUE") && going.contains("SEQUENCE:2"))
        XCTAssertFalse(going.contains("TENTATIVE"))
        XCTAssertEqual(going.components(separatedBy: "UID:").count, 2)
    }

    func testPeopleMetGoingAndInterestedComeFromTheirMarks() {
        let e = event("crafting", "2026-12-16T18:00:00+01:00")
        let marks: [String: [EventMarks.Mark]] = [
            "amina": [.init(eventId: "crafting", interested: true)],
            "lena": [.init(eventId: "crafting", interested: false), .init(eventId: "other", interested: true)],
        ]
        XCTAssertEqual(EventMarks.interested(e, marks: marks), ["amina"])
        XCTAssertEqual(EventMarks.going(e, marks: marks), ["lena"])
        XCTAssertEqual(EventMarks.parse(["i": "ignored"]), [])
        XCTAssertEqual(EventMarks.Audience.standard, .met)
    }
}
