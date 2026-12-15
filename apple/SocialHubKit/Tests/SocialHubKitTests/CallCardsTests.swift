import XCTest
@testable import SocialHubKit

/// One call card per call (Marco, 13 Dec 2026): the same vectors as the web's
/// frontend/tests/unit/call-card.spec.ts.
final class CallCardsTests: XCTestCase {
    static func message(_ v: JSONValue) -> Message {
        let at = Date(timeIntervalSince1970: (v["at"].double ?? 0) / 1000)
        var m = Message(id: v["id"].string ?? "", authorId: "me", text: v["text"].string ?? "", time: "", sentAt: at)
        let call = v["call"]
        if let outcome = call["outcome"].string.flatMap(CallRecord.Outcome.init(rawValue:)) {
            m.call = CallRecord(media: call["media"].string ?? "audio", outcome: outcome, seconds: call["seconds"].int ?? 0,
                                outgoing: call["outgoing"].bool ?? false, group: call["group"].bool == true ? true : nil)
        }
        let t = v["transcript"]
        if let media = t["media"].string {
            let lines = (t["lines"].array ?? []).enumerated().map { i, text in
                CallTranscriptLine(speaker: i % 2 == 1 ? "me" : "lena", at: i * 3, text: text.string ?? "")
            }
            m.callTranscript = CallTranscriptRecord(media: media, sections: [CallTranscriptSection(startedAt: (v["at"].double ?? 0) - 60_000, seconds: 60, lines: lines)],
                                                    call: t["call"].string, rough: t["rough"].bool ?? false)
        }
        if let call = v["summary"]["call"].string {
            m.callSummary = CallSummaryRecord(call: call, bullets: ["A point"], model: "gemma-4-e2b")
        }
        return m
    }

    func testCompletedCallUsesItsStartAcrossAPageBoundary() throws {
        let started = Self.message(["id": "start", "at": 1, "call": ["outcome": "started"]])
        let ended = Self.message(["id": "end", "at": 2, "call": ["outcome": "completed", "seconds": 12]])
        let page = [ended]
        let companions = ChatPageProjection.companions(of: page, in: [started, ended])
        let rendered = ChatPageProjection.ordered(page, companions: companions)
        XCTAssertEqual(rendered.map(\.id), ["start", "end"])
        guard case let .call(card) = try XCTUnwrap(CallCards.entries(rendered).first) else {
            return XCTFail("Expected a grouped call")
        }
        XCTAssertEqual(card.started?.id, "start")
        XCTAssertEqual(card.seconds, 12)
    }

    func testSharedVectors() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("frontend/tests/unit/call-card.vectors.json")
        let vectors = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
        let time = vectors["time"].string
        let cases = vectors["cases"].array ?? []
        XCTAssertEqual(cases.count, 11)
        for c in cases {
            let name = c["name"].string ?? ""
            let now = Date(timeIntervalSince1970: (c["now"].double ?? 0) / 1000)
            let entries = CallCards.entries((c["messages"].array ?? []).map(Self.message))
            let expected = c["expect"].array ?? []
            XCTAssertEqual(entries.count, expected.count, name)
            for (entry, want) in zip(entries, expected) {
                switch entry {
                case .message(let m):
                    XCTAssertEqual(m.id, want["message"].string, name)
                case .call(let card):
                    XCTAssertEqual(card.id, want["card"].string, name)
                    XCTAssertEqual(card.started?.id, want["started"].string, name)
                    XCTAssertEqual(card.ended?.id, want["ended"].string, name)
                    XCTAssertEqual(card.transcript?.id, want["transcript"].string, name)
                    XCTAssertEqual(card.summary?.id, want["summary"].string, name)
                    XCTAssertEqual(card.body(now: now).rawValue, want["body"].string, name)
                    XCTAssertEqual(card.startedAt.map { ($0.timeIntervalSince1970 * 1000).rounded() }, want["startedAt"].double, name)
                    XCTAssertEqual(card.seconds, want["seconds"].int, name)
                    XCTAssertEqual(card.outgoing, want["outgoing"].bool, name)
                    XCTAssertEqual(card.header(time: time), want["header"].string, name)
                }
            }
        }
    }

    func testSummarisingLastsTwoMinutes() {
        XCTAssertEqual(CallCard.summaryWait, 120)
        XCTAssertEqual(CallCard.previewLines, 2)
        XCTAssertEqual(L10n.Calls.cardSummarising, "Summarising…")
        XCTAssertEqual(L10n.Calls.cardShowTranscript, "Show transcript")
    }
}
