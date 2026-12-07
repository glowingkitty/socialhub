import XCTest
@testable import SocialHubKit

// Calls only between people marked as met (owner, 6 Dec 2026; docs/specs/calls.md "Who can call
// whom"); web counterpart: frontend/tests/components/chat-call-locked.spec.ts and lib/calls/met.ts.
final class CallMetTests: XCTestCase {
    func testOnlyMetChatsAreCallableWithTheWebWording() {
        XCTAssertNil(CallMet.lockedReason(met: true, link: nil))
        XCTAssertNil(CallMet.lockedReason(met: true, link: "received"), "after We've met in person")
        // The demo and older servers send no `met`: callable unless the chat came through a link.
        XCTAssertNil(CallMet.lockedReason(met: nil, link: nil))
        XCTAssertEqual(CallMet.lockedReason(met: nil, link: "received"),
                       "Calls are for people you’ve met in person. Tap We’ve met in person in the chat first.")
        XCTAssertEqual(CallMet.lockedReason(met: false, link: "received"),
                       "Calls are for people you’ve met in person. Tap We’ve met in person in the chat first.")
        XCTAssertEqual(CallMet.lockedReason(met: false, link: "sent"),
                       "Calls are for people you’ve met in person. Once you’re connected, you can call each other.")
        XCTAssertEqual(CallMet.lockedReason(met: false, link: nil),
                       "Calls are for people you’ve met in person. Once you’re connected, you can call each other.")
        XCTAssertEqual(CallText.end(.notAllowed), "Calls are for people you’ve met in person.")
    }

    func testTheMetFlagLocksTheChatAndIsSaved() throws {
        var chat = LiveChat(id: "c1", personIds: ["p"], title: "Ari", messages: [])
        chat.met = false
        let conversation = Conversation(id: "c1", personIds: ["p"], title: "Ari", unread: 0, messages: [], met: chat.met)
        XCTAssertNotNil(CallMet.lockedReason(conversation))
        let data = try JSONEncoder().encode(conversation)
        XCTAssertEqual(try JSONDecoder().decode(Conversation.self, from: data).met, false)
    }
    // A refused start (`403: not_met`) ends as .notAllowed: CallsTests.
}
