// People section logic: circles, saved contacts in the grids, filters, sort and map pins.
// They run only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
//
// Web counterparts: frontend/src/lib/circles.ts, contact-cards.ts, people-map.ts, pages/PeoplePage.tsx
import XCTest
@testable import SocialHubKit

final class PeopleTests: XCTestCase {
    func testMapCameraSpanStaysWithinWorldBounds() throws {
        let wide = try XCTUnwrap(PeopleMapClusters.cameraSpan(latitude: 200, longitude: 640))
        XCTAssertEqual(wide.latitude, 170)
        XCTAssertEqual(wide.longitude, 360)
        let pole = try XCTUnwrap(PeopleMapClusters.cameraSpan(latitude: 0, longitude: 0.02))
        XCTAssertGreaterThan(pole.latitude, 0)
        XCTAssertEqual(pole.longitude, 0.02)
        XCTAssertNil(PeopleMapClusters.cameraSpan(latitude: .nan, longitude: 10))
        XCTAssertNil(PeopleMapClusters.cameraSpan(latitude: 10, longitude: .infinity))
        XCTAssertEqual(PeopleMapClusters.zoom(longitudeDelta: .infinity, width: 390), 11)
        XCTAssertEqual(PeopleMapClusters.zoom(longitudeDelta: 0, width: 390), 11)
    }

    private func build(_ fixtures: DemoFixtures, contacts: [SavedContact] = [], query: PeopleDirectory.Query = .init()) -> PeopleDirectory.Result {
        let ids = Set(fixtures.people.map(\.id))
        let available = fixtures.people + fixtures.population.prefix(72).filter { !ids.contains($0.id) }
        return PeopleDirectory.build(available: available, contacts: contacts, me: fixtures.me, query: query,
                                     seed: "apple-reference", grouper: ListGrouper(knownCities: fixtures.knownCities))
    }

