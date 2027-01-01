// "Where did you meet?" default, hint, linking, target and picker ranking (docs/specs/met-default.md),
// mirroring frontend/tests/unit/met-default.spec.ts. Written, not run on this host (no Swift toolchain).
import Foundation
import XCTest
@testable import SocialHubKit

final class MetDefaultTests: XCTestCase {
    private func at(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }
    private var now: Date { at("2026-12-28T15:00:00Z") }

    private func space(_ id: String, _ title: String, category: String, saved: Bool, lat: Double, lon: Double,
                       address: String = "", city: String? = nil, kind: String? = nil) -> SpaceItem {
        var item = SpaceItem(city: city, id: id, title: title, distance: "", rating: "", image: "", description: "", category: category,
                             visitors: [], saved: saved, address: address, hours: "", x: 0, y: 0)
        item.latitude = lat
        item.longitude = lon
        item.kind = kind
        return item
    }

    private func event(_ id: String, _ title: String, _ start: String, _ end: String, spaceId: String = "ccl", going: Bool = false,
                       interested: Bool = false, parent: String? = nil, audience: ItemAudience? = nil, cancelled: Bool? = nil) -> EventItem {
        var item = EventItem(host: nil, hostId: nil, id: id, title: title, venue: "CCL", spaceId: spaceId, date: "", time: "",
                             image: "", description: "", category: "", attendees: [], going: going, address: "Sachsen-Platz 1",
                             x: 0, y: 0, latitude: 51.3961, longitude: 12.3986)
        item.interested = interested
        item.startsAt = start
        item.endsAt = end
        item.parentEventId = parent
        item.audience = audience
        item.cancelled = cancelled
        return item
    }

    private var xhain: SpaceItem {
        space("xhain", "xHain hack+makespace", category: "Hackerspace", saved: true, lat: 52.5132, lon: 13.4537,
              address: "Grünberger Straße 16", city: "Berlin")
    }
    private var ccl: SpaceItem { space("ccl", "CCL Leipzig", category: "Venue", saved: false, lat: 51.3961, lon: 12.3986, kind: "venue") }
    private var spaces: [SpaceItem] { [xhain, ccl] }
    private var congress: EventItem { event("40c3", "40C3", "2026-12-27T00:00:00Z", "2026-12-31T00:00:00Z") }

    private func input(events: [EventItem] = [], ownEvent: Checkins.EventCheckin? = nil, ownSpace: Checkins.SpaceCheckin? = nil,
                       position: GeoPoint? = nil, hint: MetHint? = nil, now: Date? = nil) -> MetDefault.Input {
        MetDefault.Input(now: now ?? self.now, events: events, spaces: spaces, ownEvent: ownEvent, ownSpace: ownSpace,
                         position: position, hint: hint)
    }

    // MARK: Default order

    func testCheckedInEventBeatsEverythingElse() {
        let joinedOther = event("meetup", "Meetup", "2026-12-28T14:00:00Z", "2026-12-28T17:00:00Z", spaceId: "xhain", going: true)
        let found = MetDefault.defaultPlace(input(
            events: [congress, joinedOther], ownEvent: Checkins.EventCheckin(eventId: "40c3", endsAt: at("2026-12-31T00:00:00Z")),
            position: GeoPoint(latitude: 52.5132, longitude: 13.4537), hint: MetHint(kind: .space, id: "xhain")))
        XCTAssertEqual(found?.reason, .checkin)
        XCTAssertEqual(found?.place.name, "40C3")
        XCTAssertEqual(found?.place.eventId, "40c3")
        XCTAssertEqual(found?.place.spaceId, "ccl")
    }

