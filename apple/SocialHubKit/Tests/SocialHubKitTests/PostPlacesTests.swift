// Naming an exact post spot on the device (owner request, 29 Nov 2026): venue and city when a
// named place is within 60 m, else the city; never the bare "Exact spot". The pinned latest own
// post links to the next older one ("Show my older posts"), and the map focus zooms like the web.
// Web counterparts: frontend/tests/unit/post-place.spec.ts, frontend/src/lib/post-place-name.ts,
// frontend/src/lib/pages/PostsPage.tsx (olderOwn), frontend/src/lib/components/PeopleMap.tsx (zoom 16).
import XCTest
@testable import SocialHubKit

final class PostPlacesTests: XCTestCase {
    private let spot = GeoPoint(latitude: 52.5132, longitude: 13.4537)

    func testANamedVenueNextToTheSpotIsTheVenueAndItsCity() {
        let name = PostPlaces.placeName([
            PlaceCandidate(name: "Mainzer Straße", locality: "Berlin", point: GeoPoint(latitude: 52.5131, longitude: 13.4536), kind: .other),
            PlaceCandidate(name: "xHain Hack & Makespace", locality: "Berlin", point: GeoPoint(latitude: 52.51325, longitude: 13.45375), kind: .venue),
        ], spot: spot)
        XCTAssertEqual(name, "xHain Hack & Makespace, Berlin")
    }

    func testTheClosestVenueWinsAndAnAreaWithoutAPointCountsAsTheFarthest() {
        let name = PostPlaces.placeName([
            PlaceCandidate(name: "Berlin", kind: .city),
            PlaceCandidate(name: "Volkspark Friedrichshain", kind: .venue),
            PlaceCandidate(name: "Far Café", point: GeoPoint(latitude: 52.5136, longitude: 13.4537), kind: .venue),
            PlaceCandidate(name: "Near Café", point: GeoPoint(latitude: 52.51322, longitude: 13.4537), kind: .venue),
        ], spot: spot)
        XCTAssertEqual(name, "Near Café, Berlin")
        XCTAssertEqual(PostPlaces.placeName([PlaceCandidate(name: "Volkspark Friedrichshain", locality: "Berlin", kind: .venue)], spot: spot),
                       "Volkspark Friedrichshain, Berlin")
    }

    func testWithoutAVenueNearbyTheSpotIsItsCity() {
        XCTAssertEqual(PostPlaces.placeName([
            PlaceCandidate(name: "Far Café", locality: "Berlin", point: GeoPoint(latitude: 52.52, longitude: 13.46), kind: .venue),
            PlaceCandidate(name: "Berlin", point: GeoPoint(latitude: 52.52, longitude: 13.405), kind: .city),
        ], spot: spot), "Berlin")
        XCTAssertNil(PostPlaces.placeName([], spot: spot))
        // A venue named like its city is just the city.
        XCTAssertEqual(PostPlaces.placeName([PlaceCandidate(name: "Berlin", locality: "Berlin", point: spot, kind: .venue)], spot: spot), "Berlin")
    }

    func testOfflineTheSpotIsTheNearestKnownCityElseAPinnedSpot() {
        XCTAssertEqual(PostPlaces.nearestKnownCity(spot), "Berlin")
        XCTAssertEqual(PostPlaces.name(for: spot, candidates: []), "Berlin")
        XCTAssertEqual(PostPlaces.name(for: GeoPoint(latitude: 0, longitude: 0), candidates: []), "Pinned spot")
        XCTAssertEqual(PostPlaces.nearestKnownCity(GeoPoint(latitude: 52.39, longitude: 13.07)), "Potsdam")
    }