    /// Default order (docs/specs/people-location.md; web flows/widening-circles.spec.ts).
    func testInTownNowThenNewPeopleThenPeopleYouMetWhoLiveHere() throws {
        let result = build(try SocialHubKitTests.fixtures())
        let first = try XCTUnwrap(result.groups.first)
        XCTAssertEqual(first.key, "in-town")
        XCTAssertEqual(first.heading?.title, "In town now")
        XCTAssertEqual(first.heading?.kicker, "Visiting Berlin")
        // Close friends from Hamburg in Berlin (Lena) and Potsdam (Ava).
        XCTAssertEqual(first.items.map(\.person.id).sorted(), ["ava", "lena"])
        let keys = result.groups.map(\.key)
        let local = try XCTUnwrap(keys.firstIndex(of: "met-local"))
        XCTAssertGreaterThan(local, 1)
        XCTAssertTrue(keys[1..<local].allSatisfy { $0.hasPrefix("circle-e:") })
        let here = result.groups[local]
        XCTAssertEqual(here.heading?.title, "People you've met who live here")
        XCTAssertEqual(here.items.first?.person.id, "marco")
        let relations = here.items.map { CircleOrder.relation($0.person) }
        XCTAssertEqual(relations, relations.filter { $0 == .close } + relations.filter { $0 == .met })
        XCTAssertTrue(here.items.contains { $0.person.id == "christopher" })
        XCTAssertTrue(keys[(local + 1)...].allSatisfy { $0.hasPrefix("circle-c:") || $0.hasPrefix("circle-d:") || $0.hasPrefix("filler:") })
        let flat = result.groups.flatMap(\.items).map(\.person)
        XCTAssertEqual(Set(flat.map(\.id)).count, flat.count)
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

    func testContactAppearsOnceAmongPeopleYouMetAndGetsAHomePin() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        let contact = SavedContact(id: "c1", name: "Ana Lopez", addedAt: "2026-10-20T10:00:00Z", homeCities: ["Berlin, Germany", "Potsdam, Germany"],
                                   homeAddress: HomeAddress(label: "Oranienstr. 1, Berlin", latitude: 52.5, longitude: 13.42))
        let result = build(fixtures, contacts: [contact])
        // Berlin and Potsdam cards: once, with the people you've met who live here, after close friends.
        let combined = try XCTUnwrap(result.groups.first { $0.key == "met-local" })
        XCTAssertEqual(result.groups.flatMap(\.items).filter { $0.person.id == "contact:c1" }.count, 1)
        XCTAssertEqual(combined.items.filter { $0.person.id == "contact:c1" }.count, 1)
        XCTAssertNotEqual(combined.items.first?.person.id, "contact:c1")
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

    func testPinsOnlyForVisibleHomeAddressesMeetingsAndCurrentCities() throws {
        let result = build(try SocialHubKitTests.fixtures())
        XCTAssertFalse(result.pins.isEmpty)
        for pin in result.pins {
            XCTAssertTrue(pin.source == .closeFriend && pin.homeBadge || pin.source == .met && pin.metBadge || pin.source == .city && pin.currentBadge, pin.id)
        }
        XCTAssertEqual(Set(result.pins.map(\.id)).count, result.pins.count, "pin kinds never share an id")
    }

    /// Live accounts: a peer card carries the address only when its owner allows this account, so
    /// a connection with one shows it; the core place round-trips (web contact-map.ts).
    func testLivePeerHomeAddress() throws {
        let place: JSONValue = ["label": "Example Street 1, Berlin", "street": "Example Street", "housenumber": "1",
                                "city": "Berlin", "latitude": .number(52.52), "longitude": .number(13.405)]
        let home = try XCTUnwrap(LiveContactMap.homeAddress(place))
        XCTAssertEqual(home.point?.latitude, 52.52)
        XCTAssertEqual(LiveContactMap.homeAddress(LiveContactMap.place(home)), home)
        XCTAssertNil(LiveContactMap.homeAddress(.null))
        var live = LivePerson(id: "acct:ari", coreId: "ari", username: "ari", name: "Ari", connected: true, closeFriend: false)
        XCTAssertNil(PeopleDirectory.visibleProfileAddress(live.asPerson))
        live.homeAddress = home
        XCTAssertEqual(PeopleDirectory.visibleProfileAddress(live.asPerson), home)
    }

    /// docs/specs/people-map.md: close friends only by default, everyone met as a choice, never for people not met.
    func testProfileAddressVisibility() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        let christopher = try XCTUnwrap(fixtures.people.first { $0.id == "christopher" })
        let noah = try XCTUnwrap(fixtures.people.first { $0.id == "noah" })
        XCTAssertEqual(christopher.homeAddressVisibility, .closeFriends)
        XCTAssertNil(PeopleDirectory.visibleProfileAddress(christopher))
        var friend = christopher; friend.closeFriend = true; friend.homeAddressVisibility = nil
        XCTAssertEqual(PeopleDirectory.visibleProfileAddress(friend), christopher.homeAddress)
        XCTAssertNotEqual(noah.closeFriend, true)
        XCTAssertEqual(noah.homeAddressVisibility, .met)
        XCTAssertEqual(PeopleDirectory.visibleProfileAddress(noah), noah.homeAddress)
        var stranger = noah; stranger.connected = false
        XCTAssertNil(PeopleDirectory.visibleProfileAddress(stranger))
        var typed = noah; typed.homeAddress = HomeAddress(label: "Above the bakery")
        XCTAssertNil(PeopleDirectory.visibleProfileAddress(typed))
        XCTAssertNotNil(PeopleDirectory.sharedProfileAddress(typed), "shown on About me, just no pin")
    }

