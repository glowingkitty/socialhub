import XCTest
@testable import SocialHubKit

final class WatchVoiceOutboxTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    private func entry(_ id: String, at offset: TimeInterval = 0, handed: Bool = true) -> WatchVoiceEntry {
        WatchVoiceEntry(id: id, chatId: "c", createdAt: t0.addingTimeInterval(offset), handedToPhone: handed)
    }

    func testWaitsForPhoneThenSendsWithoutTranscript() {
        let e = entry("a")
        XCTAssertFalse(WatchVoiceOutboxLogic.isReadyToSend(e, now: t0.addingTimeInterval(5)))
        XCTAssertTrue(WatchVoiceOutboxLogic.isReadyToSend(e, now: t0.addingTimeInterval(15)))
        XCTAssertEqual(WatchVoiceOutboxLogic.nextWake([e], now: t0.addingTimeInterval(5)), 10)
    }

    func testNoHandoffSendsAtOnce() {
        XCTAssertTrue(WatchVoiceOutboxLogic.isReadyToSend(entry("a", handed: false), now: t0))
    }

    func testAnswerAddsTranscriptAndReleases() {
        let updated = WatchVoiceOutboxLogic.applyingAnswer(to: [entry("a"), entry("b")], id: "a",
                                                            text: " Hello there ", language: "en")
        XCTAssertEqual(updated[0].transcript?.text, "Hello there")
        XCTAssertEqual(updated[0].transcript?.lang, "en")
        XCTAssertTrue(WatchVoiceOutboxLogic.isReadyToSend(updated[0], now: t0))
        XCTAssertFalse(WatchVoiceOutboxLogic.isReadyToSend(updated[1], now: t0))
    }

    func testEmptyAnswerReleasesWithoutTranscript() {
        let updated = WatchVoiceOutboxLogic.applyingAnswer(to: [entry("a")], id: "a", text: nil, language: nil)
        XCTAssertNil(updated[0].transcript)
        XCTAssertTrue(updated[0].phoneAnswered)
        XCTAssertTrue(WatchVoiceOutboxLogic.isReadyToSend(updated[0], now: t0))
    }

    func testOldestReadyFirstAndExpiry() {
        let older = entry("old", at: 0, handed: false), newer = entry("new", at: 1, handed: false)
        XCTAssertEqual(WatchVoiceOutboxLogic.next([newer, older], now: t0.addingTimeInterval(2))?.id, "old")
        let week = t0.addingTimeInterval(WatchVoiceOutboxLogic.lifetime + 1)
        XCTAssertNil(WatchVoiceOutboxLogic.next([older], now: week))
        XCTAssertEqual(WatchVoiceOutboxLogic.adding(newer, to: [older], now: week).map(\.id), ["new"])
    }

    func testCapKeepsNewest() {
        var list: [WatchVoiceEntry] = []
        for i in 0..<25 { list = WatchVoiceOutboxLogic.adding(entry("e\(i)", at: Double(i)), to: list, now: t0) }
        XCTAssertEqual(list.count, WatchVoiceOutboxLogic.maxEntries)
        XCTAssertEqual(list.last?.id, "e24")
    }

    func testHandoffMessages() {
        XCTAssertEqual(WatchVoiceHandoff.requestId(WatchVoiceHandoff.request(id: "x")), "x")
        XCTAssertNil(WatchVoiceHandoff.requestId(["kind": "other", "id": "x"]))
        let answer = WatchVoiceHandoff.parseAnswer(WatchVoiceHandoff.answer(id: "x", text: "hi", language: "de"))
        XCTAssertEqual(answer?.id, "x"); XCTAssertEqual(answer?.text, "hi"); XCTAssertEqual(answer?.language, "de")
        XCTAssertNil(WatchVoiceHandoff.parseAnswer(WatchVoiceHandoff.answer(id: "x", text: nil, language: nil))?.text)
        XCTAssertNil(WatchVoiceHandoff.parseAnswer(["kind": "voice-transcript"]))
    }
}
