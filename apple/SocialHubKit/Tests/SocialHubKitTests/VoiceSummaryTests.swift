import SocialHubKit
import XCTest

final class VoiceSummaryTests: XCTestCase {
    static func vectors() throws -> JSONValue {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("frontend/tests/unit/message-summary.vectors.json")
        return try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
    }

    func testSharedVectors() throws {
        let v = try Self.vectors()
        for c in v["eligible"].array ?? [] {
            XCTAssertEqual(VoiceSummary.isEligible(text: c["text"].string ?? ""), c["expect"].bool, c["text"].string ?? "")
        }
        let accept = v["accept"].array ?? []
        XCTAssertEqual(accept.count, 13)
        for c in accept {
            let kind = VoiceSummary.Kind(rawValue: c["kind"].string ?? "") ?? .voice
            XCTAssertEqual(VoiceSummary.accept(c["output"].string ?? "", source: c["source"].string ?? "", kind: kind),
                           c["expect"].string, c["name"].string ?? "")
        }
        for c in v["sentences"].array ?? [] {
            let range = VoiceSummary.sentences(VoiceSummary.Kind(rawValue: c["kind"].string ?? "") ?? .voice,
                                               sourceCharacters: c["characters"].int ?? 0)
            XCTAssertEqual([range.lowerBound, range.upperBound], (c["expect"].array ?? []).compactMap(\.int))
        }
        // The on-device model check's fixtures include a self-correction in English and German (Marco, 14 Dec 2026).
        let fixtures = v["fixtures"].array ?? []
        XCTAssertTrue(fixtures.contains { $0["language"].string == "German" && ($0["mustNotInclude"].array ?? []).count > 0 })
        XCTAssertTrue(fixtures.allSatisfy { VoiceSummary.isEligible(text: $0["text"].string ?? "") })
    }

    func testInstructionsAskForOneParagraphWithTheFinalVersion() {
        let voice = VoiceSummary.instructions(.voice, language: "German", sourceCharacters: 400)
        XCTAssertTrue(voice.contains("ONE short paragraph of 1 to 2 complete sentences in German"))
        XCTAssertTrue(voice.contains("state only the final version"))
        XCTAssertTrue(voice.contains("No bullet points"))
        XCTAssertTrue(voice.contains("no speaker names"))
        XCTAssertTrue(VoiceSummary.instructions(.voice, language: nil, sourceCharacters: 2_000)
            .contains("1 to 2 complete sentences in the same language as the message"))
        let call = VoiceSummary.instructions(.call, language: "English", sourceCharacters: 400)
        XCTAssertTrue(call.contains("1 to 2 complete sentences in English"))
        XCTAssertTrue(call.contains("do not go through the call speaker by speaker"))
        XCTAssertEqual(VoiceSummary.paragraph([" One. ", "", "Two."]), "One. Two.")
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
}
