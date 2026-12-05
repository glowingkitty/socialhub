import XCTest
@testable import SocialHubKit

// Same cases as the web rule (frontend/src/lib/voice-playback.ts; chat-voice-autoplay.spec.ts).
final class VoicePlaybackTests: XCTestCase {
    private func voice(_ id: String, _ author: String, count: Int = 1) -> Message {
        Message(id: id, authorId: author, text: "", time: "12:00",
                media: Array(repeating: ChatMedia(kind: .audio, width: 0, height: 0, duration: 3), count: count))
    }
    private func text(_ id: String, _ author: String) -> Message { Message(id: id, authorId: author, text: "Hi", time: "12:00") }
    private func slot(_ id: String, _ index: Int = 0) -> VoiceSlot { VoiceSlot(chatId: "c", messageId: id, index: index) }

    func testNextVoiceFromTheSameSenderFollows() {
        let messages = [voice("a", "x"), voice("b", "x"), voice("c", "y")]
        XCTAssertEqual(VoicePlaybackRule.next(in: messages, after: slot("a")), slot("b"))
        XCTAssertNil(VoicePlaybackRule.next(in: messages, after: slot("b")), "someone else's voice message stops it")
        XCTAssertNil(VoicePlaybackRule.next(in: messages, after: slot("c")), "the end stops it")
    }

    func testATextMessageStopsItAndSystemLinesDoNot() {
        XCTAssertNil(VoicePlaybackRule.next(in: [voice("a", "x"), text("t", "x"), voice("b", "x")], after: slot("a")))
        var joined = text("s", "system"); joined.system = GroupEvent(type: .joined, ids: ["y"])
        XCTAssertEqual(VoicePlaybackRule.next(in: [voice("a", "x"), joined, voice("b", "x")], after: slot("a")), slot("b"))
    }

    func testASecondVoiceInTheSameMessageComesFirst() {
        XCTAssertEqual(VoicePlaybackRule.next(in: [voice("a", "x", count: 2), voice("b", "x")], after: slot("a", 0)), slot("a", 1))
        XCTAssertEqual(VoicePlaybackRule.next(in: [voice("a", "x", count: 2), voice("b", "x")], after: slot("a", 1)), slot("b"))
    }

    @MainActor func testOneAtATimeAndAutoplayAfterTheEnd() {
        let playback = VoicePlayback()
        let messages = [voice("a", "x"), voice("b", "x")]
        playback.playing(slot("a"))
        XCTAssertEqual(playback.current, slot("a")); XCTAssertFalse(playback.auto)
        playback.ended(slot("a"), messages: messages)
        XCTAssertEqual(playback.current, slot("b")); XCTAssertTrue(playback.auto)
        playback.ended(slot("b"), messages: messages)
        XCTAssertNil(playback.current)
        playback.playing(slot("b")); playback.paused(slot("b"))
        XCTAssertNil(playback.current, "paused by hand: nothing follows")
    }
}
