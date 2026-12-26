import XCTest
@testable import SocialHubKit

// Web counterpart: frontend/src/lib/met-place.ts
final class MetSuggestionsTests: XCTestCase {
    func testTheChosenPlaceComesFirstThenTheMostRecentOnes() {
        let current = MeetingPlace(name: "Cafe Nord", date: "2026-01")
        let tiles = MetSuggestions.tiles(current: current, places: [
            MeetingPlace(name: "Old mill", date: "2024-05"), MeetingPlace(name: "Canal", date: "2026-08"),
            MeetingPlace(name: " Cafe Nord "), MeetingPlace(name: "online", date: "2026-09"), MeetingPlace(name: "Library", date: "2025-02"),
        ])
        XCTAssertEqual(tiles.map(\.name), ["Cafe Nord", "Canal", "Library"])
        XCTAssertEqual(tiles.map(\.date), ["2026-01", nil, nil])
    }

    func testWithoutAPlaceOnlyOthersAreOfferedAndNoneTwice() {
        let tiles = MetSuggestions.tiles(current: nil, places: [MeetingPlace(name: "Canal"), MeetingPlace(name: "Canal"), MeetingPlace(name: " ")])
        XCTAssertEqual(tiles.map(\.name), ["Canal"])
    }

    func testAnEventIsNotItsVenue() {
        let event = MeetingPlace(name: "Drawing night", spaceId: "s1", eventId: "e1")
        let space = MeetingPlace(name: "Studio", spaceId: "s1")
        XCTAssertFalse(MetSuggestions.same(event, space))
        XCTAssertTrue(MetSuggestions.same(space, MeetingPlace(name: "The studio", spaceId: "s1")))
    }
}
