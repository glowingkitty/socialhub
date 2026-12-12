import SocialHubKit
import XCTest

final class VoiceSummaryTests: XCTestCase {
    func testEligibilityUsesWrappedLinesOrTenMinuteDuration() {
        XCTAssertFalse(VoiceSummary.isEligible(text: "See you later.", duration: 599, exceedsFiveLines: false))
        XCTAssertTrue(VoiceSummary.isEligible(text: "See you later.", duration: 600, exceedsFiveLines: false))
        XCTAssertTrue(VoiceSummary.isEligible(text: "A long transcript.", duration: 20, exceedsFiveLines: true))
        XCTAssertFalse(VoiceSummary.isEligible(text: " \n ", duration: 600, exceedsFiveLines: true))
    }

    func testDefaultAndUserChoiceDependOnAReadySummary() {
        typealias State = VoiceSummary.Presentation
        XCTAssertEqual(State(summaryReady: false, prefersFull: false, followingPlayback: false), .full)
        XCTAssertEqual(State(summaryReady: true, prefersFull: nil, followingPlayback: false), .summary)
        XCTAssertEqual(State(summaryReady: true, prefersFull: true, followingPlayback: false), .expanded)
        XCTAssertEqual(State(summaryReady: true, prefersFull: nil, followingPlayback: true), .expanded)
        XCTAssertEqual(State(summaryReady: true, prefersFull: false, followingPlayback: true), .summary)
        XCTAssertEqual(State(summaryReady: false, prefersFull: true, followingPlayback: true), .full)
    }

    func testChunksPreserveLateTopicsAndUnicode() {
        let text = String(repeating: "Der Treffpunkt ist neben der großen Tür. ", count: 100)
            + String(repeating: "🎙️", count: 450) + " Letzter Punkt: Mittwoch."
        let chunks = VoiceSummary.chunks(text)
        XCTAssertGreaterThan(chunks.count, 3)
        XCTAssertTrue(chunks.allSatisfy { $0.utf8.count <= 1_800 })
        XCTAssertEqual(chunks.joined(), text)
    }

    func testBulletsAreShortUniqueAndBounded() {
        let output = ["", "  First\npoint ", "First point", String(repeating: "a", count: 201),
                      "Second", "Third", "Fourth", "Fifth"]
        XCTAssertEqual(VoiceSummary.bullets(output), ["First point", "Second", "Third", "Fourth"])
    }
}
