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

    func testVisiblePostsHideMetPostsFromStrangersAndGroupByCircles() {
        let me = person("me")
        let people = [person("marco", close: true), person("noah", city: "Hamburg"), person("stranger", connected: false, city: nil)]
        let posts = [post("a", by: "marco"), post("b", by: "stranger"), post("c", by: "noah"), post("d", by: "me")]
        let visible = PostCircles.visiblePosts(posts, people: people, me: me)
        XCTAssertEqual(visible.map(\.id), ["a", "c", "d"])
        let authors = Dictionary(uniqueKeysWithValues: (people + [me]).map { ($0.id, $0) })
        let groups = PostCircles.listGroups(visible.filter { $0.authorId != me.id }, sort: .nearby, me: me,
                                            authorOf: { authors[$0] }, grouper: grouper)
        XCTAssertEqual(groups.map { $0.heading?.kicker ?? "" },
                       ["Posts from close friends nearby", "Posts from people you've met in other cities"])
        XCTAssertEqual(groups.map { $0.heading?.title ?? "" }, ["Berlin", "Hamburg"])
        XCTAssertEqual(groups.map(\.key), ["circle-a:city:berlin", "circle-d:city:hamburg"])
    }

    func testFillerAuthorsOnlyShowPublicPostsAndComeLast() {
        let me = person("me")
        var filler = person("sample", close: true)
        filler.dummy = true
        let people = [filler, person("noah", city: "Hamburg"), person("example-person-3", close: true)]
        let posts = [post("f1", by: "sample", audience: "met"), post("f2", by: "sample", audience: "public"),
                     post("n", by: "noah"), post("e", by: "example-person-3", audience: "close")]
        let visible = PostCircles.visiblePosts(posts, people: people, me: me)
        XCTAssertEqual(visible.map(\.id), ["f2", "n"])
        XCTAssertTrue(PostCircles.visiblePosts(posts, people: people, me: me, filter: .close).isEmpty)
        let authors = Dictionary(uniqueKeysWithValues: people.map { ($0.id, $0) })
        let groups = PostCircles.listGroups(visible, sort: .nearby, me: me, authorOf: { authors[$0] }, grouper: grouper)
        XCTAssertEqual(groups.map(\.key), ["circle-d:city:hamburg", "circle-e:city:berlin"])
        XCTAssertEqual(groups.last?.heading?.kicker, "Posts from other people nearby")
    }

    func testDiscoverAndAudienceFilters() {
        let me = person("me")
        let people = [person("marco"), person("pub", connected: false, city: nil, following: true)]
        let posts = [post("a", by: "marco"), post("b", by: "pub", audience: "public")]
        XCTAssertEqual(PostCircles.visiblePosts(posts, people: people, me: me, filter: .discover).map(\.id), ["b"])
        XCTAssertEqual(PostCircles.visiblePosts(posts, people: people, me: me, audience: .met).map(\.id), ["a"])
        XCTAssertEqual(PostCircles.visiblePosts(posts, people: people, me: me, search: "PUB").map(\.id), ["b"])
    }

    func testLatestOwnPostUsesTimeAndDoesNotFallBackWhenFiltered() {
        let me = person("me")
        let old = post("old", by: me.id, audience: "public", time: "Yesterday")
        let latest = post("new", by: me.id, audience: "close", time: "2 min ago")
        let other = post("other", by: "marco", time: "1 min ago")
        XCTAssertNil(PostCircles.latestOwnPost(in: [other], userID: me.id))
        let pin = PostCircles.latestOwnPost(in: [old, other, latest], userID: me.id)
        XCTAssertEqual(pin?.id, latest.id)
        XCTAssertTrue(PostCircles.visiblePosts([latest], people: [], me: me, audience: .public).isEmpty)
        XCTAssertEqual(PostCircles.visiblePosts([latest], people: [], me: me, audience: .close, search: "NEW").map(\.id), [latest.id])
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
