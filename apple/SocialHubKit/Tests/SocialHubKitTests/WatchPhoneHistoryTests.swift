import XCTest
@testable import SocialHubKit

/// The watch reads earlier messages from the iPhone (docs/specs/chat-history.md).
final class WatchPhoneHistoryTests: XCTestCase {
    private func at(_ minute: Int) -> Date { Date(timeIntervalSince1970: 1_800_000_000 + Double(minute) * 60) }

    func testPhoneMessagesFillInEarlierHistoryInTimeOrder() {
        let local = [Message(id: "m3", authorId: "me", text: "on the watch", time: "10:03", sentAt: at(3)),
                     Message(id: "sending", authorId: "me", text: "still sending", time: "")]
        let phone = [WatchChatMessage(id: "m1", text: "first", time: "10:01", outgoing: false, authorId: "acct:bo", sentAt: at(1)),
                     WatchChatMessage(id: "m3", text: "phone copy", time: "10:03", outgoing: true, authorId: "me", sentAt: at(3)),
                     WatchChatMessage(id: "m2", text: "second", time: "10:02", outgoing: true, sentAt: at(2))]
        let merged = WatchPhoneHistory.merge(local, phone: phone)
        XCTAssertEqual(merged.map(\.id), ["m1", "m2", "m3", "sending"])
        XCTAssertEqual(merged[0].authorId, "acct:bo")
        XCTAssertEqual(merged[1].authorId, "me", "older phones send no author: outgoing means me")
        XCTAssertEqual(merged[2].text, "on the watch", "the watch's own copy wins")
    }

    func testNothingFromThePhoneLeavesTheChatAlone() {
        let local = [Message(id: "m1", authorId: "me", text: "hi", time: "10:00", sentAt: at(0))]
        XCTAssertEqual(WatchPhoneHistory.merge(local, phone: []), local)
    }

    func testOlderPhonePayloadsStillDecode() throws {
        let old = Data(#"[{"id":"m1","text":"hi","time":"10:00","outgoing":true}]"#.utf8)
        let decoded = try JSONDecoder().decode([WatchChatMessage].self, from: old)
        XCTAssertNil(decoded[0].authorId)
        XCTAssertNil(decoded[0].sentAt)
    }

    func testThePhoneAnswersOnlyAWatchOfItsOwnAccount() {
        let chat = LiveChat(id: "c1", personIds: ["acct:p2"], title: "Mika", messages: [
            LiveMessage(id: "m1", authorId: "acct:p2", sender: "mika", text: "Hi", createdAt: "2026-11-29T10:00:00Z"),
        ])
        let same = WatchPhoneHistory.messages(chat, phoneAccount: "a1", watchAccount: "a1")
        XCTAssertEqual(same.map(\.id), ["m1"])
        XCTAssertEqual(same[0].authorId, "acct:p2")
        XCTAssertNotNil(same[0].sentAt)
        XCTAssertTrue(WatchPhoneHistory.messages(chat, phoneAccount: "a1", watchAccount: "other").isEmpty)
        XCTAssertTrue(WatchPhoneHistory.messages(chat, phoneAccount: nil, watchAccount: "a1").isEmpty)
        XCTAssertTrue(WatchPhoneHistory.messages(nil, phoneAccount: "a1", watchAccount: "a1").isEmpty)
    }
}
