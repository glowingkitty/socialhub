// The shared place picker's order (docs/specs/place-picker.md; web tests/unit/place-choices.spec.ts).
import XCTest
@testable import SocialHubKit

final class PlaceChoicesTests: XCTestCase {
    private func space(_ id: String, _ title: String, _ extra: [String: Any] = [:]) throws -> SpaceItem {
        var json: [String: Any] = ["id": id, "title": title, "distance": "", "rating": "", "image": "", "description": "",
                                   "category": "Hackerspace", "visitors": [String](), "saved": false, "address": "Somewhere, Berlin",
                                   "hours": "", "x": 0, "y": 0]
        json.merge(extra) { $1 }
        return try JSONDecoder().decode(SpaceItem.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func event(_ id: String, _ title: String, _ extra: [String: Any] = [:]) throws -> EventItem {
        var json: [String: Any] = ["id": id, "title": title, "venue": "Hall", "spaceId": "", "date": "", "time": "", "image": "",
                                   "description": "", "category": "Meetup", "attendees": [String](), "going": false,
                                   "address": "Berlin", "x": 0, "y": 0]
        json.merge(extra) { $1 }
        return try JSONDecoder().decode(EventItem.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private let now = ISO8601DateFormatter().date(from: "2026-12-27T15:00:00Z")!
    private func at(_ hours: Double) -> String { ISO8601DateFormatter().string(from: now.addingTimeInterval(hours * 3600)) }
    private let xhain: [String: Any] = ["latitude": 52.5132, "longitude": 13.4537]
    private let far: [String: Any] = ["latitude": 52.4, "longitude": 13.3]
    private func with(_ a: [String: Any], _ b: [String: Any]) -> [String: Any] { a.merging(b) { $1 } }

    func testTheEventOnNowAtYourPositionComesFirstThenTheSpaceYouAreIn() throws {
        let sections = PlaceChoices.sections("", events: [
            try event("later", "Later Talk", with(["startsAt": at(48)], xhain)),
            try event("elsewhere", "Elsewhere Now", with(["startsAt": at(-1), "endsAt": at(1)], far)),
            try event("here", "Robotics Night", with(["startsAt": at(-1), "endsAt": at(2)], xhain)),
        ], spaces: [
            try space("cbase", "c-base", with(["saved": true], far)), try space("xhain", "xHain", xhain),
        ], places: [OtherPlace(id: "p1", place: MeetingPlace(name: "Kiezbäckerei", source: "nearby"), kind: "bakery", distance: 20)],
           city: MeetingPlace(name: "Berlin", city: "Berlin", country: "Germany", source: "here"),
           here: GeoPoint(latitude: 52.5132, longitude: 13.4537), now: now, meId: "me")
        XCTAssertEqual(sections.here.map(\.key), ["e:here", "s:xhain"])
        XCTAssertTrue(sections.here[0].live)
        XCTAssertEqual(sections.events.map(\.key), ["e:elsewhere", "e:later"])
        XCTAssertEqual(sections.spaces.map(\.key), ["s:cbase"])
        if case .city = sections.city?.choice {} else { XCTFail("Only the city is offered") }
        XCTAssertEqual(sections.rows.last?.key, "p:p1")
    }

    func testSeveralEventsAtOnceYoursFirstThenTheOthersNowThenSoon() throws {
        let sections = PlaceChoices.sections("", events: [
            try event("soon", "Soon", with(["startsAt": at(2)], xhain)),
            try event("other", "Other Now", with(["startsAt": at(-1), "endsAt": at(1)], xhain)),
            try event("mine", "Mine Now", with(["startsAt": at(-1), "endsAt": at(1), "going": true], xhain)),
            try event("saved", "Saved Elsewhere Now", with(["startsAt": at(-1), "endsAt": at(1), "interested": true], far)),
            try event("away", "Away Now", with(["startsAt": at(-1), "endsAt": at(1)], far)),
        ], spaces: [], here: GeoPoint(latitude: 52.5132, longitude: 13.4537), now: now, meId: "me", limit: 10)
        XCTAssertEqual(sections.here.map(\.key), ["e:mine", "e:other"])
        XCTAssertEqual(sections.events.map(\.key), ["e:saved", "e:away", "e:soon"])
    }

    func testWithoutYourPositionEventsYouJoinedThatAreOnNowComeFirst() throws {
        let sections = PlaceChoices.sections("", events: [
            try event("other", "Other Now", ["startsAt": at(-1), "endsAt": at(1)]),
            try event("mine", "Mine Now", ["startsAt": at(-1), "endsAt": at(1), "going": true]),
        ], spaces: [try space("xhain", "xHain", xhain)], now: now, meId: "me")
        XCTAssertEqual(sections.here.map(\.key), ["e:mine"])
        XCTAssertEqual(sections.events.map(\.key), ["e:other"])
    }

    func testTypingFiltersEverySectionAndEndedEventsOnlyWhenSearchedFor() throws {
        let events = [try event("past", "Robot Party", ["startsAt": at(-30)]), try event("next", "Robot Talk", ["startsAt": at(30)])]
        let spaces = [try space("lab", "Robo Lab"), try space("cafe", "Café")]
        let places = [OtherPlace(id: "p", place: MeetingPlace(name: "Robotics shop", source: "search")),
                      OtherPlace(id: "q", place: MeetingPlace(name: "Bakery", source: "search"))]
        XCTAssertEqual(PlaceChoices.sections("", events: events, spaces: spaces, places: places, now: now, meId: "me").events.map(\.key), ["e:next"])
        XCTAssertEqual(PlaceChoices.sections("rob", events: events, spaces: spaces, places: places, now: now, meId: "me").rows.map(\.key),
                       ["e:next", "e:past", "s:lab", "p:p"])
    }

    func testTheAllowedKindsLimitTheRowsAndAProjectOffersNoCity() throws {
        let sections = PlaceChoices.sections("", events: [], spaces: [try space("lab", "Lab")],
                                             places: [OtherPlace(id: "p", place: MeetingPlace(name: "Shop", source: "search"))],
                                             city: MeetingPlace(name: "Berlin", city: "Berlin", source: "here"), now: now,
                                             allow: [.event, .space, .place])
        XCTAssertNil(sections.city)
        XCTAssertEqual(sections.rows.map(\.key), ["s:lab", "p:p"])
    }

    func testThePostsPlaceRefLinksOnlyPublicEventsAndNeverCarriesAURL() throws {
        let events = PlaceChoices.sections("", events: [
            try event("e", "Open", ["startsAt": at(1)]), try event("m", "Members", ["startsAt": at(2), "audience": "met"]),
        ], spaces: [], now: now).events
        XCTAssertEqual(PlaceChoices.ref(events[0].choice), PostPlaceRef(kind: "event", id: "e", name: "Open", city: "Hall", isPublic: true))
        XCTAssertFalse(PlaceChoices.ref(events[1].choice).isPublic)
        XCTAssertEqual(PlaceChoices.ref(.place(MeetingPlace(name: "Kiezbäckerei", city: "Berlin", source: "search"))),
                       PostPlaceRef(kind: "place", name: "Kiezbäckerei", city: "Berlin", isPublic: false))
        let encoded = String(decoding: try JSONEncoder().encode(PlaceChoices.ref(events[0].choice)), as: UTF8.self)
        XCTAssertTrue(encoded.contains("\"public\":true"))
        XCTAssertFalse(encoded.contains("http"))
    }

    func testTheTypedWordsAreOfferedOnlyWhenAskedForAndAlwaysLast() throws {
        let spaces = [try space("lab", "My kitchen lab")]
        XCTAssertNil(PlaceChoices.sections("my kitchen", events: [], spaces: spaces, now: now).text)
        let allow: Set<PlaceChoiceKind> = [.event, .space, .place, .text]
        XCTAssertNil(PlaceChoices.sections("  ", events: [], spaces: spaces, now: now, allow: allow).text)
        let rows = PlaceChoices.sections(" my kitchen ", events: [], spaces: spaces, now: now, allow: allow).rows
        XCTAssertEqual(rows.map(\.key), ["s:lab", "text"])
        XCTAssertEqual(rows.last?.choice, .place(MeetingPlace(name: "my kitchen", source: "typed")))
    }

    func testTheCountryIsARowOfItsOwnAfterTheCityAndRevealsNothingElse() throws {
        let berlin = MeetingPlace(name: "Berlin", city: "Berlin", country: "Germany", source: "typed")
        let sections = PlaceChoices.sections("", events: [], spaces: [], places: [OtherPlace(id: "p1", place: MeetingPlace(name: "Kiosk", source: "nearby"))],
                                             city: berlin, country: "Germany", now: now)
        XCTAssertEqual(sections.rows.map(\.key), ["city", "country", "p:p1"])
        let row = try XCTUnwrap(sections.country)
        XCTAssertEqual(row.name, "Country · Germany")
        XCTAssertEqual(PlaceChoices.ref(row.choice), PostPlaceRef(kind: "place", name: "Germany", isPublic: false))
        XCTAssertNil(row.choice.place?.point)
        XCTAssertNotNil(PlaceChoices.sections("ger", events: [], spaces: [], country: "Germany", now: now).country)
        XCTAssertNil(PlaceChoices.sections("cafe", events: [], spaces: [], country: "Germany", now: now).country)
        XCTAssertNil(PlaceChoices.sections("", events: [], spaces: [], city: berlin, now: now).country)
    }

    func testASpaceThatIsAlsoOnTheMapIsListedOnceWithTheMapsCity() throws {
        let hall = try space("xhain", "xHain", with(["address": ""], xhain))
        let venue = MeetingPlace(name: "xhain", address: "Example Street 14", city: "Berlin", latitude: 52.51321, longitude: 13.45371, source: "nearby")
        let cafe = MeetingPlace(name: "Corner Café", latitude: 52.5133, longitude: 13.4538, source: "nearby")
        let sections = PlaceChoices.sections("", events: [], spaces: [hall],
                                             places: [OtherPlace(id: "p1", place: venue), OtherPlace(id: "p2", place: cafe)],
                                             here: GeoPoint(latitude: 52.5132, longitude: 13.4537), now: now)
        XCTAssertEqual(sections.rows.map(\.key), ["s:xhain", "p:p2"])
        XCTAssertEqual(sections.here.first?.choice.place?.city, "Berlin")
        XCTAssertEqual(sections.here.first?.choice.place?.address, "Example Street 14")
    }
}