    func testCheckedInSpaceAndEndedCheckinsDoNotCount() {
        let own = Checkins.SpaceCheckin(spaceId: "xhain", until: now.addingTimeInterval(60), audience: .met, notify: false)
        let found = MetDefault.defaultPlace(input(ownSpace: own))
        XCTAssertEqual(found?.place.name, "xHain hack+makespace")
        XCTAssertEqual(found?.place.spaceId, "xhain")
        let ended = Checkins.SpaceCheckin(spaceId: "xhain", until: now.addingTimeInterval(-1), audience: .met, notify: false)
        XCTAssertNil(MetDefault.defaultPlace(input(ownSpace: ended)))
        let endedEvent = Checkins.EventCheckin(eventId: "40c3", endsAt: at("2026-12-28T14:00:00Z"))
        XCTAssertNil(MetDefault.defaultPlace(input(events: [congress], ownEvent: endedEvent)))
    }

    func testJoinedOrInterestedEventOnNowATalkCountsForItsConference() {
        var joined = congress
        joined.going = true
        let found = MetDefault.defaultPlace(input(events: [joined]))
        XCTAssertEqual(found?.reason, .joined)
        XCTAssertEqual(found?.place.eventId, "40c3")
        XCTAssertEqual(found?.place.spaceId, "ccl")
        let talk = event("talk", "Talk", "2026-12-28T10:00:00Z", "2026-12-28T11:00:00Z", interested: true, parent: "40c3")
        XCTAssertEqual(MetDefault.defaultPlace(input(events: [congress, talk], now: at("2026-12-28T10:30:00Z")))?.place.eventId, "40c3")
        XCTAssertNil(MetDefault.defaultPlace(input(events: [congress])))
        XCTAssertNil(MetDefault.defaultPlace(input(events: [joined], now: at("2027-01-02T00:00:00Z"))))
    }

    func testJoinedBeatsCodeAndNearSavedSpace() {
        let joined = event("meetup", "Meetup", "2026-12-28T14:00:00Z", "2026-12-28T17:00:00Z", going: true)
        let found = MetDefault.defaultPlace(input(events: [joined], position: GeoPoint(latitude: 52.5132, longitude: 13.4537),
                                                  hint: MetHint(kind: .space, id: "xhain")))
        XCTAssertEqual(found?.place.eventId, "meetup")
    }

    func testTheCodesEventOrSpaceWhenNothingOfYourOwnApplies() {
        let eventHint = MetDefault.defaultPlace(input(events: [congress], hint: MetHint(kind: .event, id: "40c3")))
        XCTAssertEqual(eventHint?.reason, .code)
        XCTAssertEqual(eventHint?.place.eventId, "40c3")
        let spaceHint = MetDefault.defaultPlace(input(hint: MetHint(kind: .space, id: "xhain")))
        XCTAssertEqual(spaceHint?.reason, .code)
        XCTAssertEqual(spaceHint?.place.spaceId, "xhain")
        XCTAssertNil(MetDefault.defaultPlace(input(hint: MetHint(kind: .event, id: "unknown"))))
    }

    func testASavedSpaceTheDeviceIsNearNeverAnUnsavedOneOrOneFarAway() {
        let near = MetDefault.defaultPlace(input(position: GeoPoint(latitude: 52.51325, longitude: 13.4538)))
        XCTAssertEqual(near?.reason, .near)
        XCTAssertEqual(near?.place.spaceId, "xhain")
        XCTAssertNil(MetDefault.defaultPlace(input(position: GeoPoint(latitude: 51.3961, longitude: 12.3986))))
        XCTAssertNil(MetDefault.defaultPlace(input(position: GeoPoint(latitude: 52.53, longitude: 13.4))))
        XCTAssertNil(MetDefault.defaultPlace(input(position: nil)))
    }

    // MARK: Hint

