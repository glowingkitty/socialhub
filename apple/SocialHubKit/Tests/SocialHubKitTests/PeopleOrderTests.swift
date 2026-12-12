// People default order and where you are shown (docs/specs/people-location.md): the same cases
// as the web unit spec.
//
// Web counterpart: frontend/tests/unit/people-order.spec.ts
import XCTest
@testable import SocialHubKit

final class PeopleOrderTests: XCTestCase {
    func person(_ id: String, connected: Bool = false, closeFriend: Bool? = nil, currentCity: String? = nil,
                homeCity: String? = nil) -> Person {
        Person(id: id, name: id, handle: id, location: "", tagline: "", about: "", avatar: "", cover: "",
               connected: connected, following: false, mutual: 0, interests: [],
               currentCity: currentCity, homeCity: homeCity, closeFriend: closeFriend)
    }

    var people: [Person] {
        [
            person("met-local", connected: true, currentCity: "Berlin", homeCity: "Berlin"),
            person("close-local", connected: true, closeFriend: true, currentCity: "Berlin", homeCity: "Potsdam"),
            person("visitor", connected: true, currentCity: "Berlin", homeCity: "Hamburg"),
            person("visitor-potsdam", connected: true, currentCity: "Potsdam", homeCity: "Leipzig"),
            person("met-away", connected: true, currentCity: "Lisbon", homeCity: "Berlin"),
            person("met-hamburg", connected: true, currentCity: "Hamburg", homeCity: "Hamburg"),
            person("new-berlin", homeCity: "Berlin"),
            person("new-porto", homeCity: "Porto"),
            person("contact:saved-berlin", connected: true, currentCity: "Berlin", homeCity: "Berlin"),
        ]
    }

    func grouper() throws -> ListGrouper {
        ListGrouper(knownCities: try SocialHubKitTests.fixtures().knownCities)
    }

    func order(_ me: Person) throws -> [(String, [String])] {
        let grouper = try grouper()
        let where_ = PeopleOrder.whereabouts(me, grouper: grouper)
        let groups = CircleOrder.group(.people, items: people, personOf: { $0 }, here: where_.here, grouper: grouper)
        return PeopleOrder.groups(groups, personOf: { $0 }, where: where_, grouper: grouper).map { ($0.key, $0.items.map(\.id)) }
    }

    func testAtHomeVisitorsThenNewPeopleThenPeopleYouMetWhoLiveHere() throws {
        let result = try order(person("me", currentCity: "Berlin", homeCity: "Berlin"))
        XCTAssertEqual(result[0].0, "in-town")
        XCTAssertEqual(result[0].1, ["visitor", "visitor-potsdam"])
        XCTAssertEqual(result[1].0, "circle-e:city:berlin")
        XCTAssertEqual(result[2].0, "circle-e:city:porto")
        XCTAssertEqual(result[3].0, "met-local")
        XCTAssertEqual(result[3].1, ["close-local", "met-local", "contact:saved-berlin"])
        // Met elsewhere last; a saved contact is never "in town now".
        XCTAssertEqual(result.dropFirst(4).flatMap(\.1), ["met-hamburg", "met-away"])
    }

    func testVisitingAnotherCityEveryoneYouMetThereComesFirst() throws {
        let grouper = try grouper()
        let where_ = PeopleOrder.whereabouts(person("me", currentCity: "Hamburg", homeCity: "Berlin"), grouper: grouper)
        XCTAssertEqual(where_, PeopleOrder.Whereabouts(home: "Berlin", here: "Hamburg", visiting: true))
        let result = try order(person("me", currentCity: "Hamburg", homeCity: "Berlin"))
        XCTAssertEqual(result[0].0, "in-town")
        XCTAssertEqual(result[0].1, ["met-hamburg"])
        XCTAssertNil(result.first { $0.0 == "met-local" })
    }

    func testUnknownPresenceFallsBackToTheHomeCity() throws {
        let grouper = try grouper()
        let where_ = PeopleOrder.whereabouts(person("me", homeCity: "Berlin"), grouper: grouper)
        XCTAssertFalse(where_.visiting)
        var x = person("x", connected: true)
        x.privateHomeCity = "Berlin"
        XCTAssertEqual(PeopleOrder.metPlace(x, where_, grouper: grouper), .local)
        XCTAssertEqual(PeopleOrder.metPlace(person("y", connected: true, homeCity: "Hamburg"), where_, grouper: grouper), .elsewhere)
    }

    func testLocationIsCoarsenedAndSharesNamesOnly() throws {
        let point = OwnLocation.coarsen(GeoPoint(latitude: 52.5208, longitude: 13.4094))
        XCTAssertEqual(point.latitude, 52.5, accuracy: 0.0001)
        XCTAssertEqual(point.longitude, 13.4, accuracy: 0.0001)
        let shown = OwnLocation.Shown(city: "Berlin", area: "Mitte", source: .device, at: 5, point: point)
        XCTAssertEqual(shown.wire, ["city": "Berlin", "area": "Mitte", "source": "device", "at": 5])
        XCTAssertEqual(OwnLocation.place(shown, home: "Berlin"), "Berlin Mitte")
        XCTAssertEqual(OwnLocation.place(nil, home: "Berlin"), "Berlin")
        XCTAssertEqual(OwnLocation.Shown.from(wire: ["city": " Lisbon ", "area": "Alfama"])?.city, "Lisbon")
        XCTAssertNil(OwnLocation.Shown.from(wire: ["area": "Alfama"]))
        XCTAssertTrue(OwnLocation.isHome(city: "Berlin, Germany", area: nil, home: "Berlin"))
        XCTAssertFalse(OwnLocation.isHome(city: "Berlin", area: "Mitte", home: "Berlin"))
        XCTAssertEqual(OwnLocation.nearestKnownCity(GeoPoint(latitude: 53.55, longitude: 10.0), grouper: try grouper()), "Hamburg")
        XCTAssertEqual(OwnLocation.Stored.load(OwnLocation.Stored(current: shown, auto: true, hints: 1).data).current, shown)
    }
}
