import XCTest
@testable import SocialHubKit

/// The call transcript as one list and its exported file: the same vectors as the web's
/// frontend/tests/unit/call-transcript-file.spec.ts.
final class CallTranscriptFileTests: XCTestCase {
    func testSharedVectors() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("frontend/tests/unit/call-transcript-file.vectors.json")
        let vectors = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
        let cases = vectors["cases"].array ?? []
        XCTAssertEqual(cases.count, 3)
        for c in cases {
            let name = c["name"].string ?? ""
            let sections = (c["sections"].array ?? []).map { s in
                CallTranscriptSection(startedAt: s["startedAt"].double ?? 0, seconds: s["seconds"].int ?? 0,
                                      lines: (s["lines"].array ?? []).map { l in
                                          CallTranscriptLine(speaker: l["speaker"].string ?? "", at: Int((l["at"].double ?? 0).rounded(.down)), text: l["text"].string ?? "")
                                      })
            }
            let record = CallTranscriptRecord(media: "audio", sections: sections)
            let expected = (c["entries"].array ?? []).map {
                CallTranscriptEntry(speaker: $0["speaker"].string ?? "", seconds: $0["seconds"].int ?? -1, text: $0["text"].string ?? "")
            }
            XCTAssertEqual(record.entries, expected, name)
            let names = c["names"]
            let file = CallTranscriptFile.text(header: c["header"].string ?? "", entries: record.entries) { names[$0].string ?? $0 }
            XCTAssertEqual(file, c["file"].string, name)
        }
    }

    func testClockAndFileName() {
        XCTAssertEqual([0, 5, 59, 60, 723, 3600, 3723].map(CallTranscriptFile.clock),
                       ["0:00", "0:05", "0:59", "1:00", "12:03", "1:00:00", "1:02:03"])
        XCTAssertEqual(CallTranscriptFile.name(startedAt: 1_765_544_700_000, timeZone: TimeZone(identifier: "Europe/Berlin")!),
                       "SocialHub call transcript 2025-12-12 14-05.txt")
    }
}
