import Foundation
import XCTest
@testable import SocialHubKit

final class ChatMessageControlsTests: XCTestCase {
    func testReadsExpiryAndReactionsFromSharedCore() {
        let wire: JSONValue = [
            "reply_to": "original", "pinned_at": 42, "edited": true,
            "media_expiry": ["policy": ["kind": "timed", "seconds": 10], "status": "opened", "ends_at": 5000],
            "reactions": [["emoji": "❤️", "mine": true, "people": [["id": "bob", "name": "Bob"]]]],
        ]
        let details = ChatMessageDetails(wire: wire) { "acct:" + $0 }
        XCTAssertEqual(details.replyTo, "original")
        XCTAssertEqual(details.pinnedAt, 42)
        XCTAssertEqual(details.reactions?.first?.people.first?.id, "acct:bob")
        XCTAssertEqual(details.expiry?.policy, .timed(10))
        XCTAssertEqual(details.expiry?.expired(at: Date(timeIntervalSince1970: 5)), true)
    }

    func testWireAndFixtureDeletion() {
        XCTAssertEqual(ChatMediaPolicy.once.wire, ["kind": "once"])
        XCTAssertEqual(ChatMessageAction.react("original", "❤️", true).wire,
                       ["kind": "react", "message": "original", "emoji": "❤️", "active": true])
        var chat = Conversation(id: "chat", personIds: [], title: "Test", unread: 0,
                                messages: [Message(id: "original", authorId: "me", text: "private", time: "14:00")])
        chat.applyFixtureAction(.delete("original"))
        XCTAssertEqual(chat.messages.first?.text, "This message was deleted")
        XCTAssertEqual(chat.messages.first?.mayForward, false)
    }

    func testChangingYourReactionKeepsOtherPeople() {
        let details = ChatMessageDetails(wire: [
            "reactions": [["emoji": "❤️", "mine": true, "people": [["id": "bob", "name": "Bob"], ["id": "me", "name": "You"]]]],
        ]) { $0 }
        var message = Message(id: "original", authorId: "bob", text: "Hello", time: "14:00")
        message.details = details
        var chat = Conversation(id: "chat", personIds: [], title: "Test", unread: 0, messages: [message])
        chat.applyFixtureAction(.react("original", "👍", true))
        let reactions = chat.messages.first?.details?.reactions
        XCTAssertEqual(reactions?.first(where: { $0.emoji == "❤️" })?.people.map(\.id), ["bob"])
        XCTAssertEqual(reactions?.filter(\.mine).map(\.emoji), ["👍"])
        chat.applyFixtureAction(.react("original", "👍", false))
        XCTAssertEqual(chat.messages.first?.details?.reactions?.map(\.emoji), ["❤️"])
    }
}
