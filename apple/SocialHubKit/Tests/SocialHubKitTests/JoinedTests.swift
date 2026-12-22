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

    func testPastIsWhatYouWentToWereInterestedInOrHostNewestFirst() {
        var interested = event("interested", "2026-12-05T18:00:00+01:00", going: false)
        interested.interested = true
        var hosted = event("hosted", "2026-12-08T18:00:00+01:00", going: false)
        hosted.own = true
        let events = [event("older", "2026-12-01T18:00:00+01:00"), event("newer", "2026-12-12T18:00:00+01:00"),
                      event("future", "2026-12-20T18:00:00+01:00"), event("not-mine", "2026-12-11T18:00:00+01:00", going: false),
                      interested, hosted, event("newer", "2026-12-12T18:00:00+01:00")]
        XCTAssertEqual(Joined.past(events, now: now).map(\.id), ["newer", "hosted", "interested", "older"])
        var on = event("on", "2026-12-16T05:00:00+01:00")
        on.endsAt = "2026-12-16T09:00:00+01:00"
        XCTAssertFalse(Joined.isOver(on, now: now))
        XCTAssertTrue(Joined.isOver(event("done", "2026-12-16T02:00:00+01:00"), now: now))
    }

    func testAProfileSplitsAtNowUpcomingAsGivenPastNewestFirst() {
        let split = Joined.split([event("b", "2026-12-20T18:00:00+01:00"), event("old", "2026-11-01T18:00:00+01:00"),
                                  event("a", "2026-12-18T18:00:00+01:00"), event("recent", "2026-12-14T18:00:00+01:00")], now: now)
        XCTAssertEqual(split.upcoming.map(\.id), ["b", "a"])
        XCTAssertEqual(split.past.map(\.id), ["recent", "old"])
    }

    func testHistoryKeepsAnsweredEventsDropsLeftOnesAndStaysBounded() {
        let keep: (EventItem) -> Bool = { $0.going || $0.interested }
        let kept = Joined.keepHistory([], fresh: [event("went", "2026-12-01T18:00:00+01:00"), event("left", "2026-12-02T18:00:00+01:00"),
                                                  event("skip", "2026-12-03T18:00:00+01:00", going: false)], keep: keep)
        XCTAssertEqual(kept.map(\.id), ["left", "went"])
        let next = Joined.keepHistory(kept, fresh: [event("left", "2026-12-02T18:00:00+01:00", going: false),
                                                    event("new", "2026-12-20T18:00:00+01:00")], keep: keep)
        XCTAssertEqual(next.map(\.id), ["new", "went"])
        let many = (0..<(Joined.historyLimit + 5)).map { index in
            event("e\(index)", ItemDates.rfc3339(now.addingTimeInterval(Double(-index) * 3600)))
        }
        let bounded = Joined.keepHistory([], fresh: many, keep: keep)
        XCTAssertEqual(bounded.count, Joined.historyLimit)
        XCTAssertEqual(bounded.first?.id, "e0")
    }

    func testCardColumnsFollowTheAvailableWidth() {
        XCTAssertEqual(CollectionLayoutRule.cardColumns(for: 362), 1)
        XCTAssertEqual(CollectionLayoutRule.cardColumns(for: 699), 1)
        XCTAssertEqual(CollectionLayoutRule.cardColumns(for: 700), 2)
        XCTAssertEqual(CollectionLayoutRule.cardColumns(for: 792), 2)
        XCTAssertEqual(CollectionLayoutRule.cardColumns(for: 1280), 2)
        XCTAssertEqual(CollectionLayoutRule.cardColumns(for: 1300), 3)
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
