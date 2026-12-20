// Check-in logic (docs/specs/check-ins.md), mirroring frontend/tests/checkins.spec.ts.
import Foundation
import XCTest
@testable import SocialHubKit

final class CheckinsTests: XCTestCase {
    private let now = ISO8601DateFormatter().date(from: "2026-12-27T10:00:00Z")!

    private func iso(_ offset: TimeInterval) -> String { ISO8601DateFormatter().string(from: now.addingTimeInterval(offset)) }

    private func event(_ id: String, start: TimeInterval, end: TimeInterval? = nil, going: Bool = true,
                       interested: Bool = false, parent: String? = nil) -> EventItem {
        var item = EventItem(host: nil, hostId: nil, id: id, title: id, venue: "Hall", spaceId: "", date: "", time: "",
                             image: "", description: "", category: "", attendees: [], going: going, address: "Street 1",
                             x: 0, y: 0, latitude: nil, longitude: nil)
        item.interested = interested
        item.startsAt = iso(start)
        item.endsAt = end.map(iso)
        item.parentEventId = parent
        return item
    }

    private func space(_ id: String, saved: Bool = true, lat: Double? = 52.5, lon: Double? = 13.4) -> SpaceItem {
        var item = SpaceItem(city: "Berlin", id: id, title: id, distance: "", rating: "", image: "", description: "", category: "",
                             visitors: [], saved: saved, address: "Street 1", hours: "", x: 0, y: 0)
        item.latitude = lat
        item.longitude = lon
        return item
    }

    func testWindowOpensFifteenMinutesEarlyAndClosesAtTheEnd() {
        let talk = event("talk", start: 20 * 60, end: 3600)
        XCTAssertFalse(Checkins.windowOpen(talk, now: now))
        XCTAssertTrue(Checkins.windowOpen(talk, now: now.addingTimeInterval(5 * 60)))
        XCTAssertTrue(Checkins.windowOpen(talk, now: now.addingTimeInterval(3599)))
        XCTAssertFalse(Checkins.windowOpen(talk, now: now.addingTimeInterval(3600)))
        // Without an end: three hours.
        let open = event("open", start: 0)
        XCTAssertTrue(Checkins.windowOpen(open, now: now.addingTimeInterval(2.9 * 3600)))
        XCTAssertFalse(Checkins.windowOpen(open, now: now.addingTimeInterval(3 * 3600)))
    }

    func testSubEventsCheckInToTheirParentOnce() {
        let congress = event("40c3", start: -3600, end: 8 * 3600, going: false)
        let a = event("talk-a", start: 0, end: 3600, parent: "40c3")
        let b = event("talk-b", start: 600, end: 3600, interested: true, parent: "40c3")
        XCTAssertEqual(Checkins.target(a, in: [congress, a]).id, "40c3")
        XCTAssertEqual(Checkins.offered([congress, a, b], now: now).map(\.id), ["40c3"])
        // Not joined or interested: not offered.
        XCTAssertTrue(Checkins.offered([event("x", start: 0, going: false)], now: now).isEmpty)
        XCTAssertTrue(Checkins.offered([a], now: now) { _ in true }.isEmpty)
    }

    func testWindowIsSentForEventsTheServerCannotRead() throws {
        let window = try XCTUnwrap(Checkins.window(event("e", start: 0, end: 3600)))
        XCTAssertEqual(ItemDates.date(window.startsAt), now)
        XCTAssertEqual(ItemDates.date(window.endsAt), now.addingTimeInterval(3600))
    }

