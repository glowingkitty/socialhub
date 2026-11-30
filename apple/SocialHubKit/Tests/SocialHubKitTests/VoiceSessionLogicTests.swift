// The recording that keeps running while you move around the app (docs/specs/chat-files.md
// "Recording while you move around"). Web counterpart: frontend/tests/flows/chat-voice-background.spec.ts
import XCTest
@testable import SocialHubKit

final class VoiceSessionLogicTests: XCTestCase {
    func testPillWordsMatchTheWeb() {
        XCTAssertEqual(VoiceSessionLogic.pillText(title: "Anna", elapsed: 42.4), "0:42 · Anna")
        XCTAssertEqual(VoiceSessionLogic.pillLabel(title: "Anna", elapsed: 62, paused: false), "Back to the recording for Anna, 1:02")
        XCTAssertEqual(VoiceSessionLogic.pillLabel(title: "Anna", elapsed: 3, paused: true), "Back to the recording for Anna, 0:03, paused")
        XCTAssertEqual(VoiceSessionLogic.blockMessage(title: "Anna", .call),
                       "You’re recording a voice message for Anna. Send or cancel it before starting a call.")
        XCTAssertEqual(VoiceSessionLogic.blockMessage(title: "Anna", .recording),
                       "You’re recording a voice message for Anna. Send or cancel it before recording another one.")
    }

    func testClockLeavesPausesOut() {
        let start = Date(timeIntervalSince1970: 1000)
        var clock = VoiceSessionLogic.Clock(started: start)
        XCTAssertEqual(clock.elapsed(at: start.addingTimeInterval(5)), 5, accuracy: 0.001)
        clock.pause(at: start.addingTimeInterval(5))
        XCTAssertEqual(clock.elapsed(at: start.addingTimeInterval(9)), 5, accuracy: 0.001)
        clock.resume(at: start.addingTimeInterval(10))
        XCTAssertEqual(clock.elapsed(at: start.addingTimeInterval(12)), 7, accuracy: 0.001)
        // Pausing twice counts once.
        clock.pause(at: start.addingTimeInterval(12))
        clock.pause(at: start.addingTimeInterval(13))
        clock.resume(at: start.addingTimeInterval(14))
        XCTAssertEqual(clock.elapsed(at: start.addingTimeInterval(14)), 7, accuracy: 0.001)
    }

    func testDraftNamesAreFileSafeAndDistinct() throws {
        let a = VoiceSessionLogic.draftName(chatId: "chat/1+2")
        let b = VoiceSessionLogic.draftName(chatId: "chat/1+3")
        XCTAssertNotEqual(a, b)
        XCTAssertFalse(a.contains("/") || a.contains("+") || a.contains("="))
        let meta = VoiceSessionLogic.DraftMeta(chatId: "c1", title: "Anna", complete: false, elapsed: 12.5)
        let decoded = try JSONDecoder().decode(VoiceSessionLogic.DraftMeta.self, from: JSONEncoder().encode(meta))
        XCTAssertEqual(decoded, meta)
    }
}
