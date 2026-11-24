import XCTest
@testable import SocialHubKit

final class SearchTextTests: XCTestCase {
    func testAccentCaseAndWholeEmojiGraphemes() {
        let original = "A cafe\u{301} 👩🏽‍🎨"
        XCTAssertTrue(SearchText.matches("CAFÉ", original))
        XCTAssertTrue(SearchText.matches("👩🏽‍🎨", original))
        XCTAssertTrue(SearchText.matches("ΑΘΗΝΑ", "Αθήνα"))
        XCTAssertTrue(SearchText.matches("STRASSE", "Straße"))
        XCTAssertFalse(SearchText.matches("theatre", original))
        let marked = SearchText.chunks(original, query: "CAFE")
        XCTAssertEqual(marked.map { $0.text }.joined(), original)
        XCTAssertEqual(marked.filter { $0.matched }.map { $0.text }, ["cafe\u{301}"])
        XCTAssertEqual(SearchText.chunks(original, query: "🎨").filter { $0.matched }.map { $0.text }, ["👩🏽‍🎨"])
    }
}
