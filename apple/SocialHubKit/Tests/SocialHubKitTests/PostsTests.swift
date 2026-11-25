// Posts logic: circles, list headings, locations, likes and map clustering.
// Web counterparts: frontend/src/lib/circles.ts, frontend/src/lib/post-location.ts,
// frontend/src/lib/pages/PostsPage.tsx
import XCTest
@testable import SocialHubKit

final class PostsTests: XCTestCase {
    func person(_ id: String, connected: Bool = true, close: Bool = false, city: String? = "Berlin", following: Bool = false) -> Person {
        Person(id: id, name: id.capitalized, handle: "@\(id)", location: city ?? "", tagline: "", about: "",
               avatar: "/images/\(id).jpg", cover: "", connected: connected, following: following, mutual: 0,
               interests: [], currentCity: city, homeCity: city, country: "Germany", closeFriend: close)
    }

    func post(_ id: String, by author: String, audience: String = "met", time: String = "2 min ago") -> Post {
        Post.composed(id: id, authorId: author, text: "Hello \(id)", time: time, audience: audience)
    }

    var grouper: ListGrouper {
        ListGrouper(knownCities: ["berlin": GeoPoint(latitude: 52.52, longitude: 13.405),
                                  "hamburg": GeoPoint(latitude: 53.5511, longitude: 9.9937)])
    }

    func testCirclesHideMetPostsFromStrangersAndGroupByTier() {
        let me = person("me")
        let people = [person("marco", close: true), person("noah", city: "Hamburg"), person("stranger", connected: false, city: nil)]
        let posts = [post("a", by: "marco"), post("b", by: "stranger"), post("c", by: "noah"), post("d", by: "me")]
        let circles = PostCircles.circles(posts: posts, people: people, me: me)
        XCTAssertEqual(circles.map(\.id), ["current:berlin", "current:hamburg"])
        XCTAssertEqual(circles[0].posts.map(\.id), ["a", "d"])
        let groups = PostCircles.listGroups(circles, sort: .nearby, me: me, people: people, grouper: grouper)
        XCTAssertEqual(groups.first?.heading?.kicker, "Your posts")
        XCTAssertEqual(groups.dropFirst().first?.heading?.kicker, "Posts from close friends nearby")
        XCTAssertEqual(groups.dropFirst().first?.heading?.title, "Berlin")
    }

    func testDiscoverAndAudienceFilters() {
        let me = person("me")
        let people = [person("marco"), person("pub", connected: false, city: nil, following: true)]
        let posts = [post("a", by: "marco"), post("b", by: "pub", audience: "public")]
        let discover = PostCircles.circles(posts: posts, people: people, me: me, filter: .discover)
        XCTAssertEqual(discover.map(\.title), ["Public posts to discover"])
        let met = PostCircles.circles(posts: posts, people: people, me: me, audience: .met)
        XCTAssertEqual(met.flatMap(\.posts).map(\.id), ["a"])
        let search = PostCircles.circles(posts: posts, people: people, me: me, search: "PUB")
        XCTAssertEqual(search.flatMap(\.posts).map(\.id), ["b"])
    }

    func testLatestOwnPostUsesTimeAndDoesNotFallBackWhenFiltered() {
        let me = person("me")
        let old = post("old", by: me.id, audience: "public", time: "Yesterday")
        let latest = post("new", by: me.id, audience: "close", time: "2 min ago")
        let other = post("other", by: "marco", time: "1 min ago")
        XCTAssertNil(PostCircles.latestOwnPost(in: [other], userID: me.id))
        let pin = PostCircles.latestOwnPost(in: [old, other, latest], userID: me.id)
        XCTAssertEqual(pin?.id, latest.id)
        XCTAssertTrue(PostCircles.circles(posts: [latest], people: [], me: me, audience: .public).isEmpty)
        XCTAssertEqual(PostCircles.circles(posts: [latest], people: [], me: me, audience: .close, search: "NEW")
            .flatMap(\.posts).map(\.id), [latest.id])
    }

    func testLocationsAndLikes() {
        let me = person("me")
        XCTAssertEqual(PostLocations.location(.city, me: me, exact: nil, grouper: grouper)?.label, "Berlin")
        XCTAssertEqual(PostLocations.location(.country, me: me, exact: nil, grouper: grouper).map(PostLocations.text), "Germany (country)")
        let exact = PostLocations.location(.exact, me: me, exact: GeoPoint(latitude: 52.1234567, longitude: 13.7654321), grouper: grouper)
        XCTAssertEqual(exact?.latitude, 52.12346)
        XCTAssertNil(PostLocations.location(.none, me: me, exact: nil, grouper: grouper))
        var item = post("a", by: "me")
        item.toggleLike()
        XCTAssertEqual(item.likes, 1)
        XCTAssertTrue(item.liked)
        item.toggleLike()
        XCTAssertEqual(item.likes, 0)
        XCTAssertEqual(PostCircles.commenterId(Comment(id: "1", author: "Me", text: "hi"), me: me), "me")
        XCTAssertEqual(PostCircles.commenterId(Comment(id: "2", author: "Lena", text: "hi"), me: me), "lena")
    }

    func testPostTimeUsesCreationDateAndLocalCalendar() throws {
        let date = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-11-25T08:00:00Z"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let locale = Locale(identifier: "en_US")
        var item = post("recent", by: "me", time: "Just now")
        item.createdAt = date
        for (elapsed, expected) in [
            (30.0, "just now"), (120.0, "2 min ago"), (3_540.0, "59 min ago"),
            (3_600.0, "1 hour ago"), (18_000.0, "today, 8:00 AM"),
            (86_400.0, "yesterday, 8:00 AM")
        ] {
            let actual = PostTime.label(item, now: date.addingTimeInterval(elapsed), calendar: calendar, locale: locale)
                .replacingOccurrences(of: "\u{202F}", with: " ")
            XCTAssertEqual(actual, expected)
        }
        XCTAssertEqual(PostTime.label(item, now: date.addingTimeInterval(3_600), compact: true, calendar: calendar, locale: locale), "1 h")
    }

    func testClusteringMergesNearbyPins() {
        let berlin = GeoPoint(latitude: 52.52, longitude: 13.405)
        let pins = [
            PostPin(id: "a", name: "A", avatar: "", precision: "city", place: "Berlin", point: berlin),
            PostPin(id: "b", name: "B", avatar: "", precision: "city", place: "Berlin", point: berlin),
            PostPin(id: "c", name: "C", avatar: "", precision: "city", place: "Hamburg", point: GeoPoint(latitude: 53.55, longitude: 9.99)),
        ]
        let viewport = MapViewport(center: berlin, latitudeDelta: 4, longitudeDelta: 6, width: 402, height: 874)
        let clusters = PinClustering.clusters(pins, viewport: viewport)
        XCTAssertEqual(clusters.map(\.count), [2, 1])
        XCTAssertTrue(clusters[0].inseparable)
        let centre = viewport.project(berlin)
        XCTAssertEqual(centre.x, 201, accuracy: 0.01)
        // Mercator: the centre latitude sits a little below the middle of a ±2° span.
        XCTAssertEqual(centre.y, 447, accuracy: 2)
        XCTAssertNotNil(PinClustering.fit(pins.map(\.point)))
    }
}