    func testTheCodeNamesOnlyAPublicEventOrSpace() {
        var joined = congress
        joined.going = true
        XCTAssertEqual(MetDefault.hintForOwnCode(input(events: [joined])), MetHint(kind: .event, id: "40c3"))
        var invited = joined
        invited.audience = .invited
        XCTAssertNil(MetDefault.hintForOwnCode(input(events: [invited])))
        XCTAssertNil(MetDefault.hintForOwnCode(input()))
        let checkedIn = Checkins.SpaceCheckin(spaceId: "xhain", until: now.addingTimeInterval(1), audience: .nobody, notify: false)
        XCTAssertEqual(MetDefault.hintForOwnCode(input(ownSpace: checkedIn)), MetHint(kind: .space, id: "xhain"))
        // The position never decides what the code names.
        XCTAssertNil(MetDefault.hintForOwnCode(input(position: GeoPoint(latitude: 52.51325, longitude: 13.4538))))
    }

    /// docs/specs/lockdown.md LD-5.
    func testLockdownSuggestsAndNamesNoPlace() {
        var joined = congress
        joined.going = true
        let checkedIn = Checkins.SpaceCheckin(spaceId: "xhain", until: now.addingTimeInterval(1), audience: .nobody, notify: false)
        for open in [input(events: [joined]), input(ownSpace: checkedIn),
                     input(events: [joined], hint: MetHint(kind: .event, id: "40c3")),
                     input(position: GeoPoint(latitude: 52.51325, longitude: 13.4538))] {
            XCTAssertNotNil(MetDefault.defaultPlace(open))
            var locked = open
            locked.off = true
            XCTAssertNil(MetDefault.defaultPlace(locked))
            XCTAssertNil(MetDefault.hintForOwnCode(locked))
        }
    }

    func testHintEncodingAndTheCodeFragment() {
        XCTAssertEqual(MetDefault.encodeHint(MetHint(kind: .event, id: "40c3")), "e.40c3")
        XCTAssertEqual(MetDefault.parseHint(MetDefault.encodeHint(MetHint(kind: .event, id: "40c3"))), MetHint(kind: .event, id: "40c3"))
        XCTAssertEqual(MetDefault.parseHint("s.xhain"), MetHint(kind: .space, id: "xhain"))
        XCTAssertNil(MetDefault.parseHint("x.1"))
        XCTAssertNil(MetDefault.parseHint("e.<script>"))
        XCTAssertNil(MetDefault.parseHint(nil))
        XCTAssertNil(MetDefault.encodeHint(MetHint(kind: .space, id: "bad id")))
        let token = "v1.abc.1700000000." + String(repeating: "a", count: 64) + "." + String(repeating: "B", count: 43)
        let text = ConnectionQR.text(token: token, username: "river_jo", met: "e.40c3")
        XCTAssertEqual(text, "\(token)#u=river_jo&m=e.40c3")
        XCTAssertEqual(ConnectionQR.parse(text)?.met, "e.40c3")
        XCTAssertEqual(ConnectionQR.parse(ConnectionQR.url(token: token, username: "river_jo", met: "s.xhain"))?.met, "s.xhain")
        XCTAssertNil(ConnectionQR.parse("\(token)#m=x.1")?.met)
        XCTAssertNil(ConnectionQR.parse(ConnectionQR.text(token: token, username: "river_jo"))?.met)
        // A place they chose themselves: the public one by id, any other only as "chosen", never its name.
        XCTAssertEqual(ConnectionQR.parse(ConnectionQR.url(token: token, username: "", met: "s.xhain", picked: true)),
                       ConnectionQR.Code(token: token, username: "", met: "s.xhain", picked: true))
        XCTAssertEqual(ConnectionQR.url(token: token, username: "", picked: true).components(separatedBy: "#c=\(token)").last, "&p=1")
    }

