// Voice messages, files and receiver-side transcripts (docs/specs/chat-files.md). The speech
// model is mocked: no network request may happen while transcribing. Web counterparts:
// frontend/tests/flows/chat-files.spec.ts, frontend/tests/real/chat-files.spec.ts
import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import SocialHubKit

/// Counts every request made through the URL loading system during a test.
final class NetworkCounter: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var count = 0
    override class func canInit(with request: URLRequest) -> Bool { count += 1; return false }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
}

struct MockSpeech: SpeechModel {
    var text = "  Bring the drill on Friday, please.  "
    func transcribe(audio: URL) async throws -> SpeechResult {
        // An on-device model reads the file and nothing else.
        _ = try Data(contentsOf: audio)
        return SpeechResult(text: text, language: "en")
    }
}

final class ChatFilesLogicTests: XCTestCase {
    func testSpokenProgressKeepsFinishedWordsAcrossGapsAndSeeks() {
        let words = [
            SpokenWord(text: "First", start: 0, end: 1),
            SpokenWord(text: "second", start: 2, end: 3),
        ]
        XCTAssertEqual(SpokenWord.completedCount(words, at: 0.9), 0)
        XCTAssertEqual(SpokenWord.completedCount(words, at: 1.5), 1)
        XCTAssertEqual(SpokenWord.completedCount(words, at: 2.5), 1)
        XCTAssertEqual(SpokenWord.completedCount(words, at: 3), 2)
        XCTAssertEqual(SpokenWord.completedCount(words, at: 0), 0)
    }

    func testEstimatedSpeechAdvancesByWholeWordsThroughTheEnd() {
        let ends = SpokenWord.wordEnds(in: "🌻  bring tea.")
        XCTAssertEqual(ends, [1, 8, 13])
        XCTAssertEqual(SpokenWord.estimatedOffset(ends, at: 0, duration: 3), 0)
        XCTAssertEqual(SpokenWord.estimatedOffset(ends, at: 1, duration: 3), 1)
        XCTAssertEqual(SpokenWord.estimatedOffset(ends, at: 2.5, duration: 3), 8)
        XCTAssertEqual(SpokenWord.estimatedOffset(ends, at: .infinity, duration: 3), 13)
    }
    func testSpokenWordRangesPreserveSpacingAndRejectDifferentText() {
        let words = [
            SpokenWord(text: "First", start: 0, end: 1),
            SpokenWord(text: " second.", start: 2, end: 3),
        ]
        let text = "First\nsecond."
        XCTAssertEqual(SpokenWord.alignedRanges(in: text, words: words)?.map { String(text[$0]) }, ["First", "second."])
        XCTAssertNil(SpokenWord.alignedRanges(in: "Wrong second.", words: words))
    }

    func testLimitsNamesRisksAndIcons() throws {
        XCTAssertEqual(ChatFilesLogic.format(18), "18 B")
        XCTAssertEqual(ChatFilesLogic.format(4_404_019), "4.2 MB")
        XCTAssertEqual(ChatFilesLogic.format(100 * 1024 * 1024), "100 MB")
        XCTAssertThrowsError(try ChatFilesLogic.check(name: "huge.zip", bytes: ChatFilesLogic.maxBytes + 1)) {
            XCTAssertEqual(($0 as? LocalizedError)?.errorDescription, "“huge.zip” is 100 MB. Files can be up to 100 MB.")
        }
        XCTAssertNoThrow(try ChatFilesLogic.check(name: "ok.zip", bytes: ChatFilesLogic.maxBytes))
        XCTAssertEqual(ChatFilesLogic.risk("setup.sh"), .app)
        XCTAssertEqual(ChatFilesLogic.risk("tools.ZIP"), .archive)
        XCTAssertNil(ChatFilesLogic.risk("Plan.pdf"))
        XCTAssertTrue(ChatFilesLogic.warning("tools.zip").contains("is an archive"))
        XCTAssertEqual(ChatFilesLogic.icon("Plan.pdf"), .pdf)
        XCTAssertEqual(ChatFilesLogic.icon("budget.xlsx"), .sheet)
        XCTAssertEqual(ChatFilesLogic.icon("run.exe"), .code)
        XCTAssertEqual(ChatFilesLogic.cleanName("a/b:c?.txt"), "abc.txt")
        XCTAssertEqual(ChatFilesLogic.mime("x.pdf"), "application/pdf")
    }

    func testWaveformIsScaledPeaks() {
        let samples: [Float] = (0..<6400).map { i in Float(sin(Double(i) / 30)) * Float(i % 1600) / 1600 }
        let bars = ChatFilesLogic.waveform(samples)
        XCTAssertEqual(bars.count, 64)
        XCTAssertEqual(bars.max(), 255)
        XCTAssertTrue(bars.allSatisfy { (0...255).contains($0) })
        XCTAssertEqual(ChatFilesLogic.waveform([]), Array(repeating: 0, count: 64))
    }