    func testBannerPrefersTheEventThenANearSavedSpace() {
        var settings = Checkins.Settings()
        settings.nearby = true
        let on = event("on", start: 0, end: 3600)
        let near = GeoPoint(latitude: 52.5, longitude: 13.4)
        XCTAssertEqual(Checkins.banner(settings: settings, events: [on], spaces: [space("xhain")], event: nil, space: nil,
                                       near: near, dismissed: [], now: now), .event(on))
        XCTAssertEqual(Checkins.banner(settings: settings, events: [on], spaces: [space("xhain")], event: nil, space: nil,
                                       near: near, dismissed: ["on"], now: now), .space(space("xhain")))
        // Checked in at the event: nothing.
        XCTAssertNil(Checkins.banner(settings: settings, events: [on], spaces: [], event: .init(eventId: "on", endsAt: now.addingTimeInterval(60)),
                                     space: nil, near: nil, dismissed: [], now: now))
        // Nearby off, muted, not saved or too far: no space banner.
        var off = settings
        off.nearby = false
        XCTAssertNil(Checkins.banner(settings: off, events: [], spaces: [space("xhain")], event: nil, space: nil, near: near, dismissed: [], now: now))
        var muted = settings
        muted.muted = ["xhain"]
        XCTAssertNil(Checkins.banner(settings: muted, events: [], spaces: [space("xhain")], event: nil, space: nil, near: near, dismissed: [], now: now))
        XCTAssertNil(Checkins.banner(settings: settings, events: [], spaces: [space("xhain", saved: false)], event: nil, space: nil, near: near, dismissed: [], now: now))
        XCTAssertNil(Checkins.banner(settings: settings, events: [], spaces: [space("xhain")], event: nil, space: nil,
                                     near: GeoPoint(latitude: 52.51, longitude: 13.4), dismissed: [], now: now))
        // Check-ins off: never.
        var disabled = settings
        disabled.enabled = false
        XCTAssertNil(Checkins.banner(settings: disabled, events: [on], spaces: [], event: nil, space: nil, near: nil, dismissed: [], now: now))
    }

    func testSettingsDefaultsAreTheStrongerPrivacyOnes() {
        let settings = Checkins.Settings(.object([:]))
        XCTAssertTrue(settings.enabled)
        XCTAssertEqual(settings.audience, .met)
        XCTAssertFalse(settings.notify)
        XCTAssertFalse(settings.nearby)
        XCTAssertFalse(settings.asked)
        XCTAssertEqual(Checkins.firstAskAudience, .nobody)
    }

    func testOwnCheckinsDecode() throws {
        let event = try XCTUnwrap(Checkins.EventCheckin(.object(["event_id": .string("40c3"), "ends_at": .string(iso(3600))])))
        XCTAssertEqual(event.eventId, "40c3")
        XCTAssertEqual(event.endsAt, now.addingTimeInterval(3600))
        let space = try XCTUnwrap(Checkins.SpaceCheckin(.object(["s": .string("xhain"), "u": .number(now.timeIntervalSince1970 * 1000),
                                                                 "a": .string("close"), "n": .bool(true)])))
        XCTAssertEqual(space.audience, .close)
        XCTAssertTrue(space.notify)
        XCTAssertNil(Checkins.SpaceCheckin(.null))
    }

    func testReceivedCheckinsShowOnlyForSavedUnmutedRunningSpaces() {
        let later = now.addingTimeInterval(600)
        let received: [String: Checkins.PeerSpaceCheckin] = [
            "anna": .init(spaceId: "xhain", until: later),
            "ben": .init(spaceId: "c-base", until: later),
            "cleo": .init(spaceId: "xhain", until: now.addingTimeInterval(-1)),
            "dana": .init(spaceId: "muted", until: later),
            "eli": .init(spaceId: "xhain", until: later),
        ]
        let visible = Checkins.visible(received, saved: ["xhain", "muted"], muted: ["muted"], now: now)
        XCTAssertEqual(Checkins.bySpace(visible), ["xhain": ["anna", "eli"]])
        // A peer card entry needs exactly the two keys.
        XCTAssertNil(Checkins.PeerSpaceCheckin(.object(["s": .string("xhain"), "u": .number(1), "a": .string("met")])))
    }

    func testHereListOrdersMetFirstThenSharedInterests() {
        struct Here { var id: String; var met: Bool; var shared: Int }
        let people = [Here(id: "a", met: false, shared: 1), Here(id: "b", met: true, shared: 0),
                      Here(id: "c", met: false, shared: 3), Here(id: "d", met: true, shared: 2), Here(id: "e", met: false, shared: 1)]
        XCTAssertEqual(Checkins.orderHere(people, met: \.met, shared: \.shared).map(\.id), ["d", "b", "c", "a", "e"])
    }

