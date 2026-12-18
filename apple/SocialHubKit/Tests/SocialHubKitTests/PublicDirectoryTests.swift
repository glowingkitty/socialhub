// The public People directory (docs/specs/message-requests.md "Public profiles in People"):
// entry decoding, the card, `near`, the paged loader, the order, the cache, and the live ops
// against the fake core.
// They run only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
//
// Web counterparts: frontend/tests/unit/public-directory.spec.ts
import XCTest
@testable import SocialHubKit

final class PublicDirectoryTests: XCTestCase {
    let api = URL(string: "https://api.example.org/api")!

    func entry(_ id: String, city: String? = nil, km: Int? = nil) -> DirectoryPerson {
        DirectoryPerson(id: id, username: "u_\(id)", name: "Name \(id)", city: city, distanceKm: km)
    }

    func testEntryDecodesPublicFieldsOnly() throws {
        let data = Data(#"""
        {"people":[{"id":"a1","username":"mika_42","name":"","city":" Berlin ","distance_km":3,"photo_version":2,
                    "background_version":4,"background_crop":{"header":{"x":500,"y":250,"zoom":120},"card":{"x":500,"y":500,"zoom":100}},
                    "message_requests":false},
                   {"id":"a2","username":"jo","name":"Jo","city":null,"distance_km":null,"photo_version":null,
                    "background_version":null,"background_crop":null}],
         "next_offset":24}
        """#.utf8)
        let page = try PublicDirectory.decodePage(data)
        XCTAssertEqual(page.nextOffset, 24)
        let mika = page.people[0]
        XCTAssertEqual(mika.name, "mika_42", "an empty public name falls back to the username")
        XCTAssertEqual(mika.city, "Berlin")
        XCTAssertEqual(mika.distanceKm, 3)
        XCTAssertFalse(mika.messageRequests)
        XCTAssertEqual(mika.crop.header.y, 0.25, accuracy: 0.001)
        let jo = page.people[1]
        XCTAssertNil(jo.city)
        XCTAssertNil(jo.backgroundCrop)
        XCTAssertTrue(jo.messageRequests, "missing means open")
        XCTAssertEqual(jo.crop, .default)
        XCTAssertNil(try PublicDirectory.decodePage(Data(#"{"people":[],"next_offset":null}"#.utf8)).nextOffset)
    }

    func testCardIdsLocationAndImages() throws {
        var mika = entry("a1", city: "Berlin", km: 0)
        mika.photoVersion = 2
        mika.backgroundVersion = 5
        let guestCard = PublicDirectory.person(mika, api: api)
        XCTAssertEqual(guestCard.id, "public-preview:a1")
        XCTAssertEqual(guestCard.location, "Berlin")
        XCTAssertEqual(guestCard.homeCity, "Berlin")
        XCTAssertFalse(guestCard.connected)
        XCTAssertEqual(guestCard.avatar, "https://api.example.org/api/people/a1/profile-image?size=thumb&v=2")
        XCTAssertEqual(guestCard.background?.card, "https://api.example.org/api/people/a1/profile-background?size=card&v=5")
        XCTAssertEqual(guestCard.background?.header, "https://api.example.org/api/people/a1/profile-background?size=header&v=5")
        let accountCard = PublicDirectory.person(mika, api: api, signedIn: true)
        XCTAssertEqual(accountCard.id, "acct:a1", "signed in: the live account id, so the profile page with Message works")
        XCTAssertNil(PublicDirectory.person(entry("a2"), api: api).background, "no background version: none")
        XCTAssertEqual(PublicDirectory.accountId("acct:a1"), "a1")
        XCTAssertEqual(PublicDirectory.accountId("public-preview:a1"), "a1")
        XCTAssertEqual(PublicDirectory.accountId("a1"), "a1")
    }

    func testNearIsTheCityRoundedToOneDecimal() throws {
        XCTAssertEqual(PublicDirectory.near(GeoPoint(latitude: 52.5200, longitude: 13.4049)), "52.5,13.4")
        XCTAssertEqual(PublicDirectory.near(GeoPoint(latitude: -33.86, longitude: 151.21)), "-33.9,151.2")
        XCTAssertEqual(PublicDirectory.near(GeoPoint(latitude: -0.04, longitude: 0.04)), "0.0,0.0")
        XCTAssertNil(PublicDirectory.near(nil))
        XCTAssertNil(PublicDirectory.near(GeoPoint(latitude: 91, longitude: 0)))
        let fixtures = try SocialHubKitTests.fixtures()
        let grouper = ListGrouper(knownCities: fixtures.knownCities)
        let berlin = try XCTUnwrap(grouper.knownCity("Berlin"))
        XCTAssertEqual(PublicDirectory.near(ownCityPoint: nil, contextCity: "Berlin", grouper: grouper), PublicDirectory.near(berlin))
        XCTAssertEqual(PublicDirectory.near(ownCityPoint: GeoPoint(latitude: 48.14, longitude: 11.58), contextCity: "Berlin", grouper: grouper),
                       "48.1,11.6", "your own public city wins")
        XCTAssertEqual(PublicDirectory.peopleURL(api: api, near: "52.5,13.4", offset: 24).absoluteString,
                       "https://api.example.org/api/public/people?near=52.5,13.4&offset=24&limit=24")
        XCTAssertEqual(PublicDirectory.peopleURL(api: api, near: nil, offset: 0).query, "offset=0&limit=24")
        XCTAssertEqual(PublicDirectory.personURL(api: api, id: "acct:a1").path, "/api/public/people/a1")
    }

    func testPagesLoadInTurnDeduplicateAndHoldTheFillerBack() {
        var state = PublicDirectoryState(near: "52.5,13.4")
        XCTAssertFalse(state.fillerReady)
        XCTAssertEqual(state.begin(), 0)
        XCTAssertNil(state.begin(), "one request at a time")
        state.apply(DirectoryPage(people: [entry("a1"), entry("a2")], nextOffset: 24), offset: 0)
        XCTAssertTrue(state.hasMore)
        XCTAssertFalse(state.fillerReady)
        XCTAssertTrue(state.shouldLoadMore(visibleIndex: 1))
        XCTAssertEqual(state.begin(), 24)
        state.apply(DirectoryPage(people: [entry("a2"), entry("a3")], nextOffset: nil), offset: 24)
        XCTAssertEqual(state.people.map(\.id), ["a1", "a2", "a3"], "an id already shown is skipped")
        XCTAssertFalse(state.hasMore)
        XCTAssertTrue(state.fillerReady, "after the last page the filler shows")
        XCTAssertNil(state.begin())
        XCTAssertFalse(state.shouldLoadMore(visibleIndex: 2))

        // A refresh replaces the list from the first page.
        XCTAssertEqual(state.begin(refresh: true), 0)
        state.apply(DirectoryPage(people: [entry("a9")], nextOffset: 24), offset: 0)
        XCTAssertEqual(state.people.map(\.id), ["a9"])
        XCTAssertEqual(state.nextOffset, 24)

        // A refresh whose first page is unchanged keeps the further (cached) pages.
        var cachedState = PublicDirectoryState()
        _ = cachedState.begin()
        cachedState.apply(DirectoryPage(people: [entry("a1"), entry("a2")], nextOffset: 2), offset: 0)
        _ = cachedState.begin()
        cachedState.apply(DirectoryPage(people: [entry("a3")], nextOffset: 3), offset: 2)
        XCTAssertEqual(cachedState.begin(refresh: true), 0)
        cachedState.apply(DirectoryPage(people: [entry("a1"), entry("a2")], nextOffset: 2), offset: 0)
        XCTAssertEqual(cachedState.people.map(\.id), ["a1", "a2", "a3"])
        XCTAssertEqual(cachedState.nextOffset, 3, "the next page still follows the kept ones")

        // A failure lets the filler show.
        var failing = PublicDirectoryState()
        _ = failing.begin()
        failing.fail()
        XCTAssertTrue(failing.fillerReady)
        XCTAssertFalse(failing.loading)
        XCTAssertFalse(failing.shouldLoadMore(visibleIndex: 0))
        failing.reset(near: "48.1,11.6")
        XCTAssertEqual(failing, PublicDirectoryState(near: "48.1,11.6"))
    }

    func testOrderNearestFirstThenCityWithoutDistanceThenAroundTheWorld() {
        let list = [entry("none1"), entry("lyon", city: "Lyon"), entry("far", city: "Porto", km: 2300),
                    entry("here", city: "Berlin", km: 0), entry("none2"), entry("near", city: "Potsdam", km: 27),
                    entry("here2", city: "Berlin", km: 0), entry("aachen", city: "Aachen")]
        XCTAssertEqual(PublicDirectory.ordered(list).map(\.id),
                       ["here", "here2", "near", "far", "lyon", "aachen", "none1", "none2"])
    }

    func testProfilesFilterSearchAndExclude() {
        let list = [entry("a1", city: "Berlin", km: 0), entry("a2", city: "Lyon"), entry("a1", city: "Berlin", km: 0)]
        XCTAssertEqual(PublicDirectory.profiles(list, filter: .all, interests: [], search: "", api: api, signedIn: true).map(\.id),
                       ["acct:a1", "acct:a2"], "deduplicated")
        XCTAssertEqual(PublicDirectory.profiles(list, filter: .discover, interests: [], search: "lyon", api: api, signedIn: false).map(\.id),
                       ["public-preview:a2"])
        XCTAssertTrue(PublicDirectory.profiles(list, filter: .met, interests: [], search: "", api: api, signedIn: true).isEmpty)
        XCTAssertTrue(PublicDirectory.profiles(list, filter: .all, interests: ["music"], search: "", api: api, signedIn: true).isEmpty)
        XCTAssertEqual(PublicDirectory.profiles(list, filter: .all, interests: [], search: "", api: api, signedIn: true, exclude: ["a1"]).map(\.id),
                       ["acct:a2"])
        XCTAssertEqual(PublicDirectory.distances(list, signedIn: true), ["acct:a1": 0])
    }

    func testRefreshMergesInPlaceWithoutReshufflingVisibleCards() {
        var state = PublicDirectoryState(near: "52.5,13.4")
        _ = state.begin()
        state.apply(DirectoryPage(people: [entry("a1"), entry("a2"), entry("a3")], nextOffset: 3), offset: 0)
        _ = state.begin()
        state.apply(DirectoryPage(people: [entry("a4")], nextOffset: nil), offset: 3)
        XCTAssertEqual(state.begin(refresh: true), 0)
        // a2 changed, a1 moved down on the server, a3 is gone, a9 is new.
        state.apply(DirectoryPage(people: [entry("a2", city: "Lyon"), entry("a1"), entry("a9")], nextOffset: 3), offset: 0)
        XCTAssertEqual(state.people.map(\.id), ["a1", "a2", "a9", "a4"], "kept order, new after the refreshed block, later pages kept")
        XCTAssertEqual(state.people[1].city, "Lyon", "a changed card updates in place")
        XCTAssertNil(state.people.first { $0.id == "a3" }, "gone from the refreshed range")
    }

    func testAnotherCityReplacesTheListOnlyWhenItsFirstPageArrives() {
        var state = PublicDirectoryState(near: "52.5,13.4")
        _ = state.begin()
        state.apply(DirectoryPage(people: [entry("a1"), entry("a2")], nextOffset: nil), offset: 0)
        var next = PublicDirectoryState(near: "48.1,11.6")
        next.people = state.people
        next.replacing = true
        XCTAssertEqual(next.people.map(\.id), ["a1", "a2"], "the old cards stay meanwhile")
        XCTAssertEqual(next.begin(), 0)
        next.apply(DirectoryPage(people: [entry("b1")], nextOffset: nil), offset: 0)
        XCTAssertEqual(next.people.map(\.id), ["b1"])
        XCTAssertFalse(next.replacing)
    }

    func testCacheFilesAreSplitByViewer() {
        XCTAssertNotEqual(PublicDirectory.cacheFile(signedIn: true), PublicDirectory.cacheFile(signedIn: false))
        XCTAssertNotEqual(PublicDirectory.cacheFile(signedIn: true), PublicDirectory.legacyCacheFile)
        XCTAssertNotEqual(PublicDirectory.cacheFile(signedIn: false), PublicDirectory.legacyCacheFile)
    }

    func testTheOwnCityIsRememberedAndUsedBeforeTheProfileLoads() {
        let defaults = UserDefaults(suiteName: "DirectoryMemoryTests-\(UUID().uuidString)")!
        XCTAssertNil(DirectoryMemory.recall(defaults: defaults))
        DirectoryMemory.remember(account: "me1", near: "48.1,11.6", defaults: defaults)
        let recalled = DirectoryMemory.recall(defaults: defaults)
        XCTAssertEqual(recalled, DirectoryMemory.Entry(account: "me1", near: "48.1,11.6"))
        let grouper = ListGrouper(knownCities: [:])
        XCTAssertEqual(PublicDirectory.near(ownCityPoint: nil, profileLoaded: false, remembered: recalled?.near,
                                            contextCity: "Berlin", grouper: grouper), "48.1,11.6", "no Berlin while the profile loads")
        XCTAssertEqual(PublicDirectory.near(ownCityPoint: GeoPoint(latitude: 52.52, longitude: 13.4), profileLoaded: true,
                                            remembered: recalled?.near, contextCity: "Berlin", grouper: grouper), "52.5,13.4")
        DirectoryMemory.forget(defaults: defaults)
        XCTAssertNil(DirectoryMemory.recall(defaults: defaults))
    }

    func testCacheRoundTripKeepsTheFirstPagesForTheSameCity() throws {
        var state = PublicDirectoryState(near: "52.5,13.4")
        _ = state.begin()
        state.apply(DirectoryPage(people: (0..<120).map { entry("p\($0)") }, nextOffset: 120), offset: 0)
        let saved = Date(timeIntervalSince1970: 1_796_000_000)
        let data = try PublicDirectory.encodeCache(state, signedIn: true, now: saved)
        let cached = try XCTUnwrap(PublicDirectory.decodeCache(data, near: "52.5,13.4", signedIn: true, now: saved.addingTimeInterval(3600)))
        XCTAssertEqual(cached.people.count, PublicDirectory.cacheLimit)
        XCTAssertEqual(cached.nextOffset, PublicDirectory.cacheLimit)
        XCTAssertTrue(cached.loaded)
        XCTAssertFalse(cached.loading)
        XCTAssertNil(PublicDirectory.decodeCache(data, near: "48.1,11.6", signedIn: true, now: saved), "another city: start over")
        XCTAssertNil(PublicDirectory.decodeCache(data, near: "52.5,13.4", signedIn: false, now: saved), "visitors don't reuse an account's cache")
        XCTAssertNil(PublicDirectory.decodeCache(data, near: "52.5,13.4", signedIn: true, now: saved.addingTimeInterval(25 * 3600)), "older than a day")
        XCTAssertNil(PublicDirectory.decodeCache(Data("nope".utf8), near: "52.5,13.4", signedIn: true))
    }

}

// MARK: Live ops

@MainActor
final class LivePublicDirectoryTests: XCTestCase {

    func signedIn() async throws -> (LiveSession, FakeBridge) {
        let bridge = FakeBridge()
        let store = LocalProfileStore(defaults: UserDefaults(suiteName: "PublicDirectoryTests-\(UUID().uuidString)")!)
        store.accept(name: "ari")
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let session = LiveSession(client: client, profileStore: store, autoPoll: false, sleep: { _ in })
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        return (session, bridge)
    }

    func testLiveDirectoryPagesAndOnePerson() async throws {
        let (session, bridge) = try await signedIn()
        bridge.directoryPages[24] = ["people": [["id": "a3", "username": "lu", "name": "Lu", "city": "Potsdam", "distance_km": 27,
                                                 "photo_version": .null, "background_version": .null, "message_requests": true]],
                                     "next_offset": .null]
        let page = try await session.directory(near: "52.5,13.4", offset: 24)
        XCTAssertEqual(bridge.args(of: "directory"), ["near": "52.5,13.4", "offset": 24])
        XCTAssertEqual(page.people.map(\.id), ["a3"])
        XCTAssertNil(page.nextOffset)
        _ = try await session.directory(near: nil)
        XCTAssertEqual(bridge.args(of: "directory"), ["offset": 0], "no near: the server uses your own public city")

        let mika = try await session.directoryPerson("acct:a1")
        XCTAssertEqual(bridge.args(of: "directory_person"), ["id": "a1"])
        XCTAssertEqual(mika.name, "Mika")
        XCTAssertEqual(mika.photoVersion, 2)
    }
}
