import XCTest
@testable import SocialHubKit

/// Call transcription quality: a call's audio reaches the voice messages' model as whole pieces at
/// the stream's own rate, losslessly, so a call and a voice message of the same audio give the same
/// transcript. The fixture is generated here (tone "words" with pauses), never a recording.
final class CallSpeechTapeTests: XCTestCase {
    /// 48 kHz fixture: words are 0.4 s tones (frequency names the word), 0.35 s apart, with a 1.2 s
    /// pause after every eighth word. Returns the samples and the words with their times.
    static func fixture(words count: Int, rate: Int = 48_000) -> (samples: [Float], words: [SpokenWord]) {
        var samples: [Float] = []
        var words: [SpokenWord] = []
        for index in 0..<count {
            let start = Double(samples.count) / Double(rate)
            let frequency = 300 + Double(index % 10) * 50
            for n in 0..<Int(0.4 * Double(rate)) { samples.append(Float(0.3 * sin(2 * .pi * frequency * Double(n) / Double(rate)))) }
            words.append(SpokenWord(text: "w\(index % 10)", start: start, end: start + 0.4))
            samples += [Float](repeating: 0, count: Int((index % 8 == 7 ? 1.2 : 0.35) * Double(rate)))
        }
        return (samples, words)
    }

    /// Feeds 10 ms chunks the way WebRTC delivers them, with arrival times jittering by up to 20 ms.
    static func feed(_ samples: [Float], rate: Int = 48_000, into tape: inout CallSpeechTape, from start: Double = 0) -> [CallSpeechTape.Piece] {
        var pieces: [CallSpeechTape.Piece] = []
        let chunk = rate / 100
        var index = 0
        var jitter = SystemRandomNumberGenerator()
        while index < samples.count {
            let end = min(samples.count, index + chunk)
            let at = start + Double(index) / Double(rate) + Double.random(in: -0.02...0.02, using: &jitter)
            pieces += tape.append(Array(samples[index..<end]), sampleRate: rate, at: max(0, at))
            index = end
        }
        if let last = tape.finish() { pieces.append(last) }
        return pieces
    }

    func testPiecesAreLosslessCutAtPausesAndTimedBySamples() {
        let (samples, _) = Self.fixture(words: 240)  // about 2 min 40 s
        var tape = CallSpeechTape()
        let pieces = Self.feed(samples, into: &tape)
        XCTAssertGreaterThanOrEqual(pieces.count, 2)
        // Nothing lost or changed beyond 16-bit rounding, in order.
        let joined = pieces.flatMap(\.samples)
        XCTAssertEqual(joined.count, samples.count)
        XCTAssertEqual(joined, samples.map { Int16((max(-1, min(1, $0)) * 32_767).rounded()) })
        // The first piece starts when its first chunk arrived (up to 20 ms of jitter after 0);
        // every later piece starts exactly where the previous one ended.
        var position = pieces.first?.start ?? 0
        XCTAssertLessThanOrEqual(position, 0.0201)
        for (index, piece) in pieces.enumerated() {
            XCTAssertEqual(piece.sampleRate, 48_000)
            XCTAssertEqual(piece.start, position, accuracy: 0.0001, "piece \(index) is timed by samples, not by jittery arrival")
            position += piece.seconds
            if index < pieces.count - 1 {
                XCTAssertGreaterThanOrEqual(piece.seconds, 45)
                XCTAssertLessThanOrEqual(piece.seconds, 90)
                // Cut in a pause: the last 0.3 s are silent, so no word is split.
                XCTAssertTrue(piece.samples.suffix(14_400).allSatisfy { $0 == 0 })
            }
        }
    }

    func testAGapOrANewRateStartsANewPiece() {
        var tape = CallSpeechTape()
        let tone = (0..<480).map { Float(0.2 * sin(Double($0) / 5)) }
        var pieces: [CallSpeechTape.Piece] = []
        for i in 0..<100 { pieces += tape.append(tone, sampleRate: 48_000, at: Double(i) * 0.01) }
        // Muted for two seconds: nothing arrives, then audio again.
        for i in 0..<50 { pieces += tape.append(tone, sampleRate: 48_000, at: 3 + Double(i) * 0.01) }
        XCTAssertEqual(pieces.count, 1)
        XCTAssertEqual(pieces[0].start, 0)
        XCTAssertEqual(pieces[0].seconds, 1, accuracy: 0.0001)
        // The route changed: 16 kHz from now on.
        pieces += tape.append([Float](repeating: 0.1, count: 160), sampleRate: 16_000, at: 3.5)
        XCTAssertEqual(pieces.count, 2)
        XCTAssertEqual(pieces[1].start, 3, accuracy: 0.0001)
        XCTAssertEqual(pieces[1].sampleRate, 48_000)
        let last = tape.finish()
        XCTAssertEqual(last?.sampleRate, 16_000)
        XCTAssertEqual(last?.start ?? 0, 3.5, accuracy: 0.0001)
    }

