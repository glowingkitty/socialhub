// The widening circles a–e for People and Posts, demo filler and mutual connections: the same
// cases, keys, kickers and order as the web unit specs.
//
// Web counterparts: frontend/tests/unit/circle-order.spec.ts,
// frontend/tests/unit/private-and-mutual.spec.ts (mutual connections)
import XCTest
@testable import SocialHubKit

final class CircleOrderTests: XCTestCase {
    func person(_ id: String, connected: Bool = false, closeFriend: Bool? = nil, following: Bool = false,
                currentCity: String? = nil, homeCity: String? = nil, dummy: Bool? = nil) -> Person {
        var value = Person(id: id, name: id, handle: id, location: "", tagline: "", about: "", avatar: "", cover: "",
                           connected: connected, following: following, mutual: 0, interests: [],
                           currentCity: currentCity, homeCity: homeCity, closeFriend: closeFriend)
        value.dummy = dummy
        return value
    }

    var cases: [Person] {
        [
            person("stranger-berlin", homeCity: "Berlin"),
            person("met-hamburg", connected: true, currentCity: "Hamburg"),
            person("close-leipzig", connected: true, closeFriend: true, currentCity: "Leipzig"),
            person("followed-potsdam", following: true, currentCity: "Potsdam", homeCity: "Potsdam"),
            person("met-berlin", connected: true, currentCity: "Berlin"),
            person("close-potsdam", connected: true, closeFriend: true, currentCity: "Potsdam"),
            person("close-hamburg", connected: true, closeFriend: true, currentCity: "Hamburg"),
            person("met-potsdam", connected: true, currentCity: "Potsdam"),
            person("close-unknown", connected: true, closeFriend: true, currentCity: nil),
            person("met-leipzig", connected: true, currentCity: "Leipzig"),
            person("close-berlin", connected: true, closeFriend: true, currentCity: "Berlin"),
            person("example-person-1", connected: true, closeFriend: true, currentCity: "Berlin", homeCity: "Berlin"),
            person("sample", connected: true, closeFriend: true, currentCity: "Berlin", homeCity: "Berlin", dummy: true),
        ]
    }

    func grouper() throws -> ListGrouper {
        ListGrouper(knownCities: try SocialHubKitTests.fixtures().knownCities)
    }

    func testPeopleFollowTheWideningCirclesOneSectionPerCity() throws {
        let groups = CircleOrder.group(.people, items: cases, personOf: { $0 }, here: "Berlin", grouper: try grouper())
        let rows = groups.map { [$0.heading?.kicker ?? "", $0.heading?.title ?? "", $0.items.map(\.id).joined(separator: ",")] }
        XCTAssertEqual(rows, [
            ["Close friends nearby", "Berlin", "close-berlin"],
            ["Close friends nearby", "Potsdam", "close-potsdam"],
            ["People you've met nearby", "Berlin", "met-berlin"],
            ["People you've met nearby", "Potsdam", "met-potsdam"],
            ["Close friends in other cities", "Leipzig", "close-leipzig"],
            ["Close friends in other cities", "Hamburg", "close-hamburg"],
            ["Close friends", "Location not shared", "close-unknown"],
            ["People you've met in other cities", "Leipzig", "met-leipzig"],
            ["People you've met in other cities", "Hamburg", "met-hamburg"],
            ["Other people nearby", "Berlin", "stranger-berlin,example-person-1,sample"],
            ["Other people nearby", "Potsdam", "followed-potsdam"],
        ])
        XCTAssertEqual(groups.map(\.key), [
            "circle-a:city:berlin", "circle-a:city:potsdam", "circle-b:city:berlin", "circle-b:city:potsdam",
            "circle-c:city:leipzig", "circle-c:city:hamburg", "circle-c:unplaced",
            "circle-d:city:leipzig", "circle-d:city:hamburg", "circle-e:city:berlin", "circle-e:city:potsdam",
        ])
    }

    func testPostsUseTheSameCirclesByAuthorKeepingTheGivenOrder() throws {
        let authors = Dictionary(uniqueKeysWithValues: cases.map { ($0.id, $0) })
        let posts = ["met-berlin", "close-hamburg", "sample", "close-berlin", "met-berlin"].enumerated().map { index, author in
            Post.composed(id: "p\(index)", authorId: author, text: "", time: "Just now", audience: "public")
        }
        let groups = CircleOrder.group(.posts, items: posts, personOf: { authors[$0.authorId] }, here: "Berlin", grouper: try grouper())
        XCTAssertEqual(groups.map { $0.heading?.kicker ?? "" }, [
            "Posts from close friends nearby", "Posts from people you've met nearby",
            "Posts from close friends in other cities", "Posts from other people nearby",
        ])
        XCTAssertEqual(groups.map { $0.items.map(\.id) }, [["p3"], ["p0", "p4"], ["p1"], ["p2"]])
    }

