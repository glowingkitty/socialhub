import XCTest
@testable import SocialHubKit

final class CommunityReviewTests: XCTestCase {
    func testCloudPolicyKeepsDisclosureVersionAndScope() throws {
        let policy = try XCTUnwrap(CommunityReviewPolicy([
            "tier": "cloud_review", "scope": "images_and_text", "version": 8,
            "rules": "Keep it relevant", "acknowledged": true, "cloud_available": true
        ]))
        XCTAssertEqual(policy.tier, .cloudReview)
        XCTAssertEqual(policy.scope, .imagesAndText)
        XCTAssertEqual(policy.version, 8)
        XCTAssertTrue(policy.acknowledged)
        let chat = ChatCommunity(id: "club", title: "Club", moderation: policy)
        let bytes = try JSONEncoder().encode(chat)
        XCTAssertEqual(try JSONDecoder().decode(ChatCommunity.self, from: bytes), chat)
    }

    func testOldChatCacheDecodesWithoutModerationMetadata() throws {
        let bytes = Data(#"{"id":"club","title":"Club"}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(ChatCommunity.self, from: bytes).moderation)
    }
}
