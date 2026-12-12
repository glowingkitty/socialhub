import Foundation
import XCTest
@testable import SocialHubKit

final class PostPollTests: XCTestCase {
    func testPollProjectionAndLocalResults() throws {
        let wire: JSONValue = ["id": "garden", "body_access": "available", "text": "",
                               "visibility": "public", "poll": ["questions": [
                                ["prompt": "Which name?", "options": ["The Harbour", "The Greenhouse"]]
                               ]]]
        let post = try XCTUnwrap(LivePosts.post(wire, authorId: "host"))
        let poll = try XCTUnwrap(post.poll)
        XCTAssertEqual(poll.coreValue, wire["poll"])
        XCTAssertTrue(poll.complete)
        XCTAssertEqual(PostPollResults(local: poll, answers: [1]).totals, [[0, 1]])
        XCTAssertEqual(PostPollResults(local: poll, answers: nil).totals, [[0, 0]])
    }

    func testDraftCanKeepIncompleteQuestionnaireWithoutCaptionOrMedia() throws {
        let poll = PostPollDefinition(questions: [.init(prompt: " Which name? ", options: ["A", " a "])])
        let draft = StoredPostDraft(text: "", audience: "met", poll: poll)
        XCTAssertFalse(draft.isEmpty)
        let restored = try JSONDecoder().decode(StoredPostDraft.self, from: JSONEncoder().encode(draft))
        XCTAssertEqual(restored.poll, poll)
        XCTAssertFalse(restored.poll?.normalized.complete ?? true)
    }
}
