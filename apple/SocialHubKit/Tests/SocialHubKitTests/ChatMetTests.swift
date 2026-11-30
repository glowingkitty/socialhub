// Where you met, in Chats (docs/specs/chat-where-met.md; web frontend/tests/flows/chat-met.spec.ts).
import XCTest
@testable import SocialHubKit

final class ChatMetTests: XCTestCase {
    func testListHeaderAndSearchUseWhereYouMet() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        let chats = fixtures.conversations
        func met(_ chat: Conversation) -> String? { ChatMet.place(chat, people: fixtures.people, contacts: []) }
        let byTitle = Dictionary(uniqueKeysWithValues: chats.map { ($0.title, $0) })
        XCTAssertEqual(try met(XCTUnwrap(byTitle["Christopher"])), "xHain Hack & Makespace")
        XCTAssertEqual(try met(XCTUnwrap(byTitle["Lena"])), "Neighbourhood Garden")
        // Nothing saved, and groups: nothing shown.
        XCTAssertNil(try met(XCTUnwrap(byTitle["Sofia"])))
        XCTAssertNil(try met(XCTUnwrap(byTitle["Friday Makers"])))
        // Search finds the chat by the place.
        XCTAssertEqual(ChatList.filter(chats, search: "garden", met: met).map(\.title), ["Lena"])
        XCTAssertEqual(ChatMet.headerLine("X-Sign"), "Met at X-Sign · View profile")
        XCTAssertEqual(ChatMet.headerLine(nil), "View profile")
        XCTAssertTrue(ChatList.accessibilityLabel(try XCTUnwrap(byTitle["Lena"]), met: "Neighbourhood Garden").contains(", met at Neighbourhood Garden"))
    }

    func testVenueNameThenCity() {
        XCTAssertEqual(ChatMet.label(MeetingPlace(name: "  ", city: "Berlin", source: "typed")), "Berlin")
        XCTAssertEqual(ChatMet.label(MeetingPlace(name: "X-Sign", city: "Berlin", source: "search")), "X-Sign")
        XCTAssertNil(ChatMet.label(MeetingPlace(name: "", source: "here")))
        XCTAssertNil(ChatMet.label(nil))
    }
}
