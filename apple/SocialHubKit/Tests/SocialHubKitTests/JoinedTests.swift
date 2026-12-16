import XCTest
@testable import SocialHubKit

/// Join sync views, pinning and reminder scheduling (web tests/unit/joined.spec.ts).
final class JoinedTests: XCTestCase {
    private let now = ItemDates.date("2026-12-16T07:00:00+01:00")!
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return calendar
    }

    private func event(_ id: String, _ start: String, going: Bool = true, venue: String = "Hall") -> EventItem {
        var item = EventItem(host: nil, hostId: nil, id: id, title: id, venue: venue, spaceId: "", date: "", time: "",
                             image: "", description: "", category: "", attendees: [], going: going, address: "Street 1",
                             x: 0, y: 0, latitude: nil, longitude: nil)
        item.startsAt = start
        return item
    }

    func testUpcomingKeepsJoinedFutureEventsSoonestFirst() {
        let events = [event("later", "2026-12-20T18:00:00+01:00"), event("over", "2026-12-10T18:00:00+01:00"),
                      event("not", "2026-12-17T18:00:00+01:00", going: false), event("soon", "2026-12-17T18:00:00+01:00")]
        XCTAssertEqual(Joined.upcoming(events, now: now).map(\.id), ["soon", "later"])
        XCTAssertEqual(Joined.joinedFirst(events).map(\.id), ["over", "soon", "later", "not"])
    }

    func testSavedSpacesArePinnedThenNearestFirst() {
        func space(_ id: String, saved: Bool, _ latitude: Double) -> SpaceItem {
            SpaceItem(city: "Berlin", id: id, title: id, distance: "", rating: "", image: "", description: "", category: "",
                      visitors: [], saved: saved, address: "", interests: nil, hours: "", x: 0, y: 0,
                      latitude: latitude, longitude: 13.4)
        }
        let spaces = [space("far", saved: false, 52.6), space("near", saved: false, 52.51), space("savedFar", saved: true, 52.7)]
        let sorted = Joined.savedFirst(spaces, from: GeoPoint(latitude: 52.5, longitude: 13.4)) { space in
            space.latitude.map { GeoPoint(latitude: $0, longitude: space.longitude!) }
        }
        XCTAssertEqual(sorted.map(\.id), ["savedFar", "near", "far"])
    }

    func testRemindersAreTheMorningAndAnHourBefore() {
        let reminders = Joined.reminders([event("a", "2026-12-16T18:00:00+01:00")], now: now, calendar: calendar) { _ in "18:00" }
        XCTAssertEqual(reminders.map(\.kind), [.morning, .soon])
        XCTAssertEqual(reminders.map(\.date), [ItemDates.date("2026-12-16T08:00:00+01:00")!,
                                              ItemDates.date("2026-12-16T17:00:00+01:00")!])
        XCTAssertEqual(reminders.first?.body, "Hall")
    }

    func testAnEarlyEventGetsOnlyTheHourBeforeAndLeavingRemovesBoth() {
        let early = event("a", "2026-12-17T09:00:00+01:00")
        XCTAssertEqual(Joined.reminders([early], now: now, calendar: calendar) { _ in "" }.map(\.kind), [.soon])
        var left = early
        left.going = false
        XCTAssertTrue(Joined.reminders([left], now: now, calendar: calendar) { _ in "" }.isEmpty)
    }

    func testAPrivateOrLockedReminderShowsNoPlace() {
        var item = event("secret", "2026-12-16T18:00:00+01:00")
        item.audience = .met
        XCTAssertEqual(Joined.reminders([item], now: now, calendar: calendar) { _ in "" }.first?.body, "")
        item.audience = .everyone
        let locked = Joined.reminders([item], now: now, calendar: calendar, locked: true) { _ in "" }
        XCTAssertEqual(locked.first?.body, "")
        XCTAssertFalse(locked.first?.title.contains("secret") ?? true)
    }

    func testKnownNamesAreDeduplicatedAndStayOnDevice() {
        let defaults = UserDefaults(suiteName: "JoinedTests")!
        KnownNames(spaces: [" Hall ", "Hall", ""], events: ["Picnic"]).save(defaults: defaults)
        XCTAssertEqual(KnownNames.current(defaults: defaults), KnownNames(spaces: ["Hall"], events: ["Picnic"]))
        KnownNames.clear(defaults: defaults)
        XCTAssertEqual(KnownNames.current(defaults: defaults), KnownNames())
    }
}