    /// Web unit "where-we-met pins": handshake badge, one per person you met, date kept, layers.
    func testWhereYouMetPinsAndLayers() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        let lena = try XCTUnwrap(fixtures.people.first { $0.id == "lena" })
        let marco = try XCTUnwrap(fixtures.people.first { $0.id == "marco" })
        var sofia = try XCTUnwrap(fixtures.people.first { $0.id == "sofia" })
        sofia.meetingPlace = MeetingPlace(name: "Market", latitude: 41.1, longitude: -8.6)
        let metContact = SavedContact(id: "e", name: "Robin", meetingPlace: MeetingPlace(name: "Café Lumen", latitude: 52.5, longitude: 13.4, date: "2026-03-02"))
        let typedMet = SavedContact(id: "f", name: "Typed", meetingPlace: MeetingPlace(name: "Somewhere"))
        let contacts = [metContact, typedMet]
        let people = [PeopleDirectory.contactPerson(metContact), PeopleDirectory.contactPerson(typedMet), lena, marco, sofia]
        let met = PeopleDirectory.mapPins(people, contacts: contacts).filter(\.metBadge)
        XCTAssertEqual(met.map(\.id), ["contact:e#met", "lena#met", "marco#met"])
        XCTAssertEqual(met.map(\.personId), ["contact:e", "lena", "marco"])
        XCTAssertEqual(met[0].metName, "Café Lumen")
        XCTAssertEqual(met[0].metDate, "2026-03-02")
        XCTAssertEqual(met[1].metName, "Neighbourhood Garden")
        XCTAssertEqual(met[1].metDate, lena.meetingPlace?.date)
        XCTAssertTrue(PeopleDirectory.mapPins([lena, marco], contacts: [], layers: PeopleMapLayers(home: false, met: true)).allSatisfy(\.metBadge))
        XCTAssertTrue(PeopleDirectory.mapPins([lena, marco], contacts: [], layers: PeopleMapLayers(home: true, met: false)).allSatisfy(\.homeBadge))
        XCTAssertTrue(PeopleDirectory.mapPins([lena, marco], contacts: [], layers: PeopleMapLayers(home: false, met: false)).isEmpty)
        // Stored like the web: nothing when both are on, only the two switches otherwise.
        XCTAssertNil(PeopleMapLayers.all.stored)
        let stored = try XCTUnwrap(PeopleMapLayers(home: false, met: true).stored)
        XCTAssertEqual(PeopleMapLayers.load(stored), PeopleMapLayers(home: false, met: true))
        XCTAssertEqual(PeopleMapLayers.load("not json"), .all)
        XCTAssertEqual(PeopleMapLayers.kinds(met), PeopleMapLayers(home: false, met: true, current: false))
        XCTAssertEqual(PeopleMapLayers.load(#"{"home":false,"met":true}"#),
                       PeopleMapLayers(home: false, met: true, current: true))
    }