    func testYourOwnChoiceCountsForTheEveningUntilTheCheckinChangesAndOnlyPublicPlacesGoIntoTheCode() {
        let cafe = MeetingPlace(name: "Café Kreuzberg", latitude: 52.5, longitude: 13.4, source: "search")
        let end = MetDefault.endOfEvening(now)
        XCTAssertGreaterThan(end, now)
        XCTAssertLessThanOrEqual(end.timeIntervalSince(now), 25 * 3_600)
        let pick = MetDefault.OwnPick(place: cafe, since: now, until: end, checkin: "")
        XCTAssertTrue(pick.counts(at: now.addingTimeInterval(1), checkin: ""))
        XCTAssertFalse(pick.counts(at: end, checkin: ""))
        XCTAssertFalse(pick.counts(at: now.addingTimeInterval(1), checkin: "s.xhain"))
        // Someone who scanned in that time gets it, also when this device hears of it the next day.
        XCTAssertEqual(pick.place(forConnectionAt: now.addingTimeInterval(5)), cafe)
        XCTAssertNil(pick.place(forConnectionAt: now.addingTimeInterval(-3_600)))
        XCTAssertNil(MetDefault.publicHint(cafe, events: [congress], spaces: spaces))
        let invited = event("40c3", "40C3", "2026-12-27T00:00:00Z", "2026-12-31T00:00:00Z", audience: .invited)
        XCTAssertNil(MetDefault.publicHint(MeetingPlace(name: "40C3", eventId: "40c3"), events: [invited], spaces: spaces))
        XCTAssertEqual(MetDefault.publicHint(MeetingPlace(name: "xHain", spaceId: "xhain"), events: [], spaces: spaces), MetHint(kind: .space, id: "xhain"))
    }

    // MARK: Linking and target

    func testAMapPlaceThatIsASpaceByNameAndSpotGetsItsLinkOthersStay() {
        let osm = MeetingPlace(name: "xHain Hack+Makespace", latitude: 52.51321, longitude: 13.45371, source: "nearby", osmId: "node/1")
        var linked = osm
        linked.spaceId = "xhain"
        XCTAssertEqual(MetDefault.link(osm, spaces: spaces), linked)
        var farAway = osm
        farAway.latitude = 52.52
        farAway.longitude = 13.4
        XCTAssertEqual(MetDefault.link(farAway, spaces: spaces), farAway)
        var otherName = osm
        otherName.name = "Café Kreuzberg"
        XCTAssertEqual(MetDefault.link(otherName, spaces: spaces), otherName)
        var already = osm
        already.eventId = "40c3"
        XCTAssertEqual(MetDefault.link(already, spaces: spaces), already)
    }

    func testMetTargetIsTheEventElseTheSpaceOnlyWhenThisDeviceListsIt() {
        let events = [congress]
        XCTAssertEqual(MetDefault.target(MeetingPlace(name: "40C3", source: "nearby", spaceId: "ccl", eventId: "40c3"), events: events, spaces: spaces),
                       MetTarget(kind: .event, id: "40c3"))
        XCTAssertEqual(MetDefault.target(MeetingPlace(name: "xHain", source: "nearby", spaceId: "xhain"), events: events, spaces: spaces),
                       MetTarget(kind: .space, id: "xhain"))
        XCTAssertNil(MetDefault.target(MeetingPlace(name: "Gone", source: "nearby", eventId: "gone"), events: events, spaces: spaces))
        XCTAssertEqual(MetDefault.target(MeetingPlace(name: "xhain hack+makespace", latitude: 52.5132, longitude: 13.4537, source: "search"),
                                         events: events, spaces: spaces), MetTarget(kind: .space, id: "xhain"))
        XCTAssertNil(MetDefault.target(nil, events: events, spaces: spaces))
    }

    func testTheMeetingPlaceKeepsItsLinksThroughTheCoreForm() {
        var draft = ContactDraft()
        draft.name = "Ari"
        draft.meetingPlace = MeetingPlace(name: "40C3", latitude: 51.3961, longitude: 12.3986, source: "nearby", spaceId: "ccl", eventId: "40c3")
        let form = LiveContactMap.coreForm(draft, existing: nil)
        XCTAssertEqual(form["met"]["space_id"].string, "ccl")
        XCTAssertEqual(form["met"]["event_id"].string, "40c3")
        let back = LiveContactMap.meetingPlace(form["met"])
        XCTAssertEqual(back?.spaceId, "ccl")
        XCTAssertEqual(back?.eventId, "40c3")
    }