    func testLiveActivityStartsUpToTwoHoursBeforeTheStartOncePerDay() {
        let later = event("later", start: 5 * 3600, end: 6 * 3600)
        XCTAssertNil(Checkins.liveWindow(later, now: now))
        // Boundaries: one second before the 2-hour lead nothing, at it the activity may start.
        let edge = event("edge", start: 2 * 3600, end: 4 * 3600)
        XCTAssertNil(Checkins.liveWindow(edge, now: now.addingTimeInterval(-1)))
        XCTAssertEqual(Checkins.liveWindow(edge, now: now)?.start, now)
        XCTAssertEqual(Checkins.liveWindow(edge, now: now)?.end, now.addingTimeInterval(4 * 3600), "never past the end")
        XCTAssertNil(Checkins.liveWindow(event("three", start: 3 * 3600, end: 12 * 3600), now: now), "4 h ahead no longer")
        let soon = event("soon", start: 90 * 60, end: 12 * 3600)
        let window = Checkins.liveWindow(soon, now: now)
        XCTAssertEqual(window?.end, now.addingTimeInterval(8 * 3600))
        XCTAssertEqual(Checkins.livePhase(soon, checkedIn: false, now: now), .upcoming)
        // "I'm here" only from 15 minutes before the start (what the server accepts).
        XCTAssertEqual(Checkins.livePhase(soon, checkedIn: false, now: now.addingTimeInterval(90 * 60 - 15 * 60 - 1)), .upcoming)
        XCTAssertEqual(Checkins.livePhase(soon, checkedIn: false, now: now.addingTimeInterval(90 * 60 - 15 * 60)), .onNow)
        XCTAssertEqual(Checkins.livePhase(soon, checkedIn: true, now: now), .checkedIn)
        XCTAssertNil(Checkins.liveWindow(soon, now: now.addingTimeInterval(12 * 3600)))
        XCTAssertEqual(Checkins.offeredOrSoon([later, soon], now: now).map(\.id), ["soon"])
        var maybe = event("maybe", start: 3600, end: 2 * 3600, going: false)
        XCTAssertTrue(Checkins.offeredOrSoon([maybe], now: now).isEmpty)
        maybe.interested = true
        XCTAssertEqual(Checkins.offeredOrSoon([maybe], now: now).map(\.id), ["maybe"])

        let today = Checkins.dismissDay(now)
        XCTAssertTrue(Checkins.mayStartLiveActivity(eventId: "soon", started: [], dismissed: [], now: now))
        XCTAssertFalse(Checkins.mayStartLiveActivity(eventId: "soon", started: ["\(today)|soon"], dismissed: [], now: now))
        XCTAssertFalse(Checkins.mayStartLiveActivity(eventId: "soon", started: [], dismissed: ["soon"], now: now))
        XCTAssertTrue(Checkins.mayStartLiveActivity(eventId: "soon", started: ["\(today)|soon"], dismissed: [],
                                                    now: now.addingTimeInterval(24 * 3600)))
    }

    /// A long event keeps its Live Activity: a fresh one follows when the last ran to its planned
    /// end (ActivityKit's 8-hour limit); a swiped away one doesn't return before that, Not now never.
    func testLongEventsGetAFreshActivityAfterTheLimitButNotAfterNotNow() {
        let long = event("long", start: 0, end: 12 * 3600)
        let first = Checkins.liveWindow(long, now: now)!
        XCTAssertEqual(first.end, now.addingTimeInterval(Checkins.liveActivityLength))
        let mark = Checkins.startedKey(eventId: "long", until: first.end, now: now)
        let later = now.addingTimeInterval(4 * 3600)
        XCTAssertFalse(Checkins.mayStartLiveActivity(eventId: "long", started: [mark], dismissed: [], now: later),
                       "still within the first activity's time")
        let nearEnd = first.end.addingTimeInterval(-Checkins.liveRenewal)
        XCTAssertTrue(Checkins.mayStartLiveActivity(eventId: "long", started: [mark], dismissed: [], now: nearEnd))
        XCTAssertFalse(Checkins.mayStartLiveActivity(eventId: "long", started: [mark], dismissed: ["long"], now: nearEnd))
        // A running activity is renewed shortly before its planned end, never past the event's end.
        XCTAssertFalse(Checkins.needsRenewal(until: first.end, eventEnd: Checkins.end(long), now: later))
        XCTAssertTrue(Checkins.needsRenewal(until: first.end, eventEnd: Checkins.end(long), now: nearEnd))
        let short = event("short", start: 0, end: 4 * 3600)
        let window = Checkins.liveWindow(short, now: now)!
        XCTAssertFalse(Checkins.needsRenewal(until: window.end, eventEnd: Checkins.end(short), now: window.end.addingTimeInterval(-60)))
        // 14:00–18:00: opening the app at any time from 12:00 to 18:00 starts it.
        let afternoon = event("afternoon", start: 2 * 3600, end: 6 * 3600)
        for hour in [0.0, 1, 2, 3, 5.9] {
            XCTAssertNotNil(Checkins.liveWindow(afternoon, now: now.addingTimeInterval(hour * 3600)), "\(hour)")
        }
        XCTAssertNil(Checkins.liveWindow(afternoon, now: now.addingTimeInterval(6 * 3600)))
    }

