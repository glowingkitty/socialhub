import XCTest
@testable import SocialHubKit

final class ReadAloudTests: XCTestCase {
    func testReadsOnlyIncomingVisibleTextFromTheUnreadSuffix() {
        let messages = [
            Message(id: "old", authorId: "a", text: "Old text", time: ""),
            Message(id: "new", authorId: "a", text: "New text", time: ""),
            Message(id: "mine", authorId: "me", text: "Reply", time: ""),
            Message(id: "attachment", authorId: "a", text: " ", time: ""),
        ]
        let chat = Conversation(id: "chat", personIds: ["a"], title: "Chat", unread: 2, messages: messages)
        XCTAssertEqual(ReadAloud.unreadIDs(chat), ["new"])
        var expired = messages[0]
        expired.expiresAt = Date(timeIntervalSince1970: 100)
        XCTAssertNil(ReadAloud.text(expired, now: Date(timeIntervalSince1970: 101)))
    }

    func testLongMessagesAreSpokenInOrderWithoutTruncation() {
        let first = String(repeating: "first ", count: 40)
        let second = String(repeating: "second ", count: 90)
        let plain = (first + second).trimmingCharacters(in: .whitespaces)
        XCTAssertEqual(ReadAloud.chunks(plain).joined(separator: " "), plain)
        XCTAssertTrue(ReadAloud.chunks(plain).allSatisfy { $0.count <= 240 })
    }
}
