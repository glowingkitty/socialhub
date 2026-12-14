import XCTest
@testable import SocialHubKit

/// Shared AI summaries (Marco, 14 Dec 2026): one per message part, synced to every participant.
final class MessageSummariesTests: XCTestCase {
    private func summary(_ id: String, target: String = "m1", part: String = "voice-0", text: String, again: Bool = false) -> Message {
        var m = Message(id: id, authorId: "me", text: "AI summary", time: "", sentAt: nil)
        m.messageSummary = MessageSummaryRecord(target: target, part: part, text: text, model: "apple", again: again)
        return m
    }

    func testReceivedOnlyWhatTheCoreSends() throws {
        let ok = try JSONDecoder().decode(JSONValue.self, from: Data(#"{"target":"m1","part":"voice-0","text":"Arriving around 17:00.","model":"apple"}"#.utf8))
        XCTAssertEqual(MessageSummaryRecord.received(ok)?.text, "Arriving around 17:00.")
        XCTAssertEqual(MessageSummaryRecord.received(ok)?.again, false)
        for bad in [#"{"target":"m1","part":"image-0","text":"x","model":"apple"}"#,
                    #"{"target":"m1","part":"text","text":"  ","model":"apple"}"#,
                    #"{"target":"m1","part":"text","text":"x","model":"cloud"}"#,
                    #"{"part":"text","text":"x","model":"apple"}"#] {
            XCTAssertNil(MessageSummaryRecord.received(try JSONDecoder().decode(JSONValue.self, from: Data(bad.utf8))), bad)
        }
        XCTAssertTrue(MessageSummaries.partOK("pdf-12"))
        XCTAssertFalse(MessageSummaries.partOK("pdf-123"))
        XCTAssertFalse(MessageSummaries.partOK("voice-"))
    }

    func testFirstWinsUnlessSummarisedAgain() {
        let raced = MessageSummaries.shared([summary("a", text: "First."), summary("b", text: "Second, raced.")])
        XCTAssertEqual(raced["m1/voice-0"]?.text, "First.")
        let again = MessageSummaries.shared([summary("a", text: "First."), summary("b", text: "Again.", again: true),
                                             summary("c", text: "Raced late.")])
        XCTAssertEqual(again["m1/voice-0"]?.text, "Again.")
        let other = MessageSummaries.shared([summary("a", text: "Voice."), summary("b", part: "text", text: "Text.")])
        XCTAssertEqual(other.count, 2)
    }

    func testSummariesAreNotTimelineEntriesOrTheLastMessage() {
        let original = Message(id: "m1", authorId: "lena", text: "A long voice message", time: "", sentAt: nil)
        let messages = [original, summary("s", text: "Short.")]
        XCTAssertEqual(CallCards.entries(messages).count, 1)
        XCTAssertEqual(MessageSummaries.lastVisible(messages)?.id, "m1")
        XCTAssertEqual(MessageSummaries.part(of: original), "text")
        XCTAssertNil(MessageSummaries.part(of: messages[1]))
    }

    func testACallSummaryMadeAgainReplacesTheFirst() {
        var transcript = Message(id: "t", authorId: "me", text: "Call transcript", time: "", sentAt: Date(timeIntervalSince1970: 100))
        transcript.callTranscript = CallTranscriptRecord(media: "audio", sections: [], call: "c1")
        var first = Message(id: "s1", authorId: "me", text: "Call summary", time: "", sentAt: Date(timeIntervalSince1970: 101))
        first.callSummary = CallSummaryRecord(call: "c1", bullets: ["First."], model: "apple")
        var raced = first; raced.id = "s2"; raced.callSummary?.bullets = ["Raced."]
        var again = first; again.id = "s3"; again.callSummary = CallSummaryRecord(call: "c1", bullets: ["Again."], model: "browser", again: true)
        guard case .call(let card) = CallCards.entries([transcript, first, raced]).first else { return XCTFail("no card") }
        XCTAssertEqual(card.summary?.id, "s1")
        guard case .call(let replaced) = CallCards.entries([transcript, first, again, raced]).first else { return XCTFail("no card") }
        XCTAssertEqual(replaced.summary?.id, "s3")
        XCTAssertEqual(replaced.summary?.callSummary?.text, "Again.")
    }
}
