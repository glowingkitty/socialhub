import Foundation
import XCTest
@testable import SocialHubKit

/// A clock the test moves by hand: every `sleep` waits until `advance` passes its due time, in
/// due order. (An instant sleep let the 45 s "nobody answered" timer win over the 2.4 s answer.)
final class ManualClock: @unchecked Sendable {
    private let lock = NSLock()
    private var now = 0
    private var serial = 0
    private var waiters: [(due: Int, serial: Int, resume: CheckedContinuation<Void, Never>)] = []

    var sleep: LiveSleep { { [self] duration in await self.wait(duration) } }

    private func wait(_ duration: Duration) async {
        let parts = duration.components
        let ms = Int(parts.seconds) * 1000 + Int(parts.attoseconds / 1_000_000_000_000_000)
        await withCheckedContinuation { (resume: CheckedContinuation<Void, Never>) in
            lock.withLock {
                serial += 1
                waiters.append((due: now + ms, serial: serial, resume: resume))
            }
        }
    }

    private func popDue(by target: Int) -> CheckedContinuation<Void, Never>? {
        lock.withLock {
            guard let next = waiters.enumerated().filter({ $0.element.due <= target })
                .min(by: { ($0.element.due, $0.element.serial) < ($1.element.due, $1.element.serial) }) else { return nil }
            let waiter = waiters.remove(at: next.offset)
            now = max(now, waiter.due)
            return waiter.resume
        }
    }

    /// Moves time forward and lets each due sleeper (and what it starts) run before the next.
    @MainActor func advance(ms: Int) async {
        let target = lock.withLock { now + ms }
        for _ in 0..<30 { await Task.yield() }   // timers started just before register first
        while let resume = popDue(by: target) {
            resume.resume()
            for _ in 0..<30 { await Task.yield() }
        }
        lock.withLock { now = target }
    }
}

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
    func start(media: AnyObject?) async -> Bool { started += 1; return available }
    func stop() async -> [CallHeardSegment] { stopped += 1; return words }
    func setMuted(_ muted: Bool) { self.muted = muted }
}