    func testOlderPostsLabelledExactSpotReadAsTheNearestKnownCity() {
        let old = PostLocation.make(precision: "exact", label: PostPlaces.genericSpot, latitude: spot.latitude, longitude: spot.longitude)
        XCTAssertEqual(PostPlaces.placeText(old), "Near Berlin")
        XCTAssertEqual(PostLocations.text(old), "Near Berlin")
        XCTAssertEqual(PostPlaces.placeText(.make(precision: "exact", label: PostPlaces.genericSpot, latitude: 0, longitude: 0)), "Pinned spot")
        XCTAssertEqual(PostPlaces.placeText(.make(precision: "exact", label: "Neighbourhood Garden, Berlin", latitude: spot.latitude, longitude: spot.longitude)),
                       "Neighbourhood Garden, Berlin")
        XCTAssertEqual(PostPlaces.placeText(.make(precision: "country", label: "Portugal", latitude: 39.4, longitude: -8.2)), "Portugal (country)")
        XCTAssertEqual(PostPlaces.showOnMapLabel(old), "Show Near Berlin on the map")
        XCTAssertTrue(SearchText.matchesPost("near berlin", post: Post.composed(id: "x", authorId: "a", text: "", time: "now", audience: "met", location: old), author: ""))
    }

    func testTheComposerStoresTheNameItLookedUp() {
        let me = Person(id: "me", name: "Me", handle: "@me", location: "Berlin", tagline: "", about: "", avatar: "", cover: "",
                        connected: false, following: false, mutual: 0, interests: [], currentCity: "Berlin", homeCity: "Berlin",
                        country: "Germany", closeFriend: false)
        let grouper = ListGrouper(knownCities: PostPlaces.knownCities)
        let named = PostLocations.location(.exact, me: me, exact: GeoPoint(latitude: 52.513204, longitude: 13.453696),
                                           exactName: "xHain Hack & Makespace, Berlin", grouper: grouper)
        XCTAssertEqual(named?.label, "xHain Hack & Makespace, Berlin")
        XCTAssertEqual(named?.latitude, 52.5132)
        XCTAssertEqual(named?.longitude, 13.4537)
        XCTAssertEqual(PostLocations.location(.exact, me: me, exact: spot, grouper: grouper)?.label, "Exact spot")
        XCTAssertEqual(PostPlaces.naming, "Naming the place…")
    }

    func testTheKnownCitiesAreTheFixtureTable() throws {
        XCTAssertEqual(PostPlaces.knownCities, try SocialHubKitTests.fixtures().knownCities)
    }

    func testTheMapFocusShowsTheWebZoom16Span() {
        // 390pt wide at zoom 16: about 0.0084° of longitude (about 570 m at Berlin's latitude).
        XCTAssertEqual(PostMapFocus.longitudeSpan(width: 390), 390 * 360 / (256 * 65_536), accuracy: 1e-12)
        XCTAssertEqual(PostMapFocus.longitudeSpan(width: 256), 360 / 65_536, accuracy: 1e-12)
    }

    func testShowMyOlderPostsPointsAtThePostAfterTheLatestOwnOne() throws {
        let posts = try SocialHubKitTests.fixtures().posts
        XCTAssertEqual(PostCircles.latestOwnPost(in: posts, userID: "me")?.id, "my-workbench-update")
        // By the fixtures' createdAt (web PostsPage `dateOfPost`): Oct 22, then Oct 21 (the
        // expanded demo post), then Monday Oct 19 (my-community-note).
        XCTAssertEqual(PostCircles.ownPostsNewestFirst(posts, userID: "me").prefix(3).map(\.id),
                       ["my-workbench-update", "demo-post-balcony-morning", "my-community-note"])
        XCTAssertEqual(PostCircles.olderOwnPost(in: posts, userID: "me")?.id, "demo-post-balcony-morning")
        XCTAssertEqual(PostCircles.olderOwnPost(in: posts.filter { !$0.id.hasPrefix("demo-post-") }, userID: "me")?.id, "my-community-note")
        let one = [Post.composed(id: "only", authorId: "me", text: "", time: "2 min ago", audience: "met")]
        XCTAssertNil(PostCircles.olderOwnPost(in: one, userID: "me"))
        let ordered = PostCircles.ownPostsNewestFirst([
            Post.composed(id: "undated", authorId: "me", text: "", time: "someday", audience: "met"),
            Post.composed(id: "old", authorId: "me", text: "", time: "3 hours ago", audience: "met"),
            Post.composed(id: "other", authorId: "lena", text: "", time: "1 min ago", audience: "met"),
            Post.composed(id: "new", authorId: "me", text: "", time: "2 min ago", audience: "met"),
        ], userID: "me")
        XCTAssertEqual(ordered.map(\.id), ["new", "old", "undated"])
    }
}
