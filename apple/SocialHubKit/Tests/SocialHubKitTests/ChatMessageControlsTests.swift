import Foundation
import XCTest
@testable import SocialHubKit

final class ChatMessageControlsTests: XCTestCase {
    func testReadsExpiryAndReactionsFromSharedCore() {
        let wire: JSONValue = [
            "reply_to": "original", "pinned_at": 42, "edited": true, "edited_at": 1761212280000,
            "media_expiry": ["policy": ["kind": "timed", "seconds": 10], "status": "opened", "ends_at": 5000],
            "reactions": [["emoji": "❤️", "mine": true, "people": [["id": "bob", "name": "Bob"]]]],
        ]
        let details = ChatMessageDetails(wire: wire) { "acct:" + $0 }
        XCTAssertEqual(details.replyTo, "original")
        XCTAssertEqual(details.pinnedAt, 42)
        XCTAssertEqual(details.editedAt, 1761212280000)
        XCTAssertEqual(details.reactions?.first?.people.first?.id, "acct:bob")
        XCTAssertEqual(details.expiry?.policy, .timed(10))
        XCTAssertEqual(details.expiry?.expired(at: Date(timeIntervalSince1970: 5)), true)
    }

    func testInlineWebAddressesPreserveTextAndRejectCredentials() {
        let text = "Guide (https://example.com/repair). Then www.example.org/docs?step=2. Skip https://secret@example.com and javascript:alert(1)."
        let parts = ChatMessages.textParts(text)
        XCTAssertEqual(parts.map(\.text).joined(), text)
        XCTAssertEqual(parts.compactMap { $0.url?.absoluteString },
                       ["https://example.com/repair", "https://www.example.org/docs?step=2"])
    }

    func testLinkPreviewDecodesAndClearsWhenAMessageIsEdited() {
        let url = "https://example.com/checklist"
        XCTAssertEqual(ChatLinkPreview.address(url)?.absoluteString, url)
        XCTAssertNil(ChatLinkPreview.address("See \(url)"))
        XCTAssertFalse(ChatLinkPreview.canFetch(URL(string: "https://127.0.0.1")!))
        var message = Message(id: "m", authorId: "me", text: url, time: "14:00")
        message.details = ChatMessageDetails(wire: ["link_preview": ["title": "Workshop"]]) { $0 }
        XCTAssertEqual(message.details?.linkPreview?.title, "Workshop")
        var chat = Conversation(id: "chat", personIds: [], title: "Test", unread: 0, messages: [message])
        chat.applyFixtureAction(.edit("m", "https://example.com/other"))
        XCTAssertNil(chat.messages[0].details?.linkPreview)
    }

    func testEveryGroupSenderGetsADistinctColorSlot() {
        let ids = (0..<30).map { "sender-\($0)" }
        let slots = ChatMessages.senderColorSlots(ids + ids)
        XCTAssertEqual(Set(slots.values).count, ids.count)
        XCTAssertEqual(slots, ChatMessages.senderColorSlots(Array(ids.reversed())))
    }

    func testFixtureEditRecordsItsTimeAndOlderEditsStillHaveALabel() throws {
        var old = ChatMessageDetails()
        old.edited = true
        var message = Message(id: "m", authorId: "me", text: "First", time: "14:00")
        message.details = old
        XCTAssertEqual(ChatMessages.editLabel(message), "14:00 · Edited")
        var chat = Conversation(id: "chat", personIds: [], title: "Test", unread: 0, messages: [message])
        chat.applyFixtureAction(.edit("m", "New"))
        let edited = try XCTUnwrap(chat.messages.first)
        XCTAssertNotNil(edited.details?.editedAt)
        XCTAssertEqual(ChatMessages.editLabel(edited), "14:00 · Edited")
        XCTAssertNotNil(ChatMessages.editDate(edited))
    }

    func testSentTimeUsesDeviceLocaleAtTheExact24HourBoundary() throws {
        let instant = try XCTUnwrap(SharedFormatters.parseISO("2026-10-23T09:30:00Z"))
        let zone = try XCTUnwrap(TimeZone(identifier: "Europe/Berlin"))
        let german = Locale(identifier: "de_DE")
        var message = Message(id: "m", authorId: "me", text: "Older message", time: "09:30")
        XCTAssertEqual(ChatMessages.sentTime(message), "09:30")
        message.sentAt = instant
        XCTAssertEqual(ChatMessages.sentTime(message, now: instant + 86_400, locale: german, timeZone: zone), "11:30")
        XCTAssertEqual(ChatMessages.sentTime(message, now: instant + 86_401, locale: german, timeZone: zone), "23.10.2026, 11:30")
        let chat = Conversation(id: "chat", personIds: [], title: "Test", unread: 0, messages: [message])
        XCTAssertEqual(ChatList.time(chat, now: instant + 86_401), ChatMessages.sentTime(message, now: instant + 86_401))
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

    /// Report is in the menu of other people's messages only (docs/specs/report-evidence.md "Chats").
    func testOnlyOtherPeoplesMessagesCanBeReported() {
        XCTAssertFalse(Message(id: "a", authorId: "me", text: "Hi", time: "14:00").mayReport)
        var other = Message(id: "b", authorId: "bob", text: "Hi", time: "14:00")
        XCTAssertTrue(other.mayReport)
        other.details = ChatMessageDetails(wire: ["deleted": true]) { $0 }
        XCTAssertFalse(other.mayReport)
        // A notice for copies that don't match has nothing to forward, but can be reported.
        other.details = ChatMessageDetails(wire: ["deleted": true, "copies_differ": true]) { $0 }
        XCTAssertTrue(other.mayReport)
        XCTAssertFalse(other.mayForward)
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
