// On-device transcription rules (docs/specs/voice-transcription.md): the pinned Voz files and
// where they go, the engine per language, the sender's send rule, which transcript a bubble shows
// and when the receiver transcribes, and Voz → WhisperKit routing. Engines are mocked.
// Written but unrun on Apple (apple/README.md "Written but unrun").
import XCTest
@testable import SocialHubKit

private struct FixedSpeech: SpeechModel {
    var text: String
    var language: String?
    var fails = false
    func transcribe(audio: URL) async throws -> SpeechResult {
        if fails { throw CocoaError(.fileReadCorruptFile) }
        return SpeechResult(text: text, language: language)
    }
}

final class VozAssetsTests: XCTestCase {
    func testPinnedFilesSizesAndUrls() {
        XCTAssertEqual(VozAssets.revision, "v0.5.0")
        XCTAssertEqual(VozAssets.files.count, 18)
        XCTAssertEqual(VozAssets.totalBytes, 336_665_673)
        XCTAssertEqual(VozAssets.sizeText, "337 MB")
        XCTAssertEqual(Set(VozAssets.files.map(\.path)).count, VozAssets.files.count, "no duplicates")
        for root in ["encoder.mlmodelc/", "mel.mlmodelc/", "decoder.mlmodelc/"] {
            XCTAssertTrue(VozAssets.files.contains { $0.path == root + "weights/weight.bin" }, root)
        }
        let weights = VozAssets.files.first { $0.path == "encoder.mlmodelc/weights/weight.bin" }!
        XCTAssertEqual(VozAssets.url(weights).absoluteString,
                       "https://huggingface.co/desert-ant-labs/voz/resolve/v0.5.0/encoder.mlmodelc/weights/weight.bin")
        XCTAssertEqual(VozAssets.file(forIdentifier: VozAssets.identifier(weights)), weights)
        XCTAssertNil(VozAssets.file(forIdentifier: "other:meta.json"))
        XCTAssertNil(VozAssets.file(forIdentifier: VozAssets.downloadPrefix + "web/encoder.onnx"))
    }

    func testPlacingFinishedDownloadsCompletesTheFolder() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("voz-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent(VozAssets.folderName)
        XCTAssertFalse(VozAssets.isComplete(folder))
        XCTAssertEqual(VozAssets.progress(in: folder), 0)
        let small = VozAssets.files.first { $0.path == "meta.json" }!
        let download = root.appendingPathComponent("tmp-download")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data(count: small.bytes).write(to: download)
        XCTAssertEqual(try VozAssets.place(identifier: VozAssets.identifier(small), from: download, in: folder), small)
        XCTAssertTrue(VozAssets.isPresent(small, in: folder))
        XCTAssertEqual(VozAssets.missing(in: folder).count, VozAssets.files.count - 1)
        // A file of the wrong size (a partial copy) does not count.
        let mel = VozAssets.files.first { $0.path == "mel.mlmodelc/model.mil" }!
        try FileManager.default.createDirectory(at: VozAssets.destination(mel, in: folder).deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try Data(count: 10).write(to: VozAssets.destination(mel, in: folder))
        XCTAssertFalse(VozAssets.isPresent(mel, in: folder))
        // Unknown identifiers are ignored.
        try Data(count: 1).write(to: download)
        XCTAssertNil(try VozAssets.place(identifier: "something-else", from: download, in: folder))
        let progress = VozAssets.progress(in: folder, inFlight: 1000)
        XCTAssertEqual(progress, Double(small.bytes + 1000) / Double(VozAssets.totalBytes), accuracy: 1e-12)
    }
}

final class TranscriptionLanguageTests: XCTestCase {
    func testEngineFollowsTheDeviceLanguage() {
        XCTAssertEqual(TranscriptionLanguage.engine(preferredLanguages: ["de-DE", "en"]), .voz)
        XCTAssertEqual(TranscriptionLanguage.engine(preferredLanguages: ["en_GB"]), .voz)
        XCTAssertEqual(TranscriptionLanguage.engine(preferredLanguages: ["ja-JP", "en"]), .whisper)
        XCTAssertEqual(TranscriptionLanguage.engine(preferredLanguages: ["zh-Hans-CN"]), .whisper)
        XCTAssertEqual(TranscriptionLanguage.engine(preferredLanguages: []), .voz)
        XCTAssertEqual(TranscriptionLanguage.code("pt_BR"), "pt")
        XCTAssertEqual(TranscriptionLanguage.voz.count, 25)
    }

    func testTagsComeOnlyFromRecognisedText() {
        XCTAssertEqual(TranscriptionLanguage.tag(detected: "de"), "de")
        XCTAssertNil(TranscriptionLanguage.tag(detected: "und"))
        XCTAssertNil(TranscriptionLanguage.tag(detected: nil))
        XCTAssertTrue(TranscriptionLanguage.vozResultIsPlausible(detected: nil))
        XCTAssertTrue(TranscriptionLanguage.vozResultIsPlausible(detected: "fr"))
        XCTAssertFalse(TranscriptionLanguage.vozResultIsPlausible(detected: "ja"))
    }
}

final class SenderTranscriptRuleTests: XCTestCase {
    func testSendingWaitsAtMostTenSecondsAfterStop() {
        let stop = Date(timeIntervalSince1970: 1_000)
        XCTAssertEqual(SenderTranscriptRule.remainingWait(stoppedAt: stop, now: stop), 10)
        XCTAssertEqual(SenderTranscriptRule.remainingWait(stoppedAt: stop, now: stop.addingTimeInterval(3.5)), 6.5)
        XCTAssertEqual(SenderTranscriptRule.remainingWait(stoppedAt: stop, now: stop.addingTimeInterval(12)), 0)
    }

