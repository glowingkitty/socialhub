// Mirrors frontend/tests/unit/chat-candidates.spec.ts (same vectors).
import XCTest
@testable import SocialHubKit

final class ChatCandidatesTests: XCTestCase {
    private let now = SharedFormatters.parseISO("2026-12-06T12:00:00Z")!

    private func person(_ id: String, _ name: String, handle: String? = nil, connected: Bool = true,
                        dummy: Bool? = nil, connectedAt: String? = nil, metOn: String? = nil) -> Person {
        var person = Person(id: id, name: name, handle: handle ?? name.lowercased(), location: "", tagline: "",
                            about: "", avatar: "", cover: "", connected: connected, following: false, mutual: 0,
                            interests: [])
        person.dummy = dummy
        person.connectedAt = connectedAt
        if let metOn { person.meetingPlace = MeetingPlace(name: "Garden", source: "typed", date: metOn) }
        return person
    }

    private func chat(_ id: String, _ personIds: [String], _ sentAt: [String?], group: Bool = false) -> Conversation {
        var chat = Conversation(id: id, personIds: personIds, title: id, unread: 0,
                                messages: sentAt.enumerated().map { index, at in
                                    Message(id: "\(id)-\(index)", authorId: personIds[0], text: "hi", time: "",
                                            sentAt: at.flatMap(SharedFormatters.parseISO))
                                })
        if group { chat.group = GroupMeta(name: "G", admins: [], creatorId: "me") }
        return chat
    }

    private var people: [Person] {
        [
            person("acct:dan", "Dan", connectedAt: "2026-12-05T09:00:00Z"),
            person("acct:eve", "Eve", connectedAt: "2026-01-01T00:00:00Z"),
            person("acct:cleo", "Cleo"),
            person("acct:ben", "Ben", handle: "benny", connectedAt: "2026-11-01T08:00:00Z"),
            person("acct:ada", "Ada", connectedAt: "2026-12-01T08:00:00Z"),
            person("acct:finn", "Finn", connected: false, connectedAt: "2026-12-06T08:00:00Z"),
            person("acct:gus", "Gus", dummy: true, connectedAt: "2026-12-06T08:00:00Z"),
            person("example-person-3", "Pop"),
            person("acct:ivy", "Ivy", metOn: "2026-11-15"),
            person("hal", "Hal"),
            person("zoe", "Zoe"),
        ]
    }

    private var chats: [Conversation] {
        [
            chat("c-ben", ["acct:ben"], ["2026-10-01T10:00:00Z"]),
            chat("c-dan", ["acct:dan"], ["2026-12-01T10:00:00Z", "2026-12-05T10:00:00Z"]),
            chat("c-eve", ["acct:eve"], ["2026-11-25T10:00:00Z"]),
            chat("c-zoe", ["zoe"], [nil]),
            // A group chat doesn't count as chatting with Cleo.
            chat("g-cleo", ["acct:cleo", "acct:ada"], ["2026-12-06T10:00:00Z"], group: true),
        ]
    }

    private func names(_ search: String = "", live: Bool, people: [Person]? = nil, chats: [Conversation]? = nil) -> [String] {
        ChatCandidates.order(people ?? self.people, chats: chats ?? self.chats, search: search, live: live, now: now).map(\.name)
    }

    func testSignedInRealConnectionsNewestNotYetChattedFirstRegularLast() {
        XCTAssertEqual(names(live: true), ["Ada", "Ivy", "Ben", "Cleo", "Eve", "Dan"])
    }

    func testDemoConnectedPeopleNoFillerMessageWithoutTimeIsRecent() {
        XCTAssertEqual(names(live: false), ["Ada", "Ivy", "Ben", "Cleo", "Hal", "Eve", "Dan", "Zoe"])
    }

    func testSearchMatchesNameOrUsername() {
        XCTAssertEqual(names("BENN", live: true), ["Ben"])
        XCTAssertEqual(names(" e ", live: true), ["Ben", "Cleo", "Eve"])
        XCTAssertEqual(names("nobody", live: true), [])
    }

    func testFourteenDaysIsTheLine() {
        let pair = [person("acct:ada", "Ada"), person("acct:ben", "Ben")]
        XCTAssertEqual(names(live: true, people: pair, chats: [chat("c", ["acct:ada"], ["2026-11-22T12:00:01Z"])]), ["Ben", "Ada"])
        XCTAssertEqual(names(live: true, people: pair, chats: [chat("c", ["acct:ada"], ["2026-11-22T12:00:00Z"])]), ["Ada", "Ben"])
    }

    func testDates() {
        XCTAssertEqual(ChatCandidates.parseDate("2026-11-15"), SharedFormatters.parseISO("2026-11-15T00:00:00Z"))
        XCTAssertEqual(ChatCandidates.parseDate("2025-06-14T16:30:00+02:00"), SharedFormatters.parseISO("2025-06-14T14:30:00Z"))
        XCTAssertNil(ChatCandidates.parseDate("soon"))
        XCTAssertNil(ChatCandidates.parseDate(nil))
    }
}