    func testSummariesAndViewerList() {
        let voice = ChatMedia(kind: .audio, width: 1, height: 1, duration: 12)
        var file = ChatMedia(kind: .file, width: 1, height: 1, filename: "Plan.pdf", mime: "application/pdf")
        file.size = 1200
        XCTAssertEqual(ChatMediaLogic.summary([voice]), "Voice message · 0:12")
        XCTAssertEqual(ChatMediaLogic.summary([file]), "📎 Plan.pdf")
        XCTAssertEqual(ChatMediaLogic.summary([file, file]), "2 files")
        let photo = ChatMedia(kind: .image, width: 3, height: 4)
        let message = Message(id: "m", authorId: "p2", text: "", time: "", media: [photo, voice, file])
        let chat = Conversation(id: "c", personIds: ["p2"], title: "Lena", unread: 0, messages: [message])
        XCTAssertEqual(ChatMediaLogic.list(chat).map(\.index), [0])
        XCTAssertEqual(ChatFilesLogic.entries(message).map(\.index), [1, 2])
        XCTAssertTrue(ChatFilesLogic.isPdf(file))
    }
}

@MainActor
final class TranscriptionTests: XCTestCase {
    func testReceiverTranscribesOnDeviceAndSavesEncryptedWithoutAnyNetworkRequest() async throws {
        let audio = FileManager.default.temporaryDirectory.appendingPathComponent("voice-\(UUID().uuidString).m4a")
        try Data(repeating: 7, count: 4096).write(to: audio)
        URLProtocol.registerClass(NetworkCounter.self)
        defer { URLProtocol.unregisterClass(NetworkCounter.self) }
        NetworkCounter.count = 0
        let received = Message(id: "m1", authorId: "acct:p2", text: "", time: "",
                               media: [ChatMedia(kind: .audio, width: 1, height: 1, duration: 3)])
        var saved: [(String, String?)] = []
        let text = try await TranscriptionLogic.run(message: received, audio: audio, model: MockSpeech()) { saved.append(($0, $1)) }
        XCTAssertEqual(text, "Bring the drill on Friday, please.")
        XCTAssertEqual(saved.first?.0, text)
        XCTAssertEqual(saved.first?.1, "en")
        XCTAssertEqual(NetworkCounter.count, 0, "transcription must not touch the network")

        // Your own voice messages are not transcribed (the sender never transcribes).
        let mine = Message(id: "m2", authorId: "me", text: "", time: "", media: received.media)
        do {
            _ = try await TranscriptionLogic.run(message: mine, audio: audio, model: MockSpeech()) { _, _ in XCTFail("saved") }
            XCTFail("transcribed own message")
        } catch let error as TranscriptionLogic.TranscriptError {
            XCTAssertEqual(error, .notReceived)
        }
        do {
            _ = try await TranscriptionLogic.run(message: received, audio: audio, model: MockSpeech(text: "  ")) { _, _ in }
            XCTFail("empty transcript saved")
        } catch let error as TranscriptionLogic.TranscriptError {
            XCTAssertEqual(error, .empty)
        }
    }
}

// The transcript goes through the core (an end-to-end encrypted owner record; the server test
// `chat_files.rs` checks it is unreadable there) and comes back for the chat.
extension LiveSessionTests {
    func testTranscriptsAreSavedThroughTheCoreAndListedPerChat() async throws {
        let session = makeSession(profile: "ari")
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        try await session.saveTranscript("c1", message: "m1", index: 0, text: "Bring the drill", language: "en")
        let save = try XCTUnwrap(bridge.args(of: "chat_transcript_save"))
        XCTAssertEqual(save["id"], "c1")
        XCTAssertEqual(save["text"], "Bring the drill")
        let listed = try await session.transcripts("c1")
        XCTAssertEqual(listed, ["m1/0": "Bring the drill"])
        // A rough one saved by the web keeps its mark and language.
        bridge.transcripts["m2/0"] = ["text": "Bring the dril", "language": "en", "rough": true]
        let saved = try await session.savedTranscripts("c1")
        XCTAssertEqual(saved["m2/0"], VoiceTranscript(text: "Bring the dril", lang: "en", rough: true))
        XCTAssertEqual(saved["m1/0"]?.isRough, false)
    }

    func testVoiceAndFilesUploadAsChatFilesInChunksThenOneMessage() async throws {
        let session = makeSession(profile: "ari")
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        let voice = ChatFileUpload(kind: .audio, data: Data(repeating: 1, count: 5000), filename: "Voice message.m4a", mime: "audio/mp4",
                                   duration: 3.4, waveform: Array(repeating: 100, count: 64))
        var pdf = ChatFileUpload(kind: .file, data: Data("%PDF-1.4".utf8), filename: "Plan.pdf", mime: "application/pdf")
        pdf.pages = 2
        pdf.thumbnail = Data([0xff, 0xd8, 0xff, 0xd9])
        pdf.summary = ["The workshop starts at ten."]
        var progress: [(Int, Int)] = []
        _ = try await session.sendMedia("c1", text: "", items: [], files: PostDraftStore.temporary().files,
                                        attachments: [voice, pdf]) { progress.append(($0, $1)) }
        let begins = bridge.calls.filter { $0.op == "media_begin" }
        XCTAssertEqual(begins.count, 2)
        for call in begins { XCTAssertEqual(call.args["file"], true); XCTAssertEqual(call.args["chat"], "c1") }
        let media = try XCTUnwrap(bridge.args(of: "chat_send_media")?["media"].array)
        XCTAssertEqual(media.map { $0["kind"].string }, ["audio", "file"])
        XCTAssertEqual(media[0]["waveform"].array?.count, 64)
        XCTAssertEqual(media[1]["filename"], "Plan.pdf")
        XCTAssertEqual(media[1]["pages"].int, 2)
        XCTAssertEqual(media[1]["summary"].array?.compactMap(\.text), pdf.summary)
        XCTAssertTrue(begins.allSatisfy { $0.args["summary"] == .null })
        XCTAssertNotNil(bridge.args(of: "media_preview"))
        XCTAssertFalse(progress.isEmpty)
        // Guests can't send voice messages or files.
        let guest = makeSession(profile: "bo")
        do {
            _ = try await guest.sendMedia("c1", text: "", items: [], files: PostDraftStore.temporary().files, attachments: [voice]) { _, _ in }
            XCTFail("guest sent a voice message")
        } catch {}
    }