    func testLiveActivityPlaceAndNavigateFollowTheReminderRules() {
        var open = event("open", start: 3600, end: 3 * 3600)
        open.latitude = 52.5
        open.longitude = 13.4
        XCTAssertEqual(Checkins.livePlace(open, locked: false), "Hall")
        XCTAssertEqual(Checkins.livePlace(open, locked: true), "")
        XCTAssertEqual(Checkins.liveNavigate(open, locked: false, app: .apple, googleAppInstalled: false)?.absoluteString,
                       "maps://?daddr=52.5,13.4")
        XCTAssertEqual(Checkins.liveNavigate(open, locked: false, app: .google, googleAppInstalled: true)?.absoluteString,
                       "comgooglemaps://?daddr=52.5,13.4")
        XCTAssertNil(Checkins.liveNavigate(open, locked: true, app: .google, googleAppInstalled: true))
        var hidden = open
        hidden.addressHidden = true
        XCTAssertEqual(Checkins.livePlace(hidden, locked: false), "")
        XCTAssertNil(Checkins.liveNavigate(hidden, locked: false, app: .apple, googleAppInstalled: false))
        var friends = open
        friends.audience = .met
        XCTAssertEqual(Checkins.livePlace(friends, locked: false), "", "only public events show their place")
        let start = now.addingTimeInterval(3600)
        XCTAssertTrue(Checkins.liveTimes(start: start, end: start.addingTimeInterval(3600)).contains("–"))
    }

    func testRegionsAreTheNearestTwentySavedSpaces() {
        var settings = Checkins.Settings()
        XCTAssertTrue(Checkins.regions([space("a")], from: nil, settings: settings).isEmpty)
        settings.nearby = true
        settings.muted = ["m"]
        let spaces = (0..<30).map { space("s\($0)", lat: 52.5 + Double($0) * 0.01) }
            + [space("m"), space("unsaved", saved: false), space("nowhere", lat: nil, lon: nil)]
        let regions = Checkins.regions(Array(spaces.reversed()), from: GeoPoint(latitude: 52.5, longitude: 13.4), settings: settings)
        XCTAssertEqual(regions.count, Checkins.maxRegions)
        XCTAssertEqual(regions.first?.id, "s0")
        XCTAssertFalse(regions.contains { ["m", "unsaved", "nowhere"].contains($0.id) })
    }

    func testPushNoticeOnlyForSavedSpaces() throws {
        let until = now.addingTimeInterval(3600).timeIntervalSince1970 * 1000
        let body = Data(#"{"v":1,"from":"Anna","checkin":{"s":"xhain","t":"xHain","u":\#(until)}}"#.utf8)
        let notice = try XCTUnwrap(Checkins.notice(body, saved: ["xhain"], settings: Checkins.Settings(), now: now))
        XCTAssertEqual(notice.from, "Anna")
        XCTAssertEqual(notice.spaceTitle, "xHain")
        XCTAssertNil(Checkins.notice(body, saved: [], settings: Checkins.Settings(), now: now))
        var muted = Checkins.Settings()
        muted.muted = ["xhain"]
        XCTAssertNil(Checkins.notice(body, saved: ["xhain"], settings: muted, now: now))
        var off = Checkins.Settings()
        off.enabled = false
        XCTAssertNil(Checkins.notice(body, saved: ["xhain"], settings: off, now: now))
        XCTAssertNil(Checkins.notice(body, saved: ["xhain"], settings: Checkins.Settings(), now: now.addingTimeInterval(7200)))
        XCTAssertNil(Checkins.notice(Data("not json".utf8), saved: ["xhain"], settings: Checkins.Settings(), now: now))
    }
}
