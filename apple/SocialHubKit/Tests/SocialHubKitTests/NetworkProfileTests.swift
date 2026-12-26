import XCTest
@testable import SocialHubKit

final class NetworkProfileTests: XCTestCase {
    func testAPageOnlyWhereTheHandleSaysWhichOne() {
        XCTAssertEqual(NetworkProfile.url(service: "bluesky", handle: "@ada.example.org")?.absoluteString, "https://bsky.app/profile/ada.example.org")
        XCTAssertEqual(NetworkProfile.url(service: "mastodon", handle: "@ada@social.example.org")?.absoluteString, "https://social.example.org/@ada")
        XCTAssertEqual(NetworkProfile.url(service: "instagram", handle: "ada_l")?.absoluteString, "https://www.instagram.com/ada_l/")
        for handle in [nil, "", "ada", "@ada@localhost", "a@b@example.org", "ada@exa mple.org"] {
            XCTAssertNil(NetworkProfile.url(service: "mastodon", handle: handle))
        }
        XCTAssertNil(NetworkProfile.url(service: "linkedin", handle: "ada"))
        XCTAssertNil(NetworkProfile.url(service: "bluesky", handle: "ada/../x"))
    }

    func testTheOwnLimitCountsLikeTheWebAndMarksWhereItIsPassed() {
        XCTAssertNil(PostTextLimit.overflowStart(String(repeating: "a", count: PostTextLimit.limit)))
        let text = "😀" + String(repeating: "a", count: PostTextLimit.limit)
        XCTAssertEqual(PostTextLimit.overflowStart(text), PostTextLimit.limit + 1)
        XCTAssertEqual(TextOverflow.split(text, at: PostTextLimit.limit + 1).over, "a")
    }
}