    func testDemoFillerNeverOutranksARealConnection() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        let filler = DemoFiller.asDemoFiller(fixtures.people) + Array(fixtures.population.prefix(60))
        let real = [person("far-met", connected: true, currentCity: "Lisbon"), person("unknown-met", connected: true)]
        let flat = CircleOrder.group(.people, items: filler + real, personOf: { $0 }, here: "Berlin", grouper: try grouper())
            .flatMap(\.items)
        let lastReal = try XCTUnwrap(real.compactMap { item in flat.firstIndex { $0.id == item.id } }.max())
        let firstFiller = try XCTUnwrap(flat.firstIndex { DemoFiller.isDemoFiller($0) })
        XCTAssertLessThan(lastReal, firstFiller)
        XCTAssertTrue(filler.allSatisfy { CircleOrder.relation($0) == .other })
        XCTAssertTrue(fixtures.population.allSatisfy { !$0.connected && $0.closeFriend != true && $0.currentCity == nil && $0.dummy == true })
        XCTAssertEqual(fixtures.population.count, 480)
    }

    func testNearbyIsTheCurrentCityOrWithinTheNearbyDistance() throws {
        let grouper = try grouper()
        let berlin = CircleOrder.placement(person("a", connected: true, currentCity: "Berlin"), here: "Berlin", grouper: grouper)
        XCTAssertEqual(berlin.circle, 1)
        XCTAssertEqual(berlin.distanceKm, 0)
        XCTAssertTrue(berlin.nearby)
        let potsdam = CircleOrder.placement(person("b", connected: true, closeFriend: true, currentCity: "Potsdam"), here: "Berlin", grouper: grouper)
        XCTAssertEqual(potsdam.circle, 0)
        XCTAssertTrue(potsdam.nearby)
        XCTAssertLessThanOrEqual(try XCTUnwrap(potsdam.distanceKm), CircleOrder.nearbyKm)
        let leipzig = CircleOrder.placement(person("c", connected: true, currentCity: "Leipzig"), here: "Berlin", grouper: grouper)
        XCTAssertEqual(leipzig.circle, 3)
        XCTAssertFalse(leipzig.nearby)
        let followed = CircleOrder.placement(person("d", following: true, currentCity: "Berlin", homeCity: "Leipzig"), here: "Berlin", grouper: grouper)
        XCTAssertEqual(followed.circle, 4)
        XCTAssertEqual(followed.city, "Leipzig")
        XCTAssertEqual(CircleOrder.nearbyKm, 50)
    }

    /// Web: "ordering is pure and on-device". Swift: grouping is a pure function over values
    /// (no network API is reachable from it); the inputs stay unchanged.
    func testOrderingIsPureAndLeavesTheInputUnchanged() throws {
        let before = cases
        let first = CircleOrder.group(.people, items: before, personOf: { $0 }, here: "Berlin", grouper: try grouper())
        let second = CircleOrder.group(.people, items: before, personOf: { $0 }, here: "Berlin", grouper: try grouper())
        XCTAssertEqual(before, cases)
        XCTAssertEqual(first.map(\.key), second.map(\.key))
    }

    func testDemoFillerIsMarkedByFlagOrPopulationId() {
        XCTAssertTrue(DemoFiller.isDemoFiller(person("example-person-12")))
        XCTAssertFalse(DemoFiller.isDemoFiller(person("example-person-0")))
        XCTAssertFalse(DemoFiller.isDemoFiller(person("example-person-x")))
        XCTAssertTrue(DemoFiller.isDemoFiller(person("lena", dummy: true)))
        XCTAssertFalse(DemoFiller.isDemoFiller(person("lena")))
        XCTAssertFalse(DemoFiller.isDemoFiller(nil))
        XCTAssertEqual(DemoFiller.asDemoFiller([person("lena", connected: true)]).first?.dummy, true)
    }

    // MARK: Mutual connections (private-and-mutual.spec.ts)

    func testMutualConnectionsOnlyRealConnectionsNeverFillerEmptyWhenNone() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        let pairs = try XCTUnwrap(fixtures.fixtureConnections)
        let people = fixtures.people
        func byId(_ id: String) -> Person? { people.first { $0.id == id } }
        XCTAssertEqual(MutualConnections.of(byId("marco"), people: people, pairs: pairs).map(\.id).sorted(), ["ava", "christopher", "lena"])
        XCTAssertEqual(MutualConnections.of(byId("jonas"), people: people, pairs: pairs), [])
        let filler = DemoFiller.asDemoFiller(people) + Array(fixtures.population.prefix(40))
        XCTAssertEqual(MutualConnections.of(filler.first { $0.id == "marco" }, people: people + filler, pairs: pairs).count, 0)
        XCTAssertEqual(MutualConnections.of(byId("marco"), people: filler, pairs: pairs), [])
        func friend(_ id: String, _ close: Bool) -> Person { person(id, connected: true, closeFriend: close) }
        var peer = friend("acct:p", false)
        peer.mutualIds = ["acct:c", "acct:m", "acct:gone"]
        XCTAssertEqual(MutualConnections.of(peer, people: [peer, friend("acct:c", true), friend("acct:m", false)], pairs: pairs).map(\.id),
                       ["acct:c", "acct:m"])
        peer.mutualIds = []
        XCTAssertEqual(MutualConnections.of(peer, people: [friend("acct:c", true)], pairs: pairs), [])
    }
}