    func testOnlyAReadyModelTranscribesAndSilenceIsNoTranscript() {
        XCTAssertTrue(SenderTranscriptRule.shouldTranscribe(.ready))
        XCTAssertFalse(SenderTranscriptRule.shouldTranscribe(.downloading(0.4)))
        XCTAssertFalse(SenderTranscriptRule.shouldTranscribe(.unavailable("Removed")))
        XCTAssertNil(SenderTranscriptRule.transcript(text: "  \n ", language: "en"))
        XCTAssertEqual(SenderTranscriptRule.transcript(text: " Bring the drill. ", language: "en"),
                       VoiceTranscript(text: "Bring the drill.", lang: "en"))
        let long = String(repeating: "a", count: TranscriptionLogic.maxCharacters + 5)
        XCTAssertEqual(SenderTranscriptRule.transcript(text: long, language: nil)?.text.count, TranscriptionLogic.maxCharacters)
    }
}

final class TranscriptLookupTests: XCTestCase {
    private func voice(author: String, transcript: VoiceTranscript? = nil) -> Message {
        var item = ChatMedia(kind: .audio, width: 1, height: 1, duration: 4, filename: "Voice message.m4a", mime: "audio/mp4")
        item.transcript = transcript
        return Message(id: "m1", authorId: author, text: "", time: "10:00", media: [item])
    }

    func testSentTranscriptWinsThenSavedAndReceiverFallbackOnlyWhenMissing() {
        let sent = VoiceTranscript(text: "From the sender", lang: "en")
        let saved = ["m1/0": VoiceTranscript(text: "Made here")]
        XCTAssertEqual(TranscriptLookup.transcript(message: voice(author: "lena", transcript: sent), index: 0, saved: saved), sent)
        XCTAssertEqual(TranscriptLookup.transcript(message: voice(author: "lena"), index: 0, saved: saved)?.text, "Made here")
        XCTAssertNil(TranscriptLookup.transcript(message: voice(author: "lena"), index: 1, saved: saved))

        XCTAssertTrue(TranscriptLookup.needsFallback(message: voice(author: "lena"), index: 0, saved: [:]))
        XCTAssertFalse(TranscriptLookup.needsFallback(message: voice(author: "lena"), index: 0, saved: saved))
        XCTAssertFalse(TranscriptLookup.needsFallback(message: voice(author: "lena", transcript: sent), index: 0, saved: [:]))
        // Your own messages show what you sent; they are never transcribed afterwards.
        XCTAssertFalse(TranscriptLookup.needsFallback(message: voice(author: "me"), index: 0, saved: [:]))
        XCTAssertEqual(TranscriptLookup.transcript(message: voice(author: "me", transcript: sent), index: 0, saved: [:]), sent)
        // Still sending: not yet.
        var pending = voice(author: "lena")
        pending.upload = MessageUpload(phase: .uploading)
        XCTAssertFalse(TranscriptLookup.needsFallback(message: pending, index: 0, saved: [:]))
        // A rough one from the web (docs/specs/voice-transcription.md "Web") shows until this
        // device replaces it with its own.
        let rough = [TranscriptionLogic.key(message: "m1", index: 0): VoiceTranscript(text: "Rough here", rough: true)]
        XCTAssertEqual(TranscriptLookup.transcript(message: voice(author: "lena"), index: 0, saved: rough)?.isRough, true)
        XCTAssertTrue(TranscriptLookup.needsFallback(message: voice(author: "lena"), index: 0, saved: rough))
        XCTAssertFalse(TranscriptLookup.needsFallback(message: voice(author: "me"), index: 0, saved: rough))
    }
}

final class RoutedSpeechTests: XCTestCase {
    private let audio = URL(fileURLWithPath: "/dev/null")

    func testVozFirstWhisperWhenVozFailsOrHearsAnotherLanguage() async throws {
        let voz = FixedSpeech(text: "Bis Freitag", language: "de")
        let whisper = FixedSpeech(text: "金曜日まで", language: "ja")
        var result = try await RoutedSpeech(primary: voz, fallback: whisper).transcribe(audio: audio)
        XCTAssertEqual(result.text, "Bis Freitag")
        result = try await RoutedSpeech(primary: FixedSpeech(text: "x", language: nil, fails: true), fallback: whisper).transcribe(audio: audio)
        XCTAssertEqual(result.text, "金曜日まで")
        result = try await RoutedSpeech(primary: FixedSpeech(text: "nonsense", language: "ja"), fallback: whisper).transcribe(audio: audio)
        XCTAssertEqual(result.text, "金曜日まで")
        result = try await RoutedSpeech(primary: nil, fallback: whisper).transcribe(audio: audio)
        XCTAssertEqual(result.language, "ja")
        // Without a fallback, Voz's result stands.
        result = try await RoutedSpeech(primary: FixedSpeech(text: "nonsense", language: "ja"), fallback: nil).transcribe(audio: audio)
        XCTAssertEqual(result.text, "nonsense")
        do {
            _ = try await RoutedSpeech(primary: nil, fallback: nil).transcribe(audio: audio)
            XCTFail("no model")
        } catch let error as RoutedSpeech.RoutingError {
            XCTAssertEqual(error, .noModel)
        }
    }
}
