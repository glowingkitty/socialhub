// "Your latest post" (owner decision, 5 Dec 2026): the grid row holds only own media posts, one per
// column, newest first, and never someone else's post; the row's meta line is "time · place".
// Web counterparts: frontend/src/lib/components/LatestOwnPost.tsx, frontend/src/lib/pages/PostsPage.tsx
// (`ownMedia`), frontend/tests/flows/latest-own-post.spec.ts.
import XCTest
@testable import SocialHubKit

final class LatestOwnPostsTests: XCTestCase {
    func testTheGridRowHasOneOwnMediaPostPerColumnAndSkipsTextOnlyPosts() throws {
        let posts = try SocialHubKitTests.fixtures().posts
        for columns in [2, 3] {
            let row = LatestOwnPosts.gridRow(posts, userID: "me", columns: columns)
            XCTAssertEqual(row.count, columns)
            XCTAssertTrue(row.allSatisfy { $0.authorId == "me" && LatestOwnPosts.hasMedia($0) })
            XCTAssertEqual(row.map(\.id), PostCircles.ownPostsNewestFirst(posts, userID: "me").filter(LatestOwnPosts.hasMedia).prefix(columns).map(\.id))
        }
        // The latest own post is text only: it is not in the grid row.
        let latest = try XCTUnwrap(PostCircles.latestOwnPost(in: posts, userID: "me"))
        XCTAssertFalse(LatestOwnPosts.hasMedia(latest))
        XCTAssertFalse(LatestOwnPosts.gridRow(posts, userID: "me", columns: 3).contains { $0.id == latest.id })
        XCTAssertEqual(LatestOwnPosts.gridRow(posts, userID: "me", columns: 8).count, LatestOwnPosts.gridMax)
    }

    func testNoOwnMediaPostsMeansNoGridRow() {
        let text = Post.composed(id: "text", authorId: "me", text: "Only words", time: "2 min ago", audience: "met")
        XCTAssertTrue(LatestOwnPosts.gridRow([text], userID: "me", columns: 2).isEmpty)
        XCTAssertTrue(LatestOwnPosts.gridRow([], userID: "me", columns: 3).isEmpty)
    }

    func testTheRowNamesTheTimeAndPlaceAndAMediaPostWithoutText() throws {
        var post = Post.composed(id: "p", authorId: "me", text: "  ", time: "2 min ago", audience: "met")
        post.image = "media:post/p"
        XCTAssertEqual(LatestOwnPosts.rowText(post), "Photo")
        post.location = PostLocation(precision: "exact", label: "xHain", latitude: 52.51, longitude: 13.45)
        XCTAssertTrue(LatestOwnPosts.meta(post, now: Date()).hasSuffix(" · xHain"))
        post.text = "Hello"
        XCTAssertEqual(LatestOwnPosts.rowText(post), "Hello")
    }
}