    /// The chat list shows a voice message's transcript (docs/specs/voice-transcription.md
    /// "Previews"; web group-chats.spec, core `voice_preview` say the same).
    func testVoicePreviewShowsTheTranscriptElseTheLength() {
        XCTAssertEqual(ChatMediaLogic.voicePreview(duration: 7.4, transcript: nil), "Voice message · 0:07")
        XCTAssertEqual(ChatMediaLogic.voicePreview(duration: 7.4, transcript: "  \n "), "Voice message · 0:07")
        XCTAssertEqual(ChatMediaLogic.voicePreview(duration: 72.6, transcript: " Hey, are we\n still meeting? "),
                       "🎤 1:13 · Hey, are we still meeting?")

        var sent = ChatMedia(kind: .audio, width: 1, height: 1, duration: 7)
        sent.transcript = VoiceTranscript(text: "Hey, are we still meeting at the workshop?", lang: "en")
        let bare = ChatMedia(kind: .audio, width: 1, height: 1, duration: 12)
        // The sender's transcript wins over this account's saved fallback.
        XCTAssertEqual(ChatMediaLogic.summary([sent], transcript: "other"), "🎤 0:07 · Hey, are we still meeting at the workshop?")
        XCTAssertEqual(ChatMediaLogic.summary([bare], transcript: "Bring the lamp"), "🎤 0:12 · Bring the lamp")

        // The list row: received and sent voice messages alike; the fallback once it exists.
        let received = Message(id: "v1", authorId: "p2", text: "", time: "10:41", media: [bare])
        var chat = Conversation(id: "c", personIds: ["p2"], title: "Lena", unread: 1, messages: [received])
        XCTAssertEqual(ChatList.lastVoiceIndex(chat), 0)
        XCTAssertEqual(ChatList.preview(chat), "🎤 Voice message · 0:12")
        XCTAssertEqual(ChatList.preview(chat, transcript: { message, index in
            message.id == "v1" && index == 0 ? "Bring the lamp" : nil }), "🎤 0:12 · Bring the lamp")
        chat.messages = [Message(id: "v2", authorId: "me", text: "", time: "10:42", media: [sent])]
        XCTAssertEqual(ChatList.preview(chat), "🎤 0:07 · Hey, are we still meeting at the workshop?")
        // A caption or a text message is shown as it is.
        chat.messages = [Message(id: "t", authorId: "p2", text: "See you", time: "10:43")]
        XCTAssertNil(ChatList.lastVoiceIndex(chat))
        XCTAssertEqual(ChatList.preview(chat, transcript: { _, _ in "never" }), "See you")
    }

    func testDocumentLimitAndPublicFormatPolicy() throws {
        let max = ChatFilesLogic.maxDocumentBytes
        XCTAssertNoThrow(try ChatFilesLogic.check(name: "plan.pdf", bytes: max))
        XCTAssertThrowsError(try ChatFilesLogic.check(name: "plan.pdf", bytes: max + 1))
        XCTAssertNoThrow(try ChatFilesLogic.check(name: "backup.zip", bytes: max + 1))
        XCTAssertTrue(PostDocument(filename: "schedule.xlsx", size: 12, mime: "").allowsPublic)
        XCTAssertFalse(PostDocument(filename: "schedule.xlsm", size: 12, mime: "").allowsPublic)
    }

}

extension LiveSessionTests {
    func testCreatingSpaceRequestsAnAtomicSaveForTheSignedInAccount() async throws {
        let session = makeSession(profile: "ari")
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        let space = try await session.writeSpace(["id": "client-retry-id", "title": "Workshop",
                                                 "address": "19 Workshop Lane", "interests": ["repair"]])
        XCTAssertTrue(space.saved)
        let create = try XCTUnwrap(bridge.args(of: "space_create"))
        XCTAssertEqual(create["id"], "client-retry-id")
        XCTAssertEqual(create["save_to_account"], true)
        XCTAssertEqual(create["interests"].array?.compactMap(\.text), ["repair"])
        XCTAssertNil(bridge.args(of: "space_save"))
    }
}
