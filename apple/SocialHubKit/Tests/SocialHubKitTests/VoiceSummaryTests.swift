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

    func testTheFooterNamesTheModelThatMadeTheSummary() {
        XCTAssertEqual(MessageSummaries.note("gemma-4-e2b"), "Processed on device with Gemma 4 E2B")
        XCTAssertEqual(MessageSummaries.note("browser"), "Processed on device with the browser’s built-in model")
    }

    func testChunksPreserveLateTopicsAndUnicode() {
        let text = String(repeating: "Der Treffpunkt ist neben der großen Tür. ", count: 100)
            + String(repeating: "🎙️", count: 450) + " Letzter Punkt: Mittwoch."
        let chunks = VoiceSummary.chunks(text)
        XCTAssertGreaterThan(chunks.count, 3)
        XCTAssertTrue(chunks.allSatisfy { $0.utf8.count <= 1_800 })
        XCTAssertEqual(chunks.joined(), text)
    }
    func testLongTranscriptSummarizesEveryPartBeforeMergingTheCorrection() throws {
        let start = String(repeating: "We discussed the room, the supplies and the check-in table. ", count: 100)
        let text = start + "Correction: the workshop starts at 11 in the library."
        var inputs: [String] = []
        var completions: [Double] = []
        let result = try VoiceSummary.compose(text, kind: .voice) { input, instructions, _ in
            inputs.append(input)
            if instructions.contains("chronological notes") {
                XCTAssertTrue(input.contains("11 in the library"))
                XCTAssertLessThan(input.utf8.count, 1_800)
                return "The workshop starts at 11 in the library."
            }
            return input.contains("11 in the library")
                ? "The latest correction is 11 in the library."
                : "We discussed the room and supplies."
        } grounded: { _ in
            true
        } progress: {
            completions.append($0)
        }
        XCTAssertEqual(result, "The workshop starts at 11 in the library.")
        XCTAssertEqual(inputs.dropLast().joined(), text)
        XCTAssertEqual(completions.count, inputs.count - 1)
        XCTAssertEqual(completions.last, 0.5)
        XCTAssertEqual(completions.sorted(), completions)
    }

    func testRetriesOutputLimitAndKeepsTheGroundingGuard() throws {
        let text = String(repeating: "Beim Treffen ging es um den Raum und die Zeit. ", count: 9)
            + "Die Werkstatt beginnt am Samstag um 11 Uhr in der Bibliothek."
        var limits: [Int] = []
        let result = try VoiceSummary.compose(text, kind: .voice) { _, _, limit in
            limits.append(limit)
            if limits.count == 1 { throw VoiceSummary.Failure.outputLimit }
            return "Die Werkstatt beginnt am Samstag um 11 Uhr in der Bibliothek."
        } grounded: { _ in true } progress: { _ in }
        XCTAssertEqual(limits, [192, 320])
        XCTAssertTrue(result.contains("11 Uhr"))
        XCTAssertThrowsError(try VoiceSummary.compose(text, kind: .voice, generate: { _, _, _ in
            "Die Werkstatt beginnt um 14 Uhr."
        }, grounded: { _ in true }, progress: { _ in })) {
            XCTAssertEqual($0 as? VoiceSummary.Failure, .grounding)
        }
    }

    func testLongTranscriptReducesSeveralPassesAndRejectsAnUnfinishedMerge() throws {
        let text = String(repeating: "Die Werkstatt beginnt am Samstag in der großen Bibliothek. ", count: 450)
        var progress: [Double] = []
        XCTAssertThrowsError(try VoiceSummary.compose(text, kind: .voice, generate: { _, prompt, _ in
            if prompt.contains("chronological notes") { throw VoiceSummary.Failure.outputLimit }
            return String(repeating: "Die Werkstatt beginnt am Samstag in der großen Bibliothek. ", count: 5)
        }, grounded: { _ in true }, progress: { progress.append($0) })) {
            XCTAssertEqual($0 as? VoiceSummary.Failure, .outputLimit)
        }
        XCTAssertGreaterThan(progress.last ?? 0, 0.5)
        XCTAssertEqual(progress.sorted(), progress)
    }

    func testExtractiveSummaryKeepsTheOriginalLateCorrection() throws {
        let earlier = Array(repeating: "We discussed where to find the supplies for the workshop.", count: 100)
        let updated = "Return the key to reception by one fifteen on Saturday."
        let sentences = earlier + [updated]
        let source = sentences.joined(separator: " ")
        var seenLateCorrection = false
        let result = try VoiceSummary.extract(sentences, source: source) { choices, _, final in
            if let index = choices.firstIndex(of: updated) {
                if final { seenLateCorrection = true }
                return [index]
            }
            return [0]
        } progress: { _ in }
        XCTAssertTrue(seenLateCorrection)
        XCTAssertEqual(result, updated)
    }

}
