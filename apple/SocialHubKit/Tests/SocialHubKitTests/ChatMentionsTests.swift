// Space and event mentions (docs/specs/chat-mentions.md; web tests/unit/chat-mentions.spec.ts).
import XCTest
@testable import SocialHubKit

final class ChatMentionsTests: XCTestCase {
    private func space(_ id: String, _ title: String, _ extra: [String: Any] = [:]) throws -> SpaceItem {
        var json: [String: Any] = ["id": id, "title": title, "distance": "", "rating": "", "image": "", "description": "",
                                   "category": "Space", "visitors": [String](), "saved": false, "address": "Somewhere, Berlin",
                                   "hours": "", "x": 0, "y": 0]
        json.merge(extra) { $1 }
        return try JSONDecoder().decode(SpaceItem.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func event(_ id: String, _ title: String, _ extra: [String: Any] = [:]) throws -> EventItem {
        var json: [String: Any] = ["id": id, "title": title, "venue": "Hall", "spaceId": "", "date": "", "time": "", "image": "",
                                   "description": "", "category": "Meetup", "attendees": [String](), "going": false,
                                   "address": "Berlin", "x": 0, "y": 0]
        json.merge(extra) { $1 }
        return try JSONDecoder().decode(EventItem.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private let now = ISO8601DateFormatter().date(from: "2026-12-06T12:00:00Z")!

    func testTheQueryStartsAWordAndEndsAtALineBreak() {
        XCTAssertEqual(ChatMentions.query(in: "Come to @Gar")?.query, "Gar")
        XCTAssertEqual(ChatMentions.query(in: "Come to @Gar")?.prefix, "Come to ")
        XCTAssertEqual(ChatMentions.query(in: "@")?.query, "")
        XCTAssertNil(ChatMentions.query(in: "a@b"))
        XCTAssertNil(ChatMentions.query(in: "@Gar\nden"))
        XCTAssertNil(ChatMentions.query(in: "@ x"))
        XCTAssertNil(ChatMentions.query(in: "@Garden ", picked: ["Garden"]))
        XCTAssertNil(ChatMentions.query(in: "@Garden C", picked: ["Garden"]))
        XCTAssertEqual(ChatMentions.query(in: "@Garden C")?.query, "Garden C")
        XCTAssertEqual(ChatMentions.insert("Garden", prefix: "Come to "), "Come to @Garden ")
    }

    func testYoursFirstThenNearerAndPastEventsLast() throws {
        let here = GeoPoint(latitude: 52.5, longitude: 13.4)
        let result = ChatMentions.candidates("", spaces: [
            try space("far", "Alpha Far", ["latitude": 48.1, "longitude": 11.5]),
            try space("near", "Beta Near", ["latitude": 52.5, "longitude": 13.41]),
            try space("saved", "Zeta Saved", ["saved": true]),
            try space("visited", "Yota Visited", ["visitors": ["me"]]),
        ], events: [
            try event("past", "Past Party", ["startsAt": "2026-11-01T18:00:00Z"]),
            try event("later", "Later Talk", ["startsAt": "2026-12-20T18:00:00Z"]),
            try event("soon", "Soon Talk", ["startsAt": "2026-12-08T18:00:00Z"]),
            try event("going", "Going Gig", ["startsAt": "2026-12-30T18:00:00Z", "going": true]),
        ], meId: "me", here: here, now: now, limit: 10)
        XCTAssertEqual(result.spaces.map(\.mention.id), ["visited", "saved", "near", "far"])
        XCTAssertEqual(Set(result.spaces.prefix(2).compactMap(\.badge)), ["Been there", "Saved"])
        XCTAssertEqual(result.events.map(\.mention.id), ["going", "soon", "later", "past"])
        XCTAssertEqual(result.events.last?.badge, "Ended")
        // Before anything is typed, three per section.
        XCTAssertEqual(ChatMentions.candidates("", spaces: try (0..<5).map { try space("s\($0)", "S\($0)") }, events: [],
                                               meId: "me", now: now).spaces.count, 3)
    }

    func testFilteringRanksNameStartsOverWordsOverOtherFields() throws {
        let result = ChatMentions.candidates("gar", spaces: [
            try space("venue", "Library", ["address": "Garden Road, Berlin"]),
            try space("word", "Community Garden"),
            try space("start", "Garage Lab"),
        ], events: [], meId: "me", now: now)
        XCTAssertEqual(result.spaces.map(\.mention.id), ["start", "word", "venue"])
    }

    func testMentionsStayWhileNamedAndSplitTheText() {
        let studio = ChatMention(kind: .space, id: "s", name: "Studio")
        let cafe = ChatMention(kind: .space, id: "c", name: "Studio Café")
        XCTAssertEqual(ChatMentions.inText("Meet at @Studio Café", [studio, cafe, cafe]), [studio, cafe])
        XCTAssertEqual(ChatMentions.inText("nothing", [studio]), [])
        let parts = ChatMentions.parts("Meet at @Studio Café today", [studio, cafe])
        XCTAssertEqual(parts.map(\.text), ["Meet at ", "@Studio Café", " today"])
        XCTAssertEqual(parts.map(\.mention), [nil, cafe, nil])
    }

    func testTheSnapshotRoundTripsThroughTheWire() {
        let mention = ChatMention(kind: .event, id: "ev-1", name: "Night Market", startsAt: "2026-12-11T18:00:00Z", area: "Mitte")
        XCTAssertEqual(ChatMention(wire: mention.wire), mention)
        XCTAssertNil(ChatMention(wire: ["kind": "person", "id": "p", "name": "X"]))
        let details = ChatMessageDetails(wire: ["mentions": .array([mention.wire, ["kind": "space"]])]) { $0 }
        XCTAssertEqual(details.mentions, [mention])
        XCTAssertEqual(ChatMentions.dateLabel("2026-12-11T18:00:00Z", timeZone: TimeZone(identifier: "UTC")!), "Fri 11 Dec, 18:00")
        XCTAssertEqual(ChatMentions.dateLabel("2026-12-11"), "Fri 11 Dec")
        XCTAssertEqual(ChatMentions.detail(ChatMention(kind: .space, id: "s", name: "S", area: "Kreuzberg")), "Kreuzberg")
    }
}
