import XCTest
@testable import SocialHubKit

final class ReadAloudTests: XCTestCase {
    func testASequenceStartsWithTextAndUsesOriginalAudioWhenPresent() {
        let start = Message(id: "start", authorId: "a", text: "Start here", time: "")
        let voice = Message(id: "voice", authorId: "b", text: "A voice transcript must not be spoken", time: "",
                            media: [ChatMedia(kind: .audio, width: 1, height: 1)])
        let end = Message(id: "end", authorId: "me", text: "I’ll be there", time: "")
        let chat = Conversation(id: "chat", personIds: ["a", "b"], title: "Chat", unread: 2,
                                messages: [start, voice, end])
        XCTAssertEqual(ReadAloud.messageIDs(in: chat, startingAt: "start"), ["start", "voice", "end"])
        XCTAssertTrue(ReadAloud.messageIDs(in: chat, startingAt: "voice").isEmpty)
        XCTAssertEqual(ReadAloud.content(voice), .voice([0]))
        XCTAssertNil(ReadAloud.text(voice))
        XCTAssertEqual(ReadAloud.content(end), .speech("I’ll be there"))
        var expired = start
        expired.expiresAt = Date(timeIntervalSince1970: 100)
        XCTAssertNil(ReadAloud.content(expired, now: Date(timeIntervalSince1970: 101)))
    }

    func testUnreadPositionIncludesVoiceAndExcludesOwnMessages() {
        func message(_ id: String, _ author: String, _ sequence: Int, media: [ChatMedia]? = nil) -> Message {
            var entry = Message(id: id, authorId: author, text: "", time: "", media: media)
            var details = ChatMessageDetails()
            details.sequence = sequence
            entry.details = details
            return entry
        }
        let history = [
            message("earlier", "a", 3),
            message("mine", "me", 4),
            message("first-unread", "a", 5, media: [ChatMedia(kind: .audio, width: 1, height: 1)]),
            message("second-unread", "a", 6),
        ]
        XCTAssertEqual(ChatUnread.first(in: history, count: 2), "first-unread")
        XCTAssertEqual(ChatUnread.first(in: history, count: 0, through: 3), "first-unread")
        XCTAssertNil(ChatUnread.first(in: history, count: 0, through: 6))
    }

    func testLongMessagesAreSpokenInOrderWithoutTruncation() {
        let first = String(repeating: "first ", count: 40)
        let second = String(repeating: "second ", count: 90)
        let plain = (first + second).trimmingCharacters(in: .whitespaces)
        XCTAssertEqual(ReadAloud.chunks(plain).joined(separator: " "), plain)
        XCTAssertTrue(ReadAloud.chunks(plain).allSatisfy { $0.count <= 240 })
    }
}
