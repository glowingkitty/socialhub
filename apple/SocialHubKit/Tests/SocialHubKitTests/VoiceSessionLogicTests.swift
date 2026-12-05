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

final class VoiceHoldTests: XCTestCase {
    func testThresholdsMatchTheWeb() {
        XCTAssertNil(VoiceHold.outcome(dx: -60, dy: -40))
        XCTAssertEqual(VoiceHold.outcome(dx: -110, dy: 0), .cancel)
        XCTAssertEqual(VoiceHold.outcome(dx: 0, dy: -80), .lock)
        // Right and down never count; up wins over left.
        XCTAssertNil(VoiceHold.outcome(dx: 300, dy: 300))
        XCTAssertEqual(VoiceHold.outcome(dx: -200, dy: -100), .lock)
        XCTAssertTrue(VoiceHold.isTap(held: 0.2))
        XCTAssertFalse(VoiceHold.isTap(held: 0.6))
    }

    func testSoftLimitTimer() {
        XCTAssertEqual(ChatFilesLogic.maxVoiceSeconds, 300)
        XCTAssertEqual(VoiceSessionLogic.timerText(elapsed: 42).text, "0:42")
        XCTAssertFalse(VoiceSessionLogic.timerText(elapsed: 42).warn)
        let near = VoiceSessionLogic.timerText(elapsed: 275)
        XCTAssertEqual(near.text, "0:25 left")
        XCTAssertTrue(near.warn)
        XCTAssertEqual(VoiceSessionLogic.limitNote, "Voice messages can be up to 5 minutes. Yours is ready to send.")
    }

    func testWaveformFitsTheSpace() {
        let bars = (0..<64).map { $0 * 4 }
        let fitted = ChatFilesLogic.fit(bars, count: 30)
        XCTAssertEqual(fitted.count, 30)
        XCTAssertEqual(fitted.last, 252, "the loudest of the last slice: the end is never cut off")
        XCTAssertEqual(ChatFilesLogic.fit(bars, count: 100), bars)
        XCTAssertEqual(ChatFilesLogic.fit([], count: 10), [])
    }
}