    func testCurrentCityPinsUseOnlyExplicitSharedPresence() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        let marco = try XCTUnwrap(fixtures.people.first { $0.id == "marco" })
        var stranger = marco; stranger.id = "stranger"; stranger.connected = false
        var unknown = marco; unknown.id = "unknown"; unknown.currentCity = nil
        let saved = SavedContact(id: "saved", name: "Saved", homeCities: ["Berlin"])
        let candidates = [marco, stranger, unknown, PeopleDirectory.contactPerson(saved)]
        let grouper = ListGrouper(knownCities: fixtures.knownCities)
        let pins = PeopleDirectory.mapPins(candidates, contacts: [saved],
                                          layers: PeopleMapLayers(home: false, met: false),
                                          cityPoint: { grouper.knownCity($0) })
        XCTAssertEqual(pins.map(\.id), ["marco#current"])
        XCTAssertEqual(pins.first?.personId, "marco")
        XCTAssertEqual(pins.first?.point, grouper.knownCity("Berlin"))
        XCTAssertFalse(PeopleMapLayers(current: false).allows(try XCTUnwrap(pins.first)))
    }

    func testMixedClusterKnowsBothKinds() {
        let home = PeopleMapPin(id: "a", name: "A", avatar: "", latitude: 52.50, longitude: 13.40, source: .closeFriend, place: "", badge: .home)
        let met = PeopleMapPin(id: "b#met", personId: "b", name: "B", avatar: "", latitude: 52.501, longitude: 13.401, source: .met, place: "Garden", badge: .met, metName: "Garden")
        let cluster = PeopleMapClusters.clusters([home, met], zoom: 8)[0]
        XCTAssertTrue(cluster.isCluster)
        XCTAssertTrue(cluster.homeBadge)
        XCTAssertTrue(cluster.metBadge)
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

    // MARK: Public directory (docs/specs/message-requests.md "Order in People")

    private func directoryBuild(_ fixtures: DemoFixtures, entries: [DirectoryPerson], signedIn: Bool = true, guest: Bool = false,
                                fillerReady: Bool = true, query: PeopleDirectory.Query = .init()) -> PeopleDirectory.Result {
        let ids = Set(fixtures.people.map(\.id))
        let available = fixtures.people + fixtures.population.prefix(72).filter { !ids.contains($0.id) }
        return PeopleDirectory.build(available: available, contacts: [], me: fixtures.me, query: query,
                                     seed: "apple-reference", grouper: ListGrouper(knownCities: fixtures.knownCities),
                                     guestPreview: guest,
                                     publicProfiles: PublicDirectory.profiles(entries, filter: query.filter, interests: query.interests,
                                                                              search: query.search, api: nil, signedIn: signedIn),
                                     publicDistances: PublicDirectory.distances(entries, signedIn: signedIn),
                                     fillerLast: !guest, fillerReady: fillerReady)
    }

    private let directory = [
        DirectoryPerson(id: "d-none", username: "nowhere", name: "Nowhere Person"),
        DirectoryPerson(id: "d-avalon", username: "avalon", name: "Avalon Person", city: "Avalon", distanceKm: 2000),
        DirectoryPerson(id: "d-berlin", username: "berlin", name: "Berlin Person", city: "Berlin", distanceKm: 0),
        DirectoryPerson(id: "d-lyon", username: "lyon", name: "Lyon Person", city: "Lyon", distanceKm: 1050),
        DirectoryPerson(id: "d-mystery", username: "mystery", name: "Mystery Person", city: "Mystery"),
    ]

    func testDirectoryPeopleFollowYourCirclesAndPrecedeTheFiller() throws {
        let result = directoryBuild(try SocialHubKitTests.fixtures(), entries: directory)
        let flat = result.groups.flatMap(\.items).map(\.person)
        // Default order (docs/specs/people-location.md): "In town now" (people you've met), then the
        // new people (the directory's real profiles among them), then the met people who live here
        // and elsewhere, and the demo filler last.
        let inTown = flat.prefix(while: { CircleOrder.isMet($0) }).count
        XCTAssertGreaterThan(inTown, 0, "people you've met who are in town come first")
        let metAfterwards = try XCTUnwrap(flat.indices.first { $0 >= inTown && CircleOrder.isMet(flat[$0]) })
        let publicIndices = flat.indices.filter { flat[$0].id.hasPrefix("acct:d-") }
        XCTAssertEqual(publicIndices.count, directory.count)
        let firstFiller = try XCTUnwrap(flat.firstIndex { DemoFiller.isDemoFiller($0) })
        XCTAssertGreaterThanOrEqual(publicIndices.min()!, inTown)
        XCTAssertLessThan(publicIndices.max()!, metAfterwards, "new people, directory profiles included, come before the met people who live here")
        XCTAssertLessThan(publicIndices.max()!, firstFiller, "the dummy filler comes after every real public profile")
        XCTAssertTrue(result.groups.filter { $0.items.contains { DemoFiller.isDemoFiller($0.person) } }.allSatisfy { $0.key.hasPrefix("filler:") })
        XCTAssertFalse(result.fillerPending)
    }

    func testDirectorySectionsAreSortedByTheServersDistance() throws {
        let result = directoryBuild(try SocialHubKitTests.fixtures(), entries: directory)
        let real = result.groups.filter { !$0.key.hasPrefix("filler:") }
        func section(of id: String) -> Int? { real.firstIndex { $0.items.contains { $0.person.id == "acct:\(id)" } } }
        let berlin = try XCTUnwrap(section(of: "d-berlin")), lyon = try XCTUnwrap(section(of: "d-lyon"))
        let avalon = try XCTUnwrap(section(of: "d-avalon")), mystery = try XCTUnwrap(section(of: "d-mystery"))
        let none = try XCTUnwrap(section(of: "d-none"))
        XCTAssertEqual(real[berlin].heading?.kicker, "New people nearby")
        XCTAssertLessThan(berlin, lyon)
        XCTAssertLessThan(lyon, avalon, "Lyon (1050 km) before Avalon (2000 km), not A–Z")
        XCTAssertEqual(real[lyon].distanceKm, 1050)
        XCTAssertLessThan(avalon, mystery, "a city without a distance after those with one")
        XCTAssertLessThan(mystery, none)
        XCTAssertEqual(real[none].heading?.title, "Around the world")
    }

    func testFillerWaitsForTheLastDirectoryPage() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        let waiting = directoryBuild(fixtures, entries: directory, fillerReady: false)
        XCTAssertTrue(waiting.fillerPending)
        XCTAssertFalse(waiting.groups.contains { $0.key.hasPrefix("filler:") })
        XCTAssertFalse(waiting.groups.flatMap(\.items).contains { DemoFiller.isDemoFiller($0.person) })
        XCTAssertTrue(waiting.groups.flatMap(\.items).contains { $0.person.id == "acct:d-berlin" })
    }

    func testGuestsSeeDirectoryPeopleBeforeTheFillerToo() throws {
        let result = directoryBuild(try SocialHubKitTests.fixtures(), entries: directory, signedIn: false, guest: true)
        let flat = result.groups.flatMap(\.items).map(\.person)
        let publicIndices = flat.indices.filter { flat[$0].id.hasPrefix("public-preview:d-") }
        XCTAssertEqual(publicIndices.count, directory.count)
        let firstFiller = try XCTUnwrap(flat.firstIndex { DemoFiller.isDemoFiller($0) })
        XCTAssertLessThan(publicIndices.max()!, firstFiller)
    }

    func testConnectedPeopleAreNotRepeatedFromTheDirectory() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        var friend = PublicDirectory.person(DirectoryPerson(id: "d-friend", username: "friend", name: "Friend"), api: nil, signedIn: true)
        friend.connected = true
        let publicCopy = PublicDirectory.person(DirectoryPerson(id: "d-friend", username: "friend", name: "Friend"), api: nil, signedIn: true)
        let other = PublicDirectory.person(DirectoryPerson(id: "d-other", username: "other", name: "Other"), api: nil, signedIn: true)
        let result = PeopleDirectory.build(available: fixtures.people + [friend], contacts: [], me: fixtures.me, query: .init(),
                                           seed: "s", grouper: ListGrouper(knownCities: fixtures.knownCities),
                                           publicProfiles: [publicCopy, other, other], fillerLast: true)
        let ids = result.groups.flatMap(\.items).map(\.person.id)
        XCTAssertEqual(ids.filter { $0 == "acct:d-friend" }.count, 1, "the connection keeps its circle card only")
        XCTAssertEqual(ids.filter { $0 == "acct:d-other" }.count, 1)
    }

    func testSearchListsMetPeopleBeforeDirectoryPeople() throws {
        let result = directoryBuild(try SocialHubKitTests.fixtures(), entries: directory, query: .init(search: "person"))
        let flat = result.groups.flatMap(\.items).map(\.person)
        let firstPublic = try XCTUnwrap(flat.firstIndex { $0.id.hasPrefix("acct:d-") })
        if let lastMet = flat.lastIndex(where: { CircleOrder.isMet($0) }) { XCTAssertLessThan(lastMet, firstPublic) }
        if let firstFiller = flat.firstIndex(where: { DemoFiller.isDemoFiller($0) }) { XCTAssertLessThan(firstPublic, firstFiller) }
    }
}
