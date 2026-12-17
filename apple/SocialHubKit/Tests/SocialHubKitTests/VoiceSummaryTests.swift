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
        // The on-device model check's fixtures include a self-correction in English and German (Marco, 14 Dec 2026).
        let fixtures = v["fixtures"].array ?? []
        XCTAssertTrue(fixtures.contains { $0["language"].string == "German" && ($0["mustNotInclude"].array ?? []).count > 0 })
        XCTAssertTrue(fixtures.allSatisfy { VoiceSummary.isEligible(text: $0["text"].string ?? "") })
    }

    func testInstructionsKeepTheSendersVoiceAndHedges() {
        let voice = VoiceSummary.instructions(.voice, language: "German", names: ["xHain"])
        XCTAssertTrue(voice.contains("in German"))
        XCTAssertTrue(voice.contains("in the first person, as the sender"))
        XCTAssertTrue(voice.contains("\"probably\""))
        XCTAssertTrue(voice.hasSuffix("spell it like this: xHain."))
        XCTAssertTrue(VoiceSummary.instructions(.call, language: nil).contains("Name participants"))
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

    func testDigitsAreForbiddenOnlyWhenTheSourceHasNone() {
        XCTAssertNil(VoiceSummary.wordsOnlyGrammar(source: "um 17 Uhr"))
        XCTAssertTrue(VoiceSummary.wordsOnlyGrammar(source: "halb acht")?.contains("๐-๙") == true)
        XCTAssertFalse(VoiceSummary.wordsOnlyGrammar(source: "八点见")?.contains("八") == true)
    }

    func testChunksPreserveLateTopicsAndUnicode() {
        let text = String(repeating: "Der Treffpunkt ist neben der großen Tür. ", count: 600) + " Letzter Punkt: Mittwoch."
        let chunks = VoiceSummary.chunks(text)
        XCTAssertGreaterThan(chunks.count, 2)
        XCTAssertTrue(chunks.allSatisfy { $0.utf8.count <= 9_000 })
        XCTAssertEqual(chunks.joined(), text)
    }

    func testTenMinutesOfSpeechAreReadInOnePass() throws {
        let text = String(repeating: "Wir haben über den Raum und die Zeit gesprochen. ", count: 190)
        var inputs: [String] = []
        _ = try VoiceSummary.compose(text, kind: .voice) { input, _, _ in
            inputs.append(input)
            return "Ich habe über Raum und Zeit gesprochen."
        } grounded: { _ in true } progress: { _ in }
        XCTAssertEqual(inputs, [text])
    }

    func testVeryLongCallsAreReducedToNotesFirst() throws {
        let text = String(repeating: "Lena: We talked about the room and the supplies. ", count: 600)
        var passes = 0
        let result = try VoiceSummary.compose(text, kind: .call) { _, instructions, _ in
            passes += 1
            return instructions.contains("Write short notes") ? "Room and supplies." : "We talked about the room and supplies."
        } grounded: { _ in true } progress: { _ in }
        XCTAssertGreaterThan(passes, 2)
        XCTAssertEqual(result, "We talked about the room and supplies.")
    }

    func testRetriesOutputLimitAndKeepsTheNumberGuard() throws {
        let text = String(repeating: "Beim Treffen ging es um den Raum und die Zeit. ", count: 9)
            + "Die Werkstatt beginnt am Samstag um 11 Uhr in der Bibliothek."
        var limits: [Int] = []
        let result = try VoiceSummary.compose(text, kind: .voice) { _, _, limit in
            limits.append(limit)
            if limits.count == 1 { throw VoiceSummary.Failure.outputLimit }
            return "Die Werkstatt beginnt am Samstag um 11 Uhr in der Bibliothek."
        } grounded: { _ in true } progress: { _ in }
        XCTAssertEqual(limits, [128, 256])
        XCTAssertTrue(result.contains("11 Uhr"))
        XCTAssertThrowsError(try VoiceSummary.compose(text, kind: .voice, generate: { _, _, _ in
            "Die Werkstatt beginnt um 14 Uhr."
        }, grounded: { _ in true }, progress: { _ in })) {
            XCTAssertEqual($0 as? VoiceSummary.Failure, .grounding)
        }
    }
}
