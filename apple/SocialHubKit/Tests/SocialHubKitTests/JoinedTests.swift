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

    func testTheRefinedListSplitsGoingAndInterested() {
        var starred = event("starred", "2026-12-18T18:00:00+01:00", going: false)
        starred.interested = true
        let groups = Joined.refinedGroups([event("going", "2026-12-17T18:00:00+01:00"), starred])
        XCTAssertEqual(groups.map(\.key), ["mine", "interested"])
        XCTAssertEqual(groups.map { $0.items.map(\.id) }, [["going"], ["starred"]])
        XCTAssertEqual(Joined.refinedGroups([starred]).map(\.key), ["interested"])
        XCTAssertTrue(Joined.refinedGroups([]).isEmpty)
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

    /// "18:00" in the test's time zone.
    private func clock(_ date: Date) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    func testRemindersAreTheMorningAndAnHourBefore() {
        let reminders = Joined.reminders([event("a", "2026-12-16T18:00:00+01:00")], now: now, calendar: calendar, time: clock)
        XCTAssertEqual(reminders.map(\.kind), [.morning, .soon])
        XCTAssertEqual(reminders.map(\.date), [ItemDates.date("2026-12-16T08:00:00+01:00")!,
                                              ItemDates.date("2026-12-16T17:00:00+01:00")!])
    }

    /// The short part in the title, the event and its times in the body (web event-reminders.ts).
    func testReminderTitleHasTheWhenAndPlaceAndTheBodyTheEvent() {
        let reminders = Joined.reminders([event("a", "2026-12-16T18:00:00+01:00")], now: now, calendar: calendar, time: clock)
        XCTAssertEqual(reminders.map(\.title), ["Today 18:00 · Hall", "In 1 hour · Hall"])
        // Without an end the event counts as three hours.
        XCTAssertEqual(reminders.map(\.body), ["a", "a · 18:00–21:00"])

        var interested = event("a", "2026-12-16T18:00:00+01:00", going: false)
        interested.interested = true
        XCTAssertEqual(Joined.reminders([interested], now: now, calendar: calendar, time: clock).map(\.body), ["If you want to go: a"])

        let nowhere = event("a", "2026-12-16T18:00:00+01:00", venue: "")
        XCTAssertEqual(Joined.reminders([nowhere], now: now, calendar: calendar, time: clock).last?.title, "In 1 hour")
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
        XCTAssertEqual(Joined.reminders([item], now: now, calendar: calendar, time: clock).first?.title, "Today 18:00")
        item.audience = .everyone
        let locked = Joined.reminders([item], now: now, calendar: calendar, locked: true, time: clock)
        XCTAssertEqual(locked.map(\.title), ["Today 18:00", "In 1 hour"])
        XCTAssertFalse(locked.contains { $0.title.contains("secret") || $0.body.contains("secret") || $0.title.contains("Hall") })
    }

    func testKnownNamesAreDeduplicatedAndStayOnDevice() {
        let defaults = UserDefaults(suiteName: "JoinedTests")!
        KnownNames(spaces: [" Hall ", "Hall", ""], events: ["Picnic"]).save(defaults: defaults)
        XCTAssertEqual(KnownNames.current(defaults: defaults), KnownNames(spaces: ["Hall"], events: ["Picnic"]))
        KnownNames.clear(defaults: defaults)
        XCTAssertEqual(KnownNames.current(defaults: defaults), KnownNames())
    }
}
