import XCTest
@testable import SocialHubKit

final class VoicePausesTests: XCTestCase {
    func testParsesTheDetectorAndMeasuresTheSaving() throws {
        let json = Data(#"{"duration":27.1,"shortened":17.3,"speech":[[0.5,4.1]],"cuts":[[4.36,7.39],[15.72,20.73],[25.34,27.1]]}"#.utf8)
        let pauses = try XCTUnwrap(VoicePauses(json: json))
        XCTAssertEqual(pauses.cuts.count, 3)
        XCTAssertEqual(pauses.shortened, 17.3, accuracy: 0.01)
        XCTAssertTrue(pauses.worthShortening)
        XCTAssertFalse(VoicePauses(duration: 10, cuts: [.init(start: 2, end: 2.5)]).worthShortening)
        XCTAssertNil(VoicePauses(json: Data("{}".utf8)))
    }

    func testMapsOriginalTimesOntoTheShortenedRecording() {
        let pauses = VoicePauses(duration: 10, cuts: [.init(start: 1.25, end: 6.75)])
        XCTAssertEqual(pauses.shortenedTime(1), 1)
        XCTAssertEqual(pauses.shortenedTime(4), 1.25)
        XCTAssertEqual(pauses.shortenedTime(7.9), 2.4, accuracy: 1e-9)
    }

    func testCutsEveryChannelWithFadesAtTheJoin() {
        let rate = 1_000.0
        let channel = [Float](repeating: 1, count: 4_000)
        let pauses = VoicePauses(duration: 4, cuts: [.init(start: 1, end: 3)])
        let out = pauses.cut([channel, channel], rate: rate)
        XCTAssertEqual(out.count, 2)
        XCTAssertEqual(out[0].count, 2_000)
        XCTAssertEqual(out[0][0], 1)
        XCTAssertEqual(out[0][999], 0, accuracy: 0.1)
        XCTAssertEqual(out[0][1_000], 0, accuracy: 0.1)
        XCTAssertEqual(out[0][1_500], 1)
        XCTAssertEqual(out[1], out[0])
    }

    func testNoCutsKeepsTheAudio() {
        let channel: [Float] = [0.1, 0.2, 0.3]
        XCTAssertEqual(VoicePauses(duration: 3, cuts: []).cut([channel], rate: 1), [channel])
    }

    /// "Pauses removed" travels with the message (encrypted), absent when nothing was shortened.
    func testTheUploadCarriesThePausesRemovedMark() {
        var upload = ChatFileUpload(kind: .audio, data: Data([1]), filename: "Voice message.m4a", mime: "audio/mp4", duration: 4, waveform: [1])
        XCTAssertEqual(upload.json(handle: "h")["pauses_removed"], .null)
        upload.pausesRemoved = true
        XCTAssertEqual(upload.json(handle: "h")["pauses_removed"], .bool(true))
    }
}
