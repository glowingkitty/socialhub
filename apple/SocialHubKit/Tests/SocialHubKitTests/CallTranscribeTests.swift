import Foundation
import XCTest
@testable import SocialHubKit

/// A transcriber that "hears" fixed words (UI tests use `-SHTestTranscriber` in the app).
@MainActor
final class FakeCallTranscriber: CallTranscriber {
    var started = 0
    var stopped = 0
    var muted = false
    var available = true
    var words: [CallHeardSegment] = [
        CallHeardSegment(speaker: .remote, text: "Hallo", start: 0.2, end: 0.5),
        CallHeardSegment(speaker: .local, text: "Hi", start: 1.0, end: 1.2),
        CallHeardSegment(speaker: .local, text: "Lena", start: 1.3, end: 1.6),
    ]
    func start(media: CallMedia?) async -> Bool { started += 1; return available }
    func stop() async -> [CallHeardSegment] { stopped += 1; return words }
    func setMuted(_ muted: Bool) { self.muted = muted }
}

@MainActor
final class CallTranscribeTests: XCTestCase {
    let noSleep: LiveSleep = { _ in await Task.yield() }

    /// The same vectors as the web's frontend/tests/unit/call-transcribe.spec.ts.
    func testSharedVectors() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("frontend/tests/unit/call-transcribe.vectors.json")
        let vectors = try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
        let cases = vectors["cases"].array ?? []
        XCTAssertGreaterThan(cases.count, 5)
        for c in cases {
            let name = c["name"].string ?? ""
            let me = c["me"].string ?? ""
            var state = CallTranscribe(participants: (c["participants"].array ?? []).compactMap(\.string))
            for (index, step) in (c["steps"].array ?? []).enumerated() {
                let event = try XCTUnwrap(CallTranscribeEvent(json: step["event"]), "\(name) \(index)")
                let next = state.step(event, me: me)
                let at = "\(name) · step \(index + 1)"
                XCTAssertEqual(next.state.status.rawValue, step["status"].string, at)
                XCTAssertEqual(next.state.sections, step["sections"].int, at)
                XCTAssertEqual(next.ended, step["ended"].string, at)
                XCTAssertEqual(next.state.transcribing(me: me), step["transcribing"].bool, at)
                if let notice = step["notice"].string {
                    XCTAssertEqual(next.state.notice.map { "\($0.kind.rawValue):\($0.by)" }, notice, at)
                }
                state = next.state
            }
        }
    }

    func testTextsAndToggle() {
        let name: (String) -> String = { $0 == "b" ? "You" : "Lena" }
        var t = CallTranscribe(participants: ["a", "b"])
        XCTAssertNil(t.toggleAction(canTranscribe: false))
        XCTAssertEqual(t.toggleAction(canTranscribe: true), .request)
        XCTAssertNil(CallTranscribeText.status(t, me: "b", name: name))
        t = t.step(.request(by: "a", section: "s1"), me: "b").state
        XCTAssertEqual(t.toggleAction(canTranscribe: false), .decline)
        XCTAssertEqual(CallTranscribeText.toggleLabel(CallTranscribe(participants: ["me", "peer"]), canTranscribe: false), "Transcribe, not available here")
        XCTAssertEqual(CallTranscribeText.toggleLabel(t, canTranscribe: false), "Decline transcription")
        XCTAssertTrue(CallTranscribeText.status(t, me: "b", name: name)?.hasPrefix("Lena wants to transcribe this call on their device.") == true)
        t = t.step(.allow(by: "b", section: "s1"), me: "b").state
        XCTAssertTrue(t.on)
        XCTAssertEqual(CallTranscribeText.status(t, me: "b", name: name), "Transcribing on Lena’s device")
        XCTAssertEqual(CallTranscribeText.toggleLabel(t, canTranscribe: true), "Stop transcription")
        t = t.step(.stop(by: "b", section: "s1"), me: "b").state
        XCTAssertEqual(CallTranscribeText.status(t, me: "b", name: name), "You stopped transcription · what was transcribed is kept")
        XCTAssertEqual(CallTranscribeText.prompt, "Allow this call to be transcribed on device?")
        XCTAssertEqual(CallTranscribeText.webOnly, "Open the app to transcribe calls")
        XCTAssertEqual(CallTranscriptRecord.title(1), "Call transcript · 1 section")
        XCTAssertEqual(CallTranscriptRecord.title(2), "Call transcript · 2 sections")
        XCTAssertTrue(CallTranscribe.newSection().allSatisfy { $0.isLetter || $0.isNumber })
    }

    func testLinesMergeBothStreamsBySpeakerAndPause() {
        let segments = [
            CallHeardSegment(speaker: .local, text: "Yes,", start: 2.0, end: 2.3),
            CallHeardSegment(speaker: .remote, text: "Are", start: 0.0, end: 0.2),
            CallHeardSegment(speaker: .remote, text: "we", start: 0.3, end: 0.4),
            CallHeardSegment(speaker: .remote, text: "on?", start: 0.5, end: 0.8),
            CallHeardSegment(speaker: .local, text: "nine.", start: 2.4, end: 2.7),
            CallHeardSegment(speaker: .local, text: "Later", start: 6.0, end: 6.4),
            CallHeardSegment(speaker: .local, text: "  ", start: 7.0, end: 7.1),
        ]
        XCTAssertEqual(CallTranscriptLines.lines(segments, local: "me-id", remote: "lena-id"), [
            CallTranscriptLine(speaker: "lena-id", at: 0, text: "Are we on?"),
            CallTranscriptLine(speaker: "me-id", at: 2, text: "Yes, nine."),
            CallTranscriptLine(speaker: "me-id", at: 6, text: "Later"),
        ])
    }

    func testReceivedTranscriptMapsSpeakers() {
        let json: JSONValue = ["call": "c1", "media": "video", "truncated": true, "sections": [
            ["started_at": 1_764_400_000_000, "seconds": 42, "lines": [["speaker": "alice", "at": 0, "text": "Hi"], ["speaker": "lena", "at": 2, "text": "Hallo"]]],
        ]]
        let record = CallTranscriptRecord.received(json, personId: { $0 == "alice" ? "me" : "acct:\($0)" })
        XCTAssertEqual(record?.sections.first?.lines.map(\.speaker), ["me", "acct:lena"])
        XCTAssertEqual(record?.truncated, true)
        XCTAssertEqual(record?.note, "Video call · transcribed on device")
        XCTAssertNil(CallTranscriptRecord.received(.null, personId: { $0 }))
        let wire = CallTranscriptRecord.wire(record!.sections)
        XCTAssertEqual(wire[0]["lines"][1]["text"].string, "Hallo")
        XCTAssertEqual(wire[0]["started_at"].double, 1_764_400_000_000)
    }

    /// The live engine as the device that turns it on: asks, the other side allows, it transcribes
    /// on this device, a stop keeps the section, asking again makes a second one, and the call's end
    /// sends both sections as one encrypted message.
    func testEngineTranscribesWithConsentAndSendsTheSections() async throws {
        let core = FakeCallCore()
        let media = FakeCallMedia()
        let transcriber = FakeCallTranscriber()
        let engine = CallEngine(core: core, media: { media }, sleep: noSleep)
        engine.transcriber = transcriber
        await engine.start(chatId: "chat", media: .audio)
        func signal(_ kind: String, _ extra: [String: JSONValue] = [:]) -> JSONValue {
            var s: [String: JSONValue] = ["kind": .string(kind), "from": "lena:ll"]
            s.merge(extra) { $1 }
            return ["call_id": "call-1", "conversation_id": "chat", "epoch_id": "e1", "sender_id": "lena", "signal": .object(s)]
        }
        let live: JSONValue = [["id": "call-1", "conversation_id": "chat", "caller_id": "alice", "media": "audio", "state": "answered"]]
        core.poll = ["cursor": 5, "signals": [signal("accept"), signal("answer", ["sdp": "v=0\r\na=fingerprint:sha-256 CC:DD\r\n"])], "calls": live]
        await engine.poll()
        media.onEvent?(.connected)
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertEqual(engine.current?.transcribe?.participants, ["alice:aa", "lena:ll"])
        XCTAssertEqual(engine.current?.canTranscribe, true)

        // Asking: nothing runs until Lena allows.
        await engine.toggleTranscribe()
        let request = try XCTUnwrap(core.signals("transcribe").last)
        XCTAssertEqual(request["state"].string, "request")
        XCTAssertEqual(request["requester"].string, "alice:aa")
        let section = try XCTUnwrap(request["section"].string)
        XCTAssertEqual(engine.current?.transcribe?.status, .asking)
        XCTAssertEqual(transcriber.started, 0)
        core.poll = ["cursor": 6, "signals": [signal("transcribe", ["state": "allow", "section": .string(section)])], "calls": live]
        await engine.poll()
        XCTAssertEqual(engine.current?.transcribe?.status, .active)
        XCTAssertTrue(engine.transcribing)
        XCTAssertEqual(transcriber.started, 1)

        // Lena stops it: it stops at once, the section is kept.
        core.poll = ["cursor": 7, "signals": [signal("transcribe", ["state": "stop", "section": .string(section)])], "calls": live]
        await engine.poll()
        XCTAssertEqual(engine.current?.transcribe?.status, .off)
        XCTAssertEqual(transcriber.stopped, 1)
        XCTAssertEqual(engine.current?.transcribe?.sections, 1)

        // On again: Lena is asked again; this time this device stops it.
        await engine.toggleTranscribe()
        let second = try XCTUnwrap(core.signals("transcribe").last?["section"].string)
        XCTAssertNotEqual(second, section)
        core.poll = ["cursor": 8, "signals": [signal("transcribe", ["state": "allow", "section": .string(second)])], "calls": live]
        await engine.poll()
        XCTAssertEqual(transcriber.started, 2)
        engine.toggleMute()
        XCTAssertTrue(transcriber.muted, "muted: the microphone's words aren't transcribed")
        await engine.toggleTranscribe()
        XCTAssertEqual(core.signals("transcribe").last?["state"].string, "stop")
        XCTAssertEqual(engine.current?.transcribe?.sections, 2)

        await engine.hangUp()
        let sent = try XCTUnwrap(core.ops.last { $0.0 == "call_transcript_record" }?.1)
        XCTAssertEqual(sent["call_id"].string, "call-1")
        XCTAssertEqual(sent["sections"].array?.count, 2)
        XCTAssertEqual(sent["sections"][0]["lines"].array?.map { $0["speaker"].string ?? "" }, ["lena", "alice"])
        XCTAssertEqual(sent["sections"][0]["lines"][1]["text"].string, "Hi Lena")
        XCTAssertEqual(core.refreshed.last, "chat")
    }

    /// The other side asks: this device is asked, declines; nothing is transcribed or sent.
    func testEngineAnswersTheOtherSidesRequest() async throws {
        let core = FakeCallCore()
        let media = FakeCallMedia()
        let transcriber = FakeCallTranscriber()
        let engine = CallEngine(core: core, media: { media }, sleep: noSleep)
        engine.transcriber = transcriber
        await engine.start(chatId: "chat", media: .audio)
        func signal(_ kind: String, _ extra: [String: JSONValue] = [:]) -> JSONValue {
            var s: [String: JSONValue] = ["kind": .string(kind), "from": "lena:ll"]
            s.merge(extra) { $1 }
            return ["call_id": "call-1", "conversation_id": "chat", "epoch_id": "e1", "sender_id": "lena", "signal": .object(s)]
        }
        let live: JSONValue = [["id": "call-1", "conversation_id": "chat", "caller_id": "alice", "media": "audio", "state": "answered"]]
        core.poll = ["cursor": 5, "signals": [signal("answer", ["sdp": "v=0\r\na=fingerprint:sha-256 CC:DD\r\n"])], "calls": live]
        await engine.poll()
        media.onEvent?(.connected)
        try await Task.sleep(for: .milliseconds(50))
        engine.minimize()
        core.poll = ["cursor": 6, "signals": [signal("transcribe", ["state": "request", "section": "x1", "requester": "lena:ll"]),
                                               // A signal from someone not in the call is ignored.
                                               ["call_id": "call-1", "conversation_id": "chat", "epoch_id": "e1", "sender_id": "eve",
                                                "signal": ["kind": "transcribe", "from": "eve:ee", "state": "allow", "section": "x1"]]], "calls": live]
        await engine.poll()
        XCTAssertEqual(engine.current?.transcribe?.status, .asked)
        XCTAssertFalse(engine.minimized, "asked while minimised: the call screen comes back for the prompt")
        await engine.transcribe(.decline)
        XCTAssertEqual(core.signals("transcribe").last?["state"].string, "decline")
        XCTAssertEqual(engine.current?.transcribe?.status, .off)
        XCTAssertEqual(engine.current?.transcribe?.notice?.kind, .declined)
        XCTAssertEqual(transcriber.started, 0)
        await engine.hangUp()
        XCTAssertNil(core.ops.first { $0.0 == "call_transcript_record" })
    }

    func testDemoTheSimulatedPersonAllowsAndTheSectionsGoIntoTheChat() async throws {
        var transcripts: [CallTranscriptRecord] = []
        let demo = DemoCallEngine(chat: { _ in ("Lena", "lena") }, record: { _, _ in }, sleep: { _ in await Task.yield() })
        demo.recordTranscript = { _, record in transcripts.append(record) }
        await demo.start(chatId: "chat", media: .audio)
        for _ in 0..<40 where demo.current?.phase != .active { await Task.yield() }
        XCTAssertEqual(demo.current?.phase, .active)
        XCTAssertEqual(demo.current?.canTranscribe, true)
        await demo.toggleTranscribe()
        for _ in 0..<40 where demo.current?.transcribe?.status != .active { await Task.yield() }
        XCTAssertEqual(demo.current?.transcribe?.status, .active)
        for _ in 0..<20 { await Task.yield() }
        await demo.toggleTranscribe()
        XCTAssertEqual(demo.current?.transcribe?.status, .off)
        await demo.hangUp()
        XCTAssertEqual(transcripts.first?.sections.count, 1)
        XCTAssertEqual(transcripts.first?.title, "Call transcript · 1 section")
    }
}