/// A summarizer that returns fixed bullets and keeps what it was given.
@MainActor
final class FakeCallSummarizer: CallSummarizer {
    var model: String? = "gemma-4-e2b"
    var given: [String] = []
    func summarize(_ text: String) async throws -> [String] { given.append(text); return ["  Saturday at nine ", "Saturday at nine", "Bikes"] }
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
            for (by, cap) in c["caps"].object ?? [:] {
                state = state.step(.cap(by: by, level: cap["level"].int ?? 0, power: cap["power"].int ?? 1), me: me).state
            }
            for (index, step) in (c["steps"].array ?? []).enumerated() {
                let event = try XCTUnwrap(CallTranscribeEvent(json: step["event"]), "\(name) \(index)")
                let next = state.step(event, me: me)
                let at = "\(name) · step \(index + 1)"
                XCTAssertEqual(next.state.status.rawValue, step["status"].string, at)
                XCTAssertEqual(next.state.sections, step["sections"].int, at)
                XCTAssertEqual(next.ended, step["ended"].string, at)
                XCTAssertEqual(next.state.transcribing(me: me), step["transcribing"].bool, at)
                if case .object(let o) = step, o["transcriber"] != nil {
                    XCTAssertEqual(next.state.transcriber, step["transcriber"].string, "\(at) transcriber")
                }
                if case .object(let o) = step, o["action"] != nil {
                    XCTAssertEqual(next.state.toggleAction(canTranscribe: false)?.rawValue, step["action"].string, "\(at) action")
                }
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
        t = t.step(.cap(by: "a", level: 4, power: 2), me: "b").state
        XCTAssertEqual(t.toggleAction(canTranscribe: false), .request, "another device can transcribe: anyone may ask")
        XCTAssertEqual(t.toggleAction(canTranscribe: true), .request)
        XCTAssertNil(CallTranscribeText.status(t, me: "b", name: name))
        t = t.step(.request(by: "a", section: "s1"), me: "b").state
        XCTAssertEqual(t.toggleAction(canTranscribe: false), .decline)
        XCTAssertEqual(CallTranscribeText.toggleLabel(CallTranscribe(participants: ["me", "peer"]), canTranscribe: false), "Transcribe, not available here")
        XCTAssertEqual(CallTranscribeText.toggleLabel(t, canTranscribe: false), "Decline transcription")
        XCTAssertTrue(CallTranscribeText.status(t, me: "b", name: name)?.hasPrefix("Lena wants to transcribe this call.") == true)
        t = t.step(.allow(by: "b", section: "s1"), me: "b").state
        XCTAssertTrue(t.on)
        XCTAssertEqual(CallTranscribeText.status(t, me: "b", name: name), "Transcribing on Lena’s device · AI summary at the end")
        let native = t.step(.cap(by: "a", level: 2, power: 2), me: "b").state
        XCTAssertEqual(CallTranscribeText.status(native, me: "b", name: name), "Transcribing on Lena’s device · AI summary added later")
        let browser = t.step(.cap(by: "a", level: 0, power: 2), me: "b").state.step(.cap(by: "b", level: 1, power: 2), me: "b").state
        XCTAssertEqual(browser.transcriber, "b", "Lena's app can't any more: the browser takes over")
        XCTAssertEqual(CallTranscribeText.status(browser, me: "b", name: name),
                       "Transcribing on your device · rough browser transcript, AI summary added later")
        XCTAssertEqual(CallTranscribeText.toggleLabel(t, canTranscribe: true), "Stop transcription")
        t = t.step(.stop(by: "b", section: "s1"), me: "b").state
        XCTAssertEqual(CallTranscribeText.status(t, me: "b", name: name), "You stopped transcription · what was transcribed is kept")
        XCTAssertEqual(CallTranscribeText.prompt, "Allow this call to be transcribed on device?")
        XCTAssertEqual(CallTranscribeText.webOnly, "Transcription runs offline in the SocialHub app. Get the app to transcribe calls.")
        XCTAssertEqual(CallTranscriptRecord.heading, "Call transcript")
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

    /// Group calls: each participant's stream is its own speaker.
    func testLinesBySpeakerStream() {
        let segments = [
            CallHeardSegment(speaker: "sam:s1", text: "Me too.", start: 2.7, end: 3.1),
            CallHeardSegment(speaker: "lena:l1", text: "Are we on?", start: 0.2, end: 1.0),
            CallHeardSegment(speaker: CallSpeaker.local.rawValue, text: "Yes,", start: 2.4, end: 2.6),
        ]
        let lines = CallTranscriptLines.lines(segments) { $0 == "local" ? "me" : String($0.split(separator: ":")[0]) }
        XCTAssertEqual(lines, [
            CallTranscriptLine(speaker: "lena", at: 0, text: "Are we on?"),
            CallTranscriptLine(speaker: "me", at: 2, text: "Yes,"),
            CallTranscriptLine(speaker: "sam", at: 2, text: "Me too."),
        ])
    }

    /// The election: Apple Intelligence first, then power, then the id; the next one takes over.
    func testElectionOrderAndHandover() {
        var t = CallTranscribe(participants: ["a", "b", "c", "d"])
        for (by, level, power) in [("a", 2, 2), ("b", 4, 0), ("c", 4, 2), ("d", 4, 2)] {
            t = t.step(.cap(by: by, level: level, power: power), me: "a").state
        }
        XCTAssertEqual(t.transcriberOrder, ["c", "d", "b", "a"])
        t = t.step(.leave("c"), me: "a").state
        XCTAssertEqual(t.transcriber, "d")
        t = t.step(.cap(by: "d", level: 0, power: 2), me: "a").state
        XCTAssertEqual(t.transcriber, "b")
        XCTAssertTrue(t.summaryOnDevice)
    }

    func testSummaryRecordAndMissingCalls() {
        XCTAssertEqual(CallSummaryRecord.clean(["  a  b ", "a b", "", String(repeating: "x", count: 1300)]).map(\.count), [3])
        XCTAssertEqual(CallSummaryRecord.clean((1...12).map { "b\($0)" }).count, 8)
        let json: JSONValue = ["call": "c1", "bullets": ["One", "Two"], "model": "offline"]
        let summary = CallSummaryRecord.received(json)
        XCTAssertEqual(summary?.bullets, ["One", "Two"])
        XCTAssertEqual(summary?.note, "Processed on device with an offline model")
        XCTAssertNil(CallSummaryRecord.received(["call": "c1", "bullets": []]))
        let line = CallTranscriptSection(startedAt: 0, seconds: 5, lines: [CallTranscriptLine(speaker: "me", at: 0, text: "Hi")])
        let other = CallTranscriptSection(startedAt: 0, seconds: 5, lines: [CallTranscriptLine(speaker: "acct:lena", at: 0, text: "Hi")])
        let messages: [(authorId: String, transcript: CallTranscriptRecord?, summary: CallSummaryRecord?)] = [
            ("acct:lena", CallTranscriptRecord(media: "audio", sections: [line], call: "c1"), nil),
            ("acct:lena", CallTranscriptRecord(media: "audio", sections: [line], call: "c2"), nil),
            ("acct:lena", nil, CallSummaryRecord(call: "c2", bullets: ["x"], model: "gemma-4-e2b")),
            ("acct:lena", CallTranscriptRecord(media: "audio", sections: [other], call: "c3"), nil),
            ("me", CallTranscriptRecord(media: "audio", sections: [other], call: "c4"), nil),
            ("acct:lena", CallTranscriptRecord(media: "audio", sections: [line]), nil),
        ]
        XCTAssertEqual(CallSummaryWriter.missing(messages), ["c1", "c4"], "with a summary, without this account, or without a call id: skipped")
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
        let summarizer = FakeCallSummarizer()
        let engine = CallEngine(core: core, media: { media }, sleep: noSleep)
        engine.transcriber = transcriber
        engine.summarizer = summarizer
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
        // This device told Lena what it can: downloaded summary model (level 3) on battery.
        let cap = try XCTUnwrap(core.signals("transcribe").first)
        XCTAssertEqual(cap["state"].string, "cap")
        XCTAssertEqual(cap["level"].int, 3)
        XCTAssertEqual(engine.current?.transcribe?.transcriber, "alice:aa")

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
        // The same device summarizes on device; the summary goes in as its own encrypted message.
        let summary = try XCTUnwrap(core.ops.last { $0.0 == "call_summary_record" }?.1)
        XCTAssertEqual(summary["call_id"].string, "call-1")
        XCTAssertEqual(summary["model"].string, "gemma-4-e2b")
        XCTAssertEqual(summary["bullets"].array?.compactMap(\.string), ["Saturday at nine", "Bikes"])
        XCTAssertEqual(summarizer.given.count, 1)
        XCTAssertTrue(summarizer.given[0].contains("Hi Lena"))
    }

    /// The elected device can't start after all: it says so (level 0), so the next one takes over.
    func testElectedDeviceThatCannotStartHandsOver() async throws {
        let core = FakeCallCore()
        let media = FakeCallMedia()
        let transcriber = FakeCallTranscriber()
        transcriber.available = false
        let engine = CallEngine(core: core, media: { media }, sleep: noSleep)
        engine.transcriber = transcriber
        await engine.start(chatId: "chat", media: .audio)
        func signal(_ kind: String, _ extra: [String: JSONValue] = [:]) -> JSONValue {
            var s: [String: JSONValue] = ["kind": .string(kind), "from": "lena:ll"]
            s.merge(extra) { $1 }
            return ["call_id": "call-1", "conversation_id": "chat", "epoch_id": "e1", "sender_id": "lena", "signal": .object(s)]
        }
        let live: JSONValue = [["id": "call-1", "conversation_id": "chat", "caller_id": "alice", "media": "audio", "state": "answered"]]
        core.poll = ["cursor": 5, "signals": [signal("answer", ["sdp": "v=0\r\na=fingerprint:sha-256 CC:DD\r\n"]),
                                               signal("transcribe", ["state": "cap", "level": 1, "power": 2])], "calls": live]
        await engine.poll()
        media.onEvent?(.connected)
        try await Task.sleep(for: .milliseconds(50))
        await engine.toggleTranscribe()
        let section = try XCTUnwrap(core.signals("transcribe").last?["section"].string)
        core.poll = ["cursor": 6, "signals": [signal("transcribe", ["state": "allow", "section": .string(section)])], "calls": live]
        await engine.poll()
        XCTAssertEqual(transcriber.started, 1)
        let handover = try XCTUnwrap(core.signals("transcribe").last)
        XCTAssertEqual(handover["state"].string, "cap")
        XCTAssertEqual(handover["level"].int, 0)
        XCTAssertEqual(engine.current?.transcribe?.status, .active, "still on: Lena's browser transcribes now")
        XCTAssertEqual(engine.current?.transcribe?.transcriber, "lena:ll")
        await engine.hangUp()
        XCTAssertNil(core.ops.first { $0.0 == "call_transcript_record" })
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
        var summaries: [CallSummaryRecord] = []
        let clock = ManualClock()
        let demo = DemoCallEngine(chat: { _ in ("Lena", "lena") }, record: { _, _ in }, sleep: clock.sleep)
        demo.recordTranscript = { _, record in transcripts.append(record) }
        demo.recordSummary = { _, record in summaries.append(record) }
        await demo.start(chatId: "chat", media: .audio)
        await clock.advance(ms: 3_000)   // rings, is answered after 2.4 s, connects after 0.6 s
        XCTAssertEqual(demo.current?.phase, .active)
        XCTAssertEqual(demo.current?.canTranscribe, true)
        await demo.toggleTranscribe()
        await clock.advance(ms: 1_200)   // the simulated person allows
        XCTAssertEqual(demo.current?.transcribe?.status, .active)
        await clock.advance(ms: 3_000)   // two lines of the script are heard
        await demo.toggleTranscribe()
        XCTAssertEqual(demo.current?.transcribe?.status, .off)
        await demo.hangUp()
        XCTAssertEqual(transcripts.first?.sections.count, 1)
        XCTAssertEqual(transcripts.first?.title, "Call transcript")
        XCTAssertEqual(transcripts.first?.call, summaries.first?.call, "the summary belongs to the call")
        XCTAssertEqual(summaries.first?.model, "gemma-4-e2b")
    }
}