    func testWAVHeader() {
        let data = CallWAV.data([0, 1, -1, 32_767], sampleRate: 48_000)
        XCTAssertEqual(data.count, 44 + 8)
        XCTAssertEqual(String(decoding: data.prefix(4), as: UTF8.self), "RIFF")
        XCTAssertEqual(ToneModel.read(data).rate, 48_000)
        XCTAssertEqual(ToneModel.read(data).samples, [0, 1, -1, 32_767])
    }

    /// The quality comparison: the same fixture as a voice message (one file) and as a call (10 ms
    /// chunks through the tape, pieces through `CallPieceTranscriber`) gives the same words at the
    /// same times from the same model.
    func testCallAndVoiceMessageOfTheSameAudioGiveTheSameTranscript() async throws {
        let (samples, expected) = Self.fixture(words: 200)
        let model = ToneModel()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("call-tape-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let file = folder.appendingPathComponent("voice-message.wav")
        try CallWAV.data(samples.map { Int16(($0 * 32_767).rounded()) }, sampleRate: 48_000).write(to: file)
        let voiceMessage = try await model.transcribe(audio: file).words

        var tape = CallSpeechTape()
        let transcriber = CallPieceTranscriber(speech: model, folder: folder)
        for piece in Self.feed(samples, into: &tape) { await transcriber.add(piece, speaker: "lena") }
        let call = await transcriber.finish().sorted { $0.start < $1.start }

        XCTAssertEqual(voiceMessage.map(\.text), expected.map(\.text))
        XCTAssertEqual(call.map(\.text), voiceMessage.map(\.text))
        XCTAssertTrue(call.allSatisfy { $0.speaker == "lena" })
        // The stream starts when its first chunk arrived (up to 20 ms of jitter); from there on every
        // word is timed by samples, so all words share that one offset (no drift across pieces).
        let offset = (call.first?.start ?? 0) - (voiceMessage.first?.start ?? 0)
        XCTAssertLessThanOrEqual(abs(offset), 0.021)
        for (heard, word) in zip(call, voiceMessage) {
            XCTAssertEqual(heard.start - offset, word.start, accuracy: 0.001)
            XCTAssertEqual(heard.end - offset, word.end, accuracy: 0.001)
        }
        // Every piece file was deleted after transcribing.
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), ["voice-message.wav"])
    }
}

/// A stand-in speech model that reads the WAV file like the real ones and "hears" each tone as a
/// word named by its frequency, with start and end times.
struct ToneModel: SpeechModel {
    static func read(_ data: Data) -> (rate: Int, samples: [Int16]) {
        let bytes = [UInt8](data)
        let rate = Int(bytes[24]) | Int(bytes[25]) << 8 | Int(bytes[26]) << 16 | Int(bytes[27]) << 24
        let samples = stride(from: 44, to: bytes.count - 1, by: 2).map { Int16(bitPattern: UInt16(bytes[$0]) | UInt16(bytes[$0 + 1]) << 8) }
        return (rate, samples)
    }
    func transcribe(audio: URL) async throws -> SpeechResult {
        let (rate, samples) = Self.read(try Data(contentsOf: audio))
        var words: [SpokenWord] = []
        var index = 0
        while index < samples.count {
            guard samples[index] != 0 else { index += 1; continue }
            var end = index
            var silent = 0
            var crossings = 0
            while end < samples.count, silent < rate / 100 {
                silent = samples[end] == 0 ? silent + 1 : 0
                if end > index, (samples[end - 1] < 0) != (samples[end] < 0) { crossings += 1 }
                end += 1
            }
            let last = end - silent
            let seconds = Double(last - index) / Double(rate)
            let frequency = Double(crossings) / 2 / seconds
            let name = Int(((frequency - 300) / 50).rounded())
            words.append(SpokenWord(text: "w\(name)", start: Double(index) / Double(rate), end: Double(last) / Double(rate)))
            index = end
        }
        return SpeechResult(text: words.map(\.text).joined(separator: " "), language: "en", words: words)
    }
}
