// The guest's live public preview (web GuestBrowse.tsx, PeoplePage publicProfiles, PostsPage
// publicPosts, PostComments public replies): decoding the server JSON, the cards and the filters.
import XCTest
@testable import SocialHubKit

final class PublicPreviewTests: XCTestCase {
    let json = Data("""
    {"people":[{"id":"a1","username":"mika_42","name":"Mika","city":"Berlin"},{"id":"a2","username":"jo","name":"Jo","city":null}],
     "posts":[{"id":"p1","username":"mika_42","text":"Hello Berlin","created_at":"2026-11-27T10:00:00.123Z"},
              {"id":"p2","username":"jo","text":"Coffee?","created_at":"2026-11-26T09:00:00Z"}]}
    """.utf8)

    func testPreviewDecodesIntoCardsThatAreNeverConnected() throws {
        let preview = try PublicPreviewAPI.decodePreview(json)
        XCTAssertEqual(preview.people.count, 2)
        let mika = PublicPreviewAPI.person(preview.people[0])
        XCTAssertEqual(mika.id, "public-preview:a1")
        XCTAssertEqual(mika.name, "Mika")
        XCTAssertEqual(mika.handle, "mika_42")
        XCTAssertEqual(mika.location, "Berlin")
        XCTAssertFalse(mika.connected)
        XCTAssertFalse(mika.following)
        XCTAssertEqual(PublicPreviewAPI.person(preview.people[1]).location, "")

        let post = PublicPreviewAPI.post(preview.posts[0])
        XCTAssertEqual(post.authorId, "public-author:mika_42")
        XCTAssertTrue(PublicPreviewAPI.isPublicAuthor(post.authorId))
        XCTAssertEqual(post.audience, "public")
        XCTAssertEqual(post.likes, 0)
        XCTAssertNotNil(post.createdAt, "fractional seconds parse")
        XCTAssertNotNil(PublicPreviewAPI.post(preview.posts[1]).createdAt)
        XCTAssertEqual(PublicPreviewAPI.author(username: "jo").name, "jo")
    }

    func testPublicMediaAndClearProfilePhotoDecode() throws {
        let data = Data(#"{"people":[{"id":"a1","username":"mika","name":"Mika","photo_version":2}],"posts":[{"id":"p1","author_id":"a1","username":"mika","text":"Video","created_at":"2026-12-03T10:00:00Z","location":{"precision":"city","label":"Berlin","lat_e6":52500000,"lon_e6":13400000},"media":[{"index":0,"mime":"video/mp4","size":888,"preview":true,"feed":true,"poster":false}]}]}"#.utf8)
        let preview = try PublicPreviewAPI.decodePreview(data)
        let api = try XCTUnwrap(URL(string: "https://api.example.org/api"))
        XCTAssertEqual(PublicPreviewAPI.person(preview.people[0], api: api).avatar,
                       "https://api.example.org/api/people/a1/profile-image?size=thumb&v=2")
        let post = PublicPreviewAPI.post(preview.posts[0])
        XCTAssertEqual(post.authorId, "public-author:a1")
        XCTAssertEqual(PublicPreviewAPI.author(username: "mika", accountId: "a1").id, post.authorId)
        XCTAssertEqual(post.location?.label, "Berlin")
        XCTAssertEqual(preview.posts[0].media?.first?.isVideo, true)
        XCTAssertEqual(PublicPreviewAPI.mediaURL(api: api, post: "p1", index: 0, part: .full).path,
                       "/api/public/posts/p1/media/0/full")
    }

    func testProfilesOnlyForNearbyAndDiscoverWithoutInterestsMatchingNameOrCity() throws {
        let preview = try PublicPreviewAPI.decodePreview(json)
        XCTAssertEqual(PublicPreviewAPI.profiles(preview, filter: .all, interests: [], search: "").count, 2)
        XCTAssertEqual(PublicPreviewAPI.profiles(preview, filter: .discover, interests: [], search: "berl").map(\.name), ["Mika"])
        XCTAssertTrue(PublicPreviewAPI.profiles(preview, filter: .met, interests: [], search: "").isEmpty)
        XCTAssertTrue(PublicPreviewAPI.profiles(preview, filter: .all, interests: ["Music"], search: "").isEmpty)
    }

    func testPostsOnlyForAllWithPublicVisibilityMatchingUsernameOrText() throws {
        let preview = try PublicPreviewAPI.decodePreview(json)
        XCTAssertEqual(PublicPreviewAPI.posts(preview, filterAll: true, visibilityAllOrPublic: true, search: "").count, 2)
        XCTAssertEqual(PublicPreviewAPI.posts(preview, filterAll: true, visibilityAllOrPublic: true, search: "COFFEE").map(\.id), ["p2"])
        XCTAssertEqual(PublicPreviewAPI.posts(preview, filterAll: true, visibilityAllOrPublic: true, search: "mika").map(\.id), ["p1"])
        XCTAssertTrue(PublicPreviewAPI.posts(preview, filterAll: false, visibilityAllOrPublic: true, search: "").isEmpty)
        XCTAssertTrue(PublicPreviewAPI.posts(preview, filterAll: true, visibilityAllOrPublic: false, search: "").isEmpty)
    }

    func testPublishedCrosspostLinksArePartOfThePublicCard() throws {
        let data = Data(#"{"id":"p1","username":"mika","text":"Berlin","created_at":"2026-12-03T10:00:00Z","crosspost_links":[{"service":"mastodon","url":"https://example.org/post/1"}]}"#.utf8)
        let post = PublicPreviewAPI.post(try JSONDecoder().decode(PublicPost.self, from: data))
        XCTAssertEqual(post.crosspostLinks, [.init(service: "mastodon", url: "https://example.org/post/1")])
    }

    func testRepliesDecodeAndTheURLsMatchTheServerRoutes() throws {
        let replies = try PublicPreviewAPI.decodeReplies(Data(#"{"replies":[{"id":"r1","author":"jo","text":"Hi"}]}"#.utf8))
        XCTAssertEqual(replies, [Comment(id: "r1", author: "jo", text: "Hi")])
        let api = URL(string: "https://api.example.org/api")!
        XCTAssertEqual(PublicPreviewAPI.previewURL(api: api).absoluteString, "https://api.example.org/api/public/preview")
        XCTAssertEqual(PublicPreviewAPI.repliesURL(api: api, post: "p1").absoluteString, "https://api.example.org/api/public/posts/p1/replies")
        XCTAssertThrowsError(try PublicPreviewAPI.decodePreview(Data("nope".utf8)))
    }
}
