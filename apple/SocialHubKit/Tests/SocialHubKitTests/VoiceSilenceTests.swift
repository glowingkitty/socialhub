import SocialHubKit
import XCTest

final class VoiceSilenceTests: XCTestCase {
    func testQuietSpeechAndShortPauseStayWhileLongRoomToneIsCut() {
        let rate = 8000
        let pcm: [Float] = (0..<(10 * rate)).map { i in
            let time = Double(i) / Double(rate)
            let speech = time < 1 || (time >= 7 && time < 8) || time >= 9.5
            return Float((speech ? 0.006 : 0.0007) * sin(Double(i) * 0.23) + 0.004)
        }
        let map = pcm.withUnsafeBufferPointer { VoiceSilence.detect(channels: [$0], rate: Double(rate)) }
        XCTAssertEqual(map.cuts, [.init(start: 1.25, end: 6.75)])
        XCTAssertEqual(map.compactTime(10), 4.5)
        XCTAssertEqual(map.originalTime(1.25), 6.75)
        XCTAssertEqual(map.originalTime(map.compactTime(7.5)), 7.5)
    }

    func testExactThresholdAndEntirelyQuietVoiceMessage() {
        let pcm = [Float](repeating: 0, count: 24_000)
        pcm.withUnsafeBufferPointer {
            let short = UnsafeBufferPointer(rebasing: $0.prefix(12_000))
            XCTAssertEqual(VoiceSilence.detect(channels: [short], rate: 8000).cuts, [])
            let map = VoiceSilence.detect(channels: [$0], rate: 8000)
            XCTAssertEqual(map.cuts, [.init(start: 0.25, end: 2.75)])
            XCTAssertEqual(map.compactTime(3), 0.5)
        }
    }

    func testPausesThatHoldTranscribedWordsAreNotSkipped() {
        // The same numbers as the web's voice-silence.spec.ts.
        let quiet = VoiceSilence(cuts: [.init(start: 0.75, end: 179.25)])
        XCTAssertTrue(quiet.coversSpeech(duration: 180, words: [], wordCount: 400))
        XCTAssertFalse(VoiceSilence(cuts: [.init(start: 3.25, end: 9.75)]).coversSpeech(duration: 20, words: [], wordCount: 30))
        let words: [(start: Double, end: Double)] = [(0.2, 1.1), (10.1, 10.9)]
        XCTAssertFalse(VoiceSilence(cuts: [.init(start: 1.5, end: 9.7)]).coversSpeech(duration: 12, words: words, wordCount: 2))
        XCTAssertTrue(VoiceSilence(cuts: [.init(start: 1.5, end: 10.6)]).coversSpeech(duration: 12, words: words, wordCount: 2))
        XCTAssertFalse(VoiceSilence().coversSpeech(duration: 12, words: words, wordCount: 2))
    }
}