    // MARK: Picker ranking

    func testNearbySocialHubEntriesFirstEventsOnNowBeforeSpacesThenByDistance() {
        let here = GeoPoint(latitude: 51.3961, longitude: 12.3986)
        let nearby = space("nearby-space", "Nearby space", category: "Hackerspace", saved: true, lat: 51.3965, lon: 12.3990)
        let entries = MetDefault.rankEntries(query: "", position: here, now: now, events: [congress], spaces: [xhain, ccl, nearby])
        XCTAssertEqual(entries.map(\.place.name), ["40C3", "CCL Leipzig", "Nearby space"])
        XCTAssertEqual(entries[0].kind, .event)
        XCTAssertEqual(entries[0].label, L10n.Places.gatheringNow)
        XCTAssertEqual(entries[0].tier, 0)
        XCTAssertFalse(entries.contains { $0.place.spaceId == "xhain" })
        let over = MetDefault.rankEntries(query: "", position: here, now: at("2027-01-03T00:00:00Z"), events: [congress], spaces: [])
        XCTAssertEqual(over, [])
        XCTAssertEqual(MetDefault.rankEntries(query: "40c3", position: here, now: at("2027-01-03T00:00:00Z"), events: [congress], spaces: []).count, 1)
    }

    func testSearchMatchesNameVenueAndAddressExactAndPrefixFirstNoPositionNeeded() {
        var cafe = xhain
        cafe.id = "x2"
        cafe.title = "Hacker Café"
        cafe.latitude = 52.5
        cafe.longitude = 13.4
        let all = [xhain, cafe, ccl]
        func names(_ query: String) -> [String] {
            MetDefault.rankEntries(query: query, now: now, events: [congress], spaces: all).map(\.place.name)
        }
        XCTAssertEqual(names("xhain"), ["xHain hack+makespace"])
        XCTAssertEqual(names("hack"), ["Hacker Café", "xHain hack+makespace"])
        XCTAssertEqual(names("40C3"), ["40C3"])
        XCTAssertEqual(names("ccl"), ["CCL Leipzig", "40C3"])
        XCTAssertEqual(names("Grünberger"), ["Hacker Café", "xHain hack+makespace"])
        XCTAssertEqual(names("grunberger"), ["Hacker Café", "xHain hack+makespace"])
        XCTAssertEqual(names("nothing like it"), [])
        var sub = congress
        sub.id = "s"
        sub.parentEventId = "40c3"
        var cancelled = congress
        cancelled.id = "c"
        cancelled.cancelled = true
        XCTAssertEqual(MetDefault.rankEntries(query: "40C3", now: now, events: [cancelled, sub], spaces: []), [])
    }

    func testMapResultsComeBelowTheOneThatIsAListedSpaceIsDropped() {
        let entries = MetDefault.rankEntries(query: "xhain", now: now, events: [], spaces: spaces)
        let found = [
            MeetingPlace(name: "xHain hack+makespace", latitude: 52.51321, longitude: 13.45371, source: "search"),
            MeetingPlace(name: "Café Kreuzberg", latitude: 52.51345, longitude: 13.45402, source: "search"),
        ]
        XCTAssertEqual(MetDefault.dropMapDuplicates(found, entries: entries).map(\.name), ["Café Kreuzberg"])
        let eventEntries = MetDefault.rankEntries(query: "40c3", now: now, events: [congress], spaces: [])
        let venue = MeetingPlace(name: "CCL Leipzig", latitude: 51.3961, longitude: 12.3986, source: "search")
        XCTAssertEqual(MetDefault.dropMapDuplicates([venue], entries: eventEntries), [venue])
    }
}
