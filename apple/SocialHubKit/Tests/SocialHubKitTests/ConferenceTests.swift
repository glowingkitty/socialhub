import Foundation
import XCTest
@testable import SocialHubKit

/// docs/specs/conference-schedules.md: decoding, programme, change notices and search labels.
final class ConferenceTests: XCTestCase {
    override func tearDown() {
        L10n.override(nil)
        super.tearDown()
    }

    private func json(_ text: String) throws -> JSONValue {
        try JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))
    }

    private let conference = """
    {"id": "conf", "name": "Example Conference", "short_name": "EXC", "parent_event_id": "parent-1", "ticket_required": true,
     "timezone": "Europe/Berlin", "starts_on": "2026-12-27", "ends_on": "2026-12-30", "session_count": 3,
     "source": {"name": "Example Source", "url": "https://example.org/schedule", "licence": "CC0", "attribution": "Schedule data: Example Source"}}
    """

    private func session(_ id: String, title: String, start: String, end: String, room: String?, cancelled: Bool = false,
                         revision: Int = 0, change: String? = nil, ticket: Bool = true) -> String {
        let roomJSON = room.map { "\"\($0)\"" } ?? "null"
        return """
        {"id": "\(id)", "kind": "event", "visibility": "public", "body_access": "available",
         "item": {"title": "\(title)", "text": "About \(title)", "starts_at": "\(start)", "ends_at": "\(end)", "timezone": "Europe/Berlin",
                  "place": {"space_id": "space-1", "label": \(roomJSON), "address": "Example Street 1"}, "parent_event_id": "parent-1",
                  "ticket_required": \(ticket), "room": \(roomJSON), "track": "Hardware", "session_type": "Talk", "speakers": ["Alex Example"],
                  "cancelled": \(cancelled)},
         "listing_source": {"name": "Example Source", "url": "https://example.org/event/\(id)/"},
         "imported": {"feed_kind": "official", "revision": \(revision), "cancelled": \(cancelled),
                      "change": \(change ?? "null"), "page_url": "https://example.org/event/\(id)/"},
         "conference": \(conference), "space_id": "space-1"}
        """
    }

    func testSessionViewDecodesTheContract() throws {
        let change = """
        {"kind": "time_room", "at": "2026-12-20T10:00:00Z", "previous": {"starts_at": "2026-12-27T09:00:00Z", "ends_at": "2026-12-27T10:00:00Z", "room": "Old Room"}}
        """
        let view = try json(session("s1", title: "Open Hardware", start: "2026-12-27T10:35:00Z", end: "2026-12-27T11:35:00Z",
                                    room: "Hexenhaus", revision: 3, change: change))
        let item = try XCTUnwrap(ConferenceViews.session(view))
        XCTAssertEqual(item.parentEventId, "parent-1")
        XCTAssertEqual(item.room, "Hexenhaus")
        XCTAssertEqual(item.venue, "Hexenhaus")
        XCTAssertEqual(item.ticketRequired, true)
        XCTAssertEqual(item.cancelled, false)
        XCTAssertEqual(item.imported?.revision, 3)
        XCTAssertEqual(item.imported?.feedKind, "official")
        XCTAssertEqual(item.imported?.change?.kind, "time_room")
        XCTAssertEqual(item.imported?.change?.previousRoom, "Old Room")
        XCTAssertEqual(item.imported?.pageUrl, "https://example.org/event/s1/")
        XCTAssertEqual(item.imported?.speakers, ["Alex Example"])
        XCTAssertEqual(item.host, "Alex Example")
        XCTAssertEqual(item.conference?.label, "EXC")
        XCTAssertEqual(item.conference?.source?.attribution, "Schedule data: Example Source")
        XCTAssertEqual(item.time, "11:35–12:35", "times are the conference's, not this device's")
    }

    func testMissingKeysAreTolerated() throws {
        let view = try json("""
        {"id": "plain", "kind": "event", "body_access": "available",
         "item": {"title": "Meetup", "text": "", "starts_at": "2026-12-27T10:00:00Z", "ends_at": "2026-12-27T11:00:00Z", "timezone": "Europe/Berlin"}}
        """)
        let item = try XCTUnwrap(ItemViews.event(view, ownId: nil, hostPerson: nil, person: ItemPerson.init(id:name:)))
        XCTAssertNil(item.ticketRequired)
        XCTAssertNil(item.imported)
        XCTAssertNil(item.conference)
        XCTAssertNil(item.room)
        XCTAssertFalse(item.interested)
        XCTAssertFalse(ConferenceCopy.isTicketed(item))
        XCTAssertNil(ConferenceViews.summary(.null))
        let bare = try XCTUnwrap(ConferenceViews.summary(try json("{\"id\": \"c\"}")))
        XCTAssertEqual(bare.name, "c")
        XCTAssertEqual(bare.sessionCount, 0)
        XCTAssertNil(bare.source)
        XCTAssertEqual(bare.zone.identifier, "Europe/Berlin")
    }

    func testTicketFlagOfAnyEventAndTheEncodedPayloadKey() throws {
        let view = try json("""
        {"id": "e", "kind": "event", "body_access": "available",
         "item": {"title": "Concert", "text": "", "starts_at": "2026-12-27T19:00:00Z", "ends_at": "2026-12-27T21:00:00Z", "timezone": "Europe/Berlin", "ticket_required": true}}
        """)
        let item = try XCTUnwrap(ItemViews.event(view, ownId: nil, hostPerson: nil, person: ItemPerson.init(id:name:)))
        XCTAssertEqual(item.ticketRequired, true)
        let body = EventBody(title: "T", text: "", startsAt: "2026-12-27T19:00:00Z", endsAt: "2026-12-27T21:00:00Z",
                             timezone: "Europe/Berlin", ticketRequired: true)
        XCTAssertEqual(ItemViews.json(body)["ticket_required"].bool, true)
        let plain = EventBody(title: "T", text: "", startsAt: "a", endsAt: "b", timezone: "UTC")
        XCTAssertTrue(ItemViews.json(plain)["ticket_required"].isNull)
    }

    func testScheduleGroupsByDayThenRoomWithPendingRoomsLast() throws {
        let response = try json("""
        {"conference": \(conference), "generated_at": "2026-12-27T08:00:00Z", "sessions": [
          \(session("a", title: "Late talk", start: "2026-12-27T20:00:00Z", end: "2026-12-27T21:00:00Z", room: "Room B")),
          \(session("b", title: "Early talk", start: "2026-12-27T09:00:00Z", end: "2026-12-27T10:00:00Z", room: "Room A")),
          \(session("c", title: "No room yet", start: "2026-12-27T09:30:00Z", end: "2026-12-27T10:30:00Z", room: nil)),
          \(session("d", title: "Second talk in A", start: "2026-12-27T11:00:00Z", end: "2026-12-27T12:00:00Z", room: "Room A")),
          \(session("e", title: "Next day", start: "2026-12-28T09:00:00Z", end: "2026-12-28T10:00:00Z", room: "Room B"))]}
        """)
        let programme = ConferenceViews.programme(response)
        XCTAssertEqual(programme.sessions.count, 5)
        XCTAssertEqual(programme.conference?.parentEventId, "parent-1")
        let days = Programme.days(programme.sessions, timeZone: try XCTUnwrap(programme.conference?.zone))
        XCTAssertEqual(days.map(\.key), ["2026-12-27", "2026-12-28"])
        let first = days[0].rooms
        XCTAssertEqual(first.map(\.name), ["Room A", "Room B", nil])
        XCTAssertEqual(first[0].sessions.map(\.id), ["b", "d"])
        XCTAssertEqual(first[2].sessions.map(\.id), ["c"], "a session without a room goes under Room to be announced")
        XCTAssertEqual(days[1].rooms.map(\.name), ["Room B"])
    }

    func testDaysUseTheConferenceZoneAroundMidnight() throws {
        let late = try XCTUnwrap(ConferenceViews.session(try json(
            session("m", title: "Midnight", start: "2026-12-27T23:30:00Z", end: "2026-12-28T00:30:00Z", room: "R"))))
        let berlin = TimeZone(identifier: "Europe/Berlin")!
        XCTAssertEqual(Programme.dayKey(late.startsAt, timeZone: berlin), "2026-12-28")
        XCTAssertEqual(Programme.dayKey(late.startsAt, timeZone: TimeZone(identifier: "UTC")!), "2026-12-27")
    }

    func testCancelledSessionsStayInTheScheduleAndAreMarked() throws {
        let item = try XCTUnwrap(ConferenceViews.session(try json(
            session("x", title: "Gone", start: "2026-12-27T10:00:00Z", end: "2026-12-27T11:00:00Z", room: "R", cancelled: true, revision: 2))))
        XCTAssertEqual(item.cancelled, true)
        XCTAssertEqual(item.imported?.cancelled, true)
        let days = Programme.days([item], timeZone: TimeZone(identifier: "Europe/Berlin")!)
        XCTAssertEqual(days.first?.rooms.first?.sessions.map(\.id), ["x"])
        let banner = ConferenceChanges.banner(item, timeZone: TimeZone(identifier: "Europe/Berlin")!)
        XCTAssertEqual(banner, "Gone: Cancelled")
    }

    func testRoomPendingWhenTheFeedHasNoRoom() throws {
        let item = try XCTUnwrap(ConferenceViews.session(try json(
            session("p", title: "TBA", start: "2026-12-27T10:00:00Z", end: "2026-12-27T11:00:00Z", room: nil))))
        XCTAssertNil(item.room)
        XCTAssertEqual(item.venue, "")
        XCTAssertNil(Programme.roomName(item))
        XCTAssertEqual(L10n.Events.roomPending, "Room to be announced")
    }

    func testLocalSearchMatchesEveryWordInAnyField() throws {
        let sessions = try ["a": "Open Hardware", "b": "Quantum Basics"].map { id, title in
            try XCTUnwrap(ConferenceViews.session(try json(session(id, title: title, start: "2026-12-27T10:00:00Z",
                                                                    end: "2026-12-27T11:00:00Z", room: "Hexenhaus"))))
        }
        XCTAssertEqual(Programme.search(sessions, query: "open").map(\.id), ["a"])
        XCTAssertEqual(Programme.search(sessions, query: "hexenhaus alex").count, 2)
        XCTAssertEqual(Programme.search(sessions, query: "HARDWARE track").count, 0, "the track is searched, the word track is not in any field")
        XCTAssertEqual(Programme.search(sessions, query: "quantum open").count, 0)
        XCTAssertEqual(Programme.search(sessions, query: "  ").count, 2)
    }

    func testSearchResponseAndPathAndLabel() throws {
        XCTAssertNil(ConferenceViews.searchPath("a"))
        XCTAssertNil(ConferenceViews.searchPath("  b "))
        XCTAssertEqual(ConferenceViews.searchPath("open hw&x"), "events/search?q=open%20hw%26x&limit=20")
        let response = try json("""
        {"events": [\(session("r1", title: "Result", start: "2026-12-27T10:00:00Z", end: "2026-12-27T11:00:00Z", room: "R"))]}
        """)
        let found = ConferenceViews.searchResults(response)
        XCTAssertEqual(found.map(\.id), ["r1"])
        L10n.override("en")
        XCTAssertEqual(ConferenceCopy.resultLabel(found[0]), "At EXC · ticket required")
        var free = found[0]
        free.ticketRequired = false
        XCTAssertEqual(ConferenceCopy.resultLabel(free), "At EXC")
        L10n.override("de")
        XCTAssertEqual(ConferenceText.wasAt("x"), "Vorher: x", "Apple-only texts carry their German")
        L10n.override("en")
        var plain = found[0]
        plain.parentEventId = nil
        XCTAssertNil(ConferenceCopy.resultLabel(plain), "only sessions carry the conference label")
    }

    func testTalkInterestWording() {
        L10n.override("en")
        XCTAssertEqual(ConferenceCopy.talkInterest(names: ["Alex Example"]), "Alex is interested in this talk")
        XCTAssertEqual(ConferenceCopy.talkInterest(names: ["Alex Example", "Sam"]), "Alex and 1 other you met are interested in this talk")
        XCTAssertEqual(ConferenceCopy.talkInterest(names: ["Alex", "Sam", "Kim"]), "Alex and 2 others you met are interested in this talk")
        XCTAssertEqual(ConferenceCopy.talkInterest(names: []), "")
    }

    // MARK: Change notices

    private func marked(_ id: String, revision: Int, cancelled: Bool = false, change: String? = nil, room: String? = "Room A",
                        interested: Bool = true) throws -> EventItem {
        var item = try XCTUnwrap(ConferenceViews.session(try json(
            session(id, title: "Talk \(id)", start: "2099-12-27T10:00:00Z", end: "2099-12-27T11:00:00Z", room: room,
                    cancelled: cancelled, revision: revision, change: change))))
        item.interested = interested
        return item
    }

    func testFirstSightOnlyRemembersTheState() throws {
        let result = ConferenceChanges.check(marked: [try marked("a", revision: 4)], seen: [:])
        XCTAssertTrue(result.notices.isEmpty, "a change before the star never notifies")
        XCTAssertEqual(result.seen["a"], ConferenceSeen(revision: 4, cancelled: false))
    }

    func testMovedRoomAndCancelledAreAnnouncedOnce() throws {
        L10n.override("en")
        var seen: [String: ConferenceSeen] = ["a": ConferenceSeen(revision: 1, cancelled: false),
                                              "b": ConferenceSeen(revision: 1, cancelled: false),
                                              "c": ConferenceSeen(revision: 1, cancelled: false),
                                              "d": ConferenceSeen(revision: 1, cancelled: false)]
        let items = [
            try marked("a", revision: 2, change: "{\"kind\": \"time\", \"previous\": {}}"),
            try marked("b", revision: 2, change: "{\"kind\": \"room\", \"previous\": {\"room\": \"Old\"}}", room: "Hexenhaus"),
            try marked("c", revision: 2, change: "{\"kind\": \"time_room\", \"previous\": {}}", room: nil),
            try marked("d", revision: 1, cancelled: true),
        ]
        var result = ConferenceChanges.check(marked: items, seen: seen)
        XCTAssertEqual(result.notices.map(\.kind), [.moved, .room, .movedRoom, .cancelled])
        let time = ConferenceChanges.timeLabel(items[0])
        XCTAssertTrue(time.hasSuffix(" 11:00"), "10:00 UTC is 11:00 in Hamburg: \(time)")
        XCTAssertEqual(result.notices[0].text, "Talk a: Moved to \(time)")
        XCTAssertEqual(result.notices[1].text, "Talk b: Room changed to Hexenhaus")
        XCTAssertEqual(result.notices[2].text, "Talk c: Moved to \(time), Room to be announced")
        XCTAssertEqual(result.notices[3].text, "Talk d: Cancelled")
        seen = result.seen
        result = ConferenceChanges.check(marked: items, seen: seen)
        XCTAssertTrue(result.notices.isEmpty, "the same revision is announced once")
    }

    func testRestoredAndForgottenWhenNoLongerMarked() throws {
        let before: [String: ConferenceSeen] = ["a": ConferenceSeen(revision: 2, cancelled: true),
                                                "gone": ConferenceSeen(revision: 1, cancelled: false)]
        let result = ConferenceChanges.check(marked: [try marked("a", revision: 3, change: "{\"kind\": \"restored\"}")], seen: before)
        XCTAssertEqual(result.notices.map(\.kind), [.restored])
        XCTAssertNil(result.seen["gone"], "unstarred sessions are forgotten, a later star starts a new baseline")
    }

    func testSeededBaselineAndPersistence() throws {
        let item = try marked("a", revision: 5)
        let seeded = ConferenceChanges.seeded(item, in: [:])
        XCTAssertEqual(seeded["a"], ConferenceSeen(revision: 5, cancelled: false))
        XCTAssertEqual(ConferenceChanges.seeded(try marked("a", revision: 9), in: seeded)["a"]?.revision, 5, "an existing baseline stays")
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "ConferenceTests-\(UUID().uuidString)"))
        ConferenceChanges.save(seeded, defaults)
        XCTAssertEqual(ConferenceChanges.load(defaults), seeded)
        XCTAssertTrue(ConferenceChanges.load(UserDefaults(suiteName: "ConferenceTests-empty-\(UUID().uuidString)")!).isEmpty)
    }

    func testBannerShowsWhatChangedAndWhatItWas() throws {
        L10n.override("en")
        let change = """
        {"kind": "time_room", "previous": {"starts_at": "2026-12-27T09:00:00Z", "ends_at": "2026-12-27T10:00:00Z", "room": "Old Room"}}
        """
        let item = try marked("a", revision: 2, change: change, room: "Hexenhaus")
        let text = try XCTUnwrap(ConferenceChanges.banner(item, timeZone: TimeZone(identifier: "Europe/Berlin")!))
        XCTAssertTrue(text.hasPrefix("Talk a: Moved to "), text)
        XCTAssertTrue(text.contains(", Hexenhaus"), text)
        XCTAssertTrue(text.contains("Was: Sun 27 Dec 10:00 · Old Room"), text)
        XCTAssertNil(ConferenceChanges.banner(try marked("a", revision: 0), timeZone: .current), "no change, no banner")
    }

    func testStarredSessionsKeepTheirMarksForRemindersAndCancelledGetNone() throws {
        var item = try marked("a", revision: 0)
        item.going = true
        let now = ISO8601DateFormatter().date(from: "2099-12-20T00:00:00Z")!
        XCTAssertFalse(Joined.reminders([item], now: now, time: { _ in "10:00" }).isEmpty)
        item.cancelled = true
        XCTAssertTrue(Joined.reminders([item], now: now, time: { _ in "10:00" }).isEmpty)
        XCTAssertEqual(Joined.upcoming([item], now: now).map(\.id), ["a"], "a cancelled starred session still shows under My upcoming events")
    }

    func testPeerMarksWorkForSessionIds() throws {
        let item = try marked("s-1", revision: 0, interested: false)
        let marks: [String: [EventMarks.Mark]] = ["alex": [EventMarks.Mark(eventId: "s-1", interested: true)],
                                                  "sam": [EventMarks.Mark(eventId: "s-1", interested: false)],
                                                  "other": [EventMarks.Mark(eventId: "x", interested: true)]]
        XCTAssertEqual(EventMarks.interested(item, marks: marks), ["alex"])
        XCTAssertEqual(EventMarks.going(item, marks: marks), ["sam"])
    }

    func testVenueSpaceKindIsDecoded() {
        let venue = SpaceViews.item(["id": "v", "title": "Messe", "kind": "venue", "category": "Event venue"])
        XCTAssertEqual(venue?.kind, "venue")
        XCTAssertEqual(venue?.category, "Event venue")
        XCTAssertNil(SpaceViews.item(["id": "c", "title": "Cafe"])?.kind)
    }
}
