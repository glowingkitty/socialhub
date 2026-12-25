// The remembered audience of a new post (PostAudienceDefault): it never widens a post being written.
import XCTest
@testable import SocialHubKit

final class PostAudienceDefaultTests: XCTestCase {
    private let audiences = ["close", "met", "public"]

    func testAnEmptyComposerTakesTheRememberedAudience() {
        for remembered in audiences {
            for shown in audiences {
                XCTAssertEqual(PostAudienceDefault.arriving(remembered, shown: shown, writing: false), remembered)
            }
        }
    }

    func testALateAnswerNeverWidensAPostBeingWritten() {
        XCTAssertEqual(PostAudienceDefault.arriving("public", shown: "met", writing: true), "met")
        XCTAssertEqual(PostAudienceDefault.arriving("public", shown: "close", writing: true), "close")
        XCTAssertEqual(PostAudienceDefault.arriving("met", shown: "close", writing: true), "close")
    }

    func testALateAnswerMayNarrowAPostBeingWritten() {
        XCTAssertEqual(PostAudienceDefault.arriving("met", shown: "public", writing: true), "met")
        XCTAssertEqual(PostAudienceDefault.arriving("close", shown: "public", writing: true), "close")
        XCTAssertEqual(PostAudienceDefault.arriving("close", shown: "met", writing: true), "close")
    }
}
