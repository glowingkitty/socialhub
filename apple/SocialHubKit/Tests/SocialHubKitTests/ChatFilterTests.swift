// The Chats filter (who + unread only): which fixture chats each filter shows, the count on the
// filter button and the "Filtered: …" label. Same rules as the web `chatMatches`.
// Runs only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
//
// Web counterparts: frontend/src/lib/chat-filter.ts, frontend/tests/flows/chats-filter.spec.ts
import XCTest
@testable import SocialHubKit

final class ChatFilterTests: XCTestCase {
    func titles(_ filter: ChatFilter, search: String = "") throws -> [String] {
        let fixtures = try SocialHubKitTests.fixtures()
        let people = Dictionary(uniqueKeysWithValues: fixtures.people.map { ($0.id, $0) })
        return ChatList.filter(fixtures.conversations, search: search, filter: filter, person: { people[$0] })
            .map(\.title).sorted()
    }

    func testEachFilterShowsTheRightFixtureChats() throws {
        // Fixtures: Christopher (met, unread), Lena (close friend), Friday Makers (close, met and
        // someone not met, unread), Sofia (not met).
        XCTAssertEqual(try titles(ChatFilter()), ["Christopher", "Friday Makers", "Lena", "Sofia"])
        XCTAssertEqual(try titles(ChatFilter(who: .close)), ["Lena"])
        XCTAssertEqual(try titles(ChatFilter(who: .met)), ["Christopher", "Lena"])
        XCTAssertEqual(try titles(ChatFilter(who: .groups)), ["Friday Makers"])
        XCTAssertEqual(try titles(ChatFilter(unread: true)), ["Christopher", "Friday Makers"])
        XCTAssertEqual(try titles(ChatFilter(who: .met, unread: true)), ["Christopher"])
        XCTAssertEqual(try titles(ChatFilter(who: .close, unread: true)), [])
        XCTAssertEqual(try titles(ChatFilter(who: .met), search: "LENA"), ["Lena"])
    }

    func testRelationsFollowTheCircleOrderRules() {
        func person(_ id: String, connected: Bool, close: Bool? = nil, dummy: Bool? = nil) -> Person {
            var value = Person(id: id, name: id, handle: id, location: "", tagline: "", about: "", avatar: "", cover: "",
                               connected: connected, following: false, mutual: 0, interests: [], closeFriend: close)
            value.dummy = dummy
            return value
        }
        let people = [
            "close": person("close", connected: true, close: true),
            "met": person("met", connected: true),
            // Close-friend data on someone not connected does not make them one.
            "unmet-close": person("unmet-close", connected: false, close: true),
            // Demo filler never counts as a connection, whatever its data says.
            "filler": person("filler", connected: true, close: true, dummy: true),
        ]
        let lookup: (String) -> Person? = { people[$0] }
        func chat(_ ids: [String]) -> Conversation {
            Conversation(id: ids.joined(), personIds: ids, title: ids.joined(), unread: 0, messages: [])
        }
        XCTAssertTrue(ChatFilter.matches(chat(["close"]), who: .close, person: lookup))
        XCTAssertFalse(ChatFilter.matches(chat(["close", "met"]), who: .close, person: lookup))
        XCTAssertTrue(ChatFilter.matches(chat(["close", "met"]), who: .met, person: lookup))
        XCTAssertFalse(ChatFilter.matches(chat(["unmet-close"]), who: .close, person: lookup))
        XCTAssertFalse(ChatFilter.matches(chat(["unmet-close"]), who: .met, person: lookup))
        XCTAssertFalse(ChatFilter.matches(chat(["filler"]), who: .close, person: lookup))
        XCTAssertFalse(ChatFilter.matches(chat(["filler"]), who: .met, person: lookup))
        XCTAssertFalse(ChatFilter.matches(chat(["unknown"]), who: .met, person: lookup))
        // A chat without people is never "close" or "met"; it is shown under All.
        XCTAssertFalse(ChatFilter.matches(chat([]), who: .close, person: lookup))
        XCTAssertFalse(ChatFilter.matches(chat([]), who: .met, person: lookup))
        XCTAssertTrue(ChatFilter.matches(chat([]), who: .all, person: lookup))
        XCTAssertTrue(ChatFilter.matches(chat(["met", "filler"]), who: .groups, person: lookup))
        XCTAssertFalse(ChatFilter.matches(chat(["met"]), who: .groups, person: lookup))
    }

    func testActiveCountLabelAndClear() {
        XCTAssertEqual(ChatFilter.Who.allCases.map(\.label), ["All", "Close friends", "People you’ve met", "Groups"])
        var filter = ChatFilter()
        XCTAssertEqual(filter.activeCount, 0)
        XCTAssertFalse(filter.isActive)
        XCTAssertEqual(filter.label, "")
        filter.who = .close
        XCTAssertEqual(filter.activeCount, 1)
        XCTAssertEqual(filter.label, "Close friends")
        filter.unread = true
        XCTAssertEqual(filter.activeCount, 2)
        XCTAssertEqual(filter.label, "Close friends · Unread")
        filter.who = .all
        XCTAssertEqual(filter.activeCount, 1)
        XCTAssertEqual(filter.label, "Unread")
        filter.who = .met
        XCTAssertEqual(filter.label, "People you’ve met · Unread")
        filter.clear()
        XCTAssertEqual(filter, ChatFilter())
        XCTAssertEqual(filter.who, .all)
        XCTAssertFalse(filter.unread)
    }
}
