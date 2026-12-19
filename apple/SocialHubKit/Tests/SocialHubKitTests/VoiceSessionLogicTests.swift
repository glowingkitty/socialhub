// The recording that keeps running while you move around the app (docs/specs/chat-files.md
// "Recording while you move around"). Web counterpart: frontend/tests/flows/chat-voice-background.spec.ts
import XCTest
@testable import SocialHubKit

final class VoiceSessionLogicTests: XCTestCase {
    func testPillWordsMatchTheWeb() {
        XCTAssertEqual(VoiceSessionLogic.pillText(title: "Anna", elapsed: 42.4), "0:42 · Anna")
        XCTAssertEqual(VoiceSessionLogic.pillLabel(title: "Anna", elapsed: 62, paused: false), "Back to the recording for Anna, 1:02")
        XCTAssertEqual(VoiceSessionLogic.pillLabel(title: "Anna", elapsed: 3, paused: true), "Back to the recording for Anna, 0:03, paused")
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

    func testMinuteMarks() {
        XCTAssertNil(VoiceSessionLogic.minuteMark(previous: 0, elapsed: 59.9))
        XCTAssertEqual(VoiceSessionLogic.minuteMark(previous: 59.9, elapsed: 60), 1)
        XCTAssertNil(VoiceSessionLogic.minuteMark(previous: 60, elapsed: 60.1))
        XCTAssertEqual(VoiceSessionLogic.minuteMark(previous: 119.95, elapsed: 120.05), 2)
        XCTAssertEqual(VoiceSessionLogic.minuteMark(previous: 539.9, elapsed: 540), 9)
        // A late tick gives the latest minute once; the limit gives none.
        XCTAssertEqual(VoiceSessionLogic.minuteMark(previous: 59, elapsed: 181), 3)
        XCTAssertNil(VoiceSessionLogic.minuteMark(previous: 599.9, elapsed: 600))
        var marks: [Int] = []
        var previous = 0.0
        var t = 0.0
        while t <= 600 {
            if let m = VoiceSessionLogic.minuteMark(previous: previous, elapsed: t) { marks.append(m) }
            previous = t; t += 0.1
        }
        XCTAssertEqual(marks, Array(1...9), "every minute pulses exactly once, none at the limit")
    }

    func testTimerPulseOnlyJustAfterAFullMinute() {
        XCTAssertNil(VoiceSessionLogic.pulseMinute(elapsed: 59.9))
        XCTAssertEqual(VoiceSessionLogic.pulseMinute(elapsed: 60), 1)
        XCTAssertEqual(VoiceSessionLogic.pulseMinute(elapsed: 61.1), 1)
        XCTAssertNil(VoiceSessionLogic.pulseMinute(elapsed: 61.3))
        XCTAssertEqual(VoiceSessionLogic.pulseMinute(elapsed: 180.4), 3)
        XCTAssertNil(VoiceSessionLogic.pulseMinute(elapsed: 600))
    }

    func testTenMinuteCapAndCountdown() {
        XCTAssertEqual(ChatFilesLogic.maxVoiceSeconds, 600)
        XCTAssertEqual(VoiceSessionLogic.timerText(elapsed: 569).text, "9:29")
        XCTAssertFalse(VoiceSessionLogic.timerText(elapsed: 569).warn)
        XCTAssertEqual(VoiceSessionLogic.timerText(elapsed: 570).text, "0:30 left")
        XCTAssertTrue(VoiceSessionLogic.timerText(elapsed: 570).warn)
        XCTAssertEqual(VoiceSessionLogic.timerText(elapsed: 600).text, "0:00 left")
    }

    func testSoftLimitTimer() {
        XCTAssertEqual(ChatFilesLogic.maxVoiceSeconds, 600)
        XCTAssertEqual(VoiceSessionLogic.timerText(elapsed: 42).text, "0:42")
        XCTAssertFalse(VoiceSessionLogic.timerText(elapsed: 42).warn)
        let near = VoiceSessionLogic.timerText(elapsed: 575)
        XCTAssertEqual(near.text, "0:25 left")
        XCTAssertTrue(near.warn)
        XCTAssertEqual(VoiceSessionLogic.limitNote, "Voice messages can be up to 10 minutes. Yours is ready to send.")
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
