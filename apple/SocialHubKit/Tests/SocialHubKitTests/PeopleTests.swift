// People section logic: circles, saved contacts in the grids, filters, sort and map pins.
// They run only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
//
// Web counterparts: frontend/src/lib/circles.ts, contact-cards.ts, people-map.ts, pages/PeoplePage.tsx
import XCTest
@testable import SocialHubKit

final class PeopleTests: XCTestCase {
    private func build(_ fixtures: DemoFixtures, contacts: [SavedContact] = [], query: PeopleDirectory.Query = .init()) -> PeopleDirectory.Result {
        let ids = Set(fixtures.people.map(\.id))
        let available = fixtures.people + fixtures.population.prefix(72).filter { !ids.contains($0.id) }
        return PeopleDirectory.build(available: available, contacts: contacts, me: fixtures.me, query: query,
                                     seed: "apple-reference", grouper: ListGrouper(knownCities: fixtures.knownCities))
    }

    func testGroupsFollowTheWideningCircles() throws {
        let result = build(try SocialHubKitTests.fixtures())
        let first = try XCTUnwrap(result.groups.first?.heading)
        XCTAssertEqual(first.kicker, "Close friends nearby")
        XCTAssertEqual(first.title, "Berlin")
        let circles = result.groups.map { $0.key.prefix(8) }
        XCTAssertEqual(circles, circles.sorted(), "circles a–e in order")
        XCTAssertTrue(result.groups.last?.key.hasPrefix("circle-e:") ?? false)
        // Everyone you haven't met (followed, discovered, filler) comes last, never before a connection.
        let flat = result.groups.flatMap(\.items).map(\.person)
        let lastMet = try XCTUnwrap(flat.lastIndex { CircleOrder.isMet($0) })
        let firstOther = try XCTUnwrap(flat.firstIndex { !CircleOrder.isMet($0) })
        XCTAssertLessThan(lastMet, firstOther)
        XCTAssertTrue(result.groups.contains { $0.key.hasPrefix("circle-e:") && $0.items.contains { $0.person.id == "jonas" } })
        XCTAssertTrue(flat.contains { $0.id == "amina" })
        XCTAssertFalse(flat.contains { DemoFiller.isDemoFiller($0) && CircleOrder.isMet($0) })
    }

    func testSearchAndDiscover() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        let search = build(fixtures, query: .init(search: "lena"))
        XCTAssertEqual(search.groups.count, 1)
        XCTAssertEqual(search.groups[0].heading?.title, "People matching \u{201C}lena\u{201D}")
        XCTAssertTrue(search.groups[0].items.contains { $0.person.id == "lena" })
        let discover = build(fixtures, query: .init(filter: .discover))
        XCTAssertEqual(discover.groups.first?.heading?.title, "People to discover")
        XCTAssertTrue(discover.groups[0].items.contains { $0.person.id == "amina" })
    }

    func testNameSortIsFlat() throws {
        let result = build(try SocialHubKitTests.fixtures(), query: .init(sort: .name))
        XCTAssertEqual(result.groups.count, 1)
        XCTAssertNil(result.groups[0].heading)
        let names = result.groups[0].items.map(\.person.name)
        XCTAssertEqual(names, names.sorted { $0.localizedCompare($1) != .orderedDescending })
    }

    func testContactsJoinTheirCityAndGetAPin() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        let contact = SavedContact(id: "c1", name: "Ana Lopez", addedAt: "2026-10-20T10:00:00Z", homeCities: ["Berlin, Germany"],
                                   homeAddress: HomeAddress(label: "Oranienstr. 1, Berlin", latitude: 52.5, longitude: 13.42))
        let result = build(fixtures, contacts: [contact])
        let berlin = result.groups.first { $0.items.contains { $0.person.id == "contact:c1" } }
        XCTAssertEqual(berlin?.heading?.title, "Berlin")
        XCTAssertEqual(berlin?.heading?.kicker, "People you've met nearby")
        // First among those with no interests in common (people sharing interests come first).
        let unshared = berlin?.items.filter { Interests.sharedCount($0.person, Interests.ownMatchKeys(fixtures.me), met: true) == 0 }
        XCTAssertEqual(unshared?.first?.person.id, "contact:c1")
        XCTAssertTrue(result.pins.contains { $0.id == "contact:c1" && $0.source == .contact && $0.homeBadge })
        XCTAssertEqual(PeopleDirectory.initials("Ana Lopez"), "AL")
        XCTAssertEqual(PeopleDirectory.initials("@mesa"), "ME")
    }

    /// Web contactCards: one card per contact city, home cities first, then met there, newest first.
    func testContactCardsOnePerCityHomeFirstThenMetNewestFirst() {
        let place = MeetingPlace(name: "Garden", city: "Potsdam, Germany")
        let contacts = [
            SavedContact(id: "old-home", name: "Old", addedAt: "2026-10-01T10:00:00Z", homeCities: ["Berlin, Germany"]),
            SavedContact(id: "new-met", name: "New", addedAt: "2026-10-20T10:00:00Z", meetingPlace: place),
            SavedContact(id: "both", name: "Both", addedAt: "2026-10-10T10:00:00Z", homeCities: ["Berlin", "Leipzig"], meetingPlace: place),
            SavedContact(id: "nowhere", name: "Nowhere", addedAt: "2026-10-05T10:00:00Z"),
        ]
        let cards = PeopleDirectory.contactCards(contacts)
        XCTAssertEqual(cards.map { "\($0.id)@\($0.currentCity ?? "-")" }, [
            "contact:both@Berlin", "contact:both@Leipzig", "contact:nowhere@-", "contact:old-home@Berlin",
            "contact:new-met@Potsdam", "contact:both@Potsdam",
        ])
    }

    func testPinsOnlyForVisibleHomeAddresses() throws {
        let result = build(try SocialHubKitTests.fixtures())
        XCTAssertFalse(result.pins.isEmpty)
        for pin in result.pins { XCTAssertEqual(pin.source, .closeFriend) }
    }

    func testClustersMergeNearbyPinsWhenZoomedOut() {
        func pin(_ id: String, _ lat: Double, _ lon: Double) -> PeopleMapPin {
            PeopleMapPin(id: id, name: id, avatar: "", latitude: lat, longitude: lon, source: .closeFriend, place: "", homeBadge: true)
        }
        let pins = [pin("a", 52.50, 13.40), pin("b", 52.51, 13.41), pin("c", 53.55, 9.99)]
        XCTAssertEqual(PeopleMapClusters.clusters(pins, zoom: 8).count, 2)
        XCTAssertEqual(PeopleMapClusters.clusters(pins, zoom: 16).count, 3)
        let merged = PeopleMapClusters.clusters(pins, zoom: 8)[0]
        XCTAssertTrue(merged.isCluster)
        XCTAssertGreaterThan(PeopleMapClusters.expansionZoom(merged, from: 8), 8)
        let delta = PeopleMapClusters.longitudeDelta(zoom: 14, width: 402)
        XCTAssertEqual(PeopleMapClusters.zoom(longitudeDelta: delta, width: 402), 14, accuracy: 0.0001)
    }
}
