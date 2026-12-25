// The over-limit mark in the composer (web tests/unit/text-overflow.spec.ts).
import XCTest
@testable import SocialHubKit

final class TextOverflowTests: XCTestCase {
    private let bluesky = BufferChannel(id: "b", service: "bluesky", name: "ada.example.org")
    private let mastodon = BufferChannel(id: "m", service: "mastodon", name: "Mastodon")

    func testTheEarliestLimitOfTheChosenAccountsWins() {
        let problems: [String: [CrosspostProblem]] = [
            "b": [CrosspostProblem(blocks: true, text: "", constraint: "text", limit: 300, overBy: 88, overFrom: 300)],
            "m": [CrosspostProblem(blocks: true, text: "", constraint: "text", limit: 500, overBy: 12, overFrom: 500)],
        ]
        let overflow = TextOverflow.of(channels: [mastodon, bluesky], selected: ["b", "m"], problems: problems)
        XCTAssertEqual(overflow?.channel.id, "b")
        XCTAssertEqual(overflow?.overBy, 88)
        XCTAssertEqual(overflow?.account, "Bluesky (ada.example.org)")
        // An account left out of this post doesn't mark anything.
        XCTAssertEqual(TextOverflow.of(channels: [mastodon, bluesky], selected: ["m"], problems: problems)?.channel.id, "m")
        XCTAssertNil(TextOverflow.of(channels: [mastodon, bluesky], selected: [], problems: problems))
    }

    func testTheSplitFollowsUTF16OffsetsAndNeverCutsACharacter() {
        let overflow = TextOverflow(from: 3, overBy: 2, channel: bluesky, limit: 3)
        XCTAssertEqual(overflow.split("abcde").kept, "abc")
        XCTAssertEqual(overflow.split("abcde").over, "de")
        // "a😀b": the emoji takes UTF-16 offsets 1 and 2; offset 2 moves back to its start.
        let inside = TextOverflow(from: 2, overBy: 2, channel: bluesky, limit: 1)
        XCTAssertEqual(inside.split("a😀b").kept, "a")
        XCTAssertEqual(TextOverflow(from: 99, overBy: 0, channel: bluesky, limit: 1).split("ab").over, "")
    }

    func testTheCoreAnswerCarriesTheOverflow() {
        let parsed = CrosspostProblem.parse(["b": [["level": "block", "text": "Too long", "constraint": "text",
                                                    "limit": 300, "over_by": 88, "over_from": 300]]])
        XCTAssertEqual(parsed["b"]?.first?.overFrom, 300)
        XCTAssertEqual(parsed["b"]?.first?.overBy, 88)
        XCTAssertEqual(parsed["b"]?.first?.limit, 300)
    }
}
