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
}
