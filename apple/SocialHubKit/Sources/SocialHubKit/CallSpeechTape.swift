// Call transcription with the same model and settings as voice messages (docs/specs/
// voice-transcription.md "D. Calls", "Quality"). Calls used to stream each speaker's audio in
// 10 ms chunks into a separate live transcriber, which heard little context and was far worse than
// the voice-message transcripts of the same people. Now each speaker's stream (your microphone,
// each participant's decoded track) is kept at its own sample rate, cut into pieces of 45–90 s at
// a pause, and every piece is written as a WAV file in this device's temporary folder and handed to
// the voice messages' `SpeechModel` (Voz, with WhisperKit as fallback), which reads the file,
// resamples it itself and sees the whole piece. The file is deleted right after. Audio and text
// never leave the device.
import Foundation

/// One speaker's stream, cut into pieces at pauses. Not thread-safe: the owner serialises calls.
public struct CallSpeechTape: Sendable {
    /// A finished piece: 16-bit mono samples at `sampleRate`, `start` seconds into the call.
    public struct Piece: Equatable, Sendable {
        public var samples: [Int16]
        public var sampleRate: Int
        public var start: Double
        /// Whether anything louder than the quiet level was heard (silent pieces aren't transcribed).
        public var voiced: Bool
        public var seconds: Double { Double(samples.count) / Double(max(1, sampleRate)) }
    }

    public var minSeconds: Double
    public var maxSeconds: Double
    public var quietSeconds: Double
    public var quietLevel: Float
    /// A jump in arrival time larger than this (muted, the track stalled) starts a new piece.
    public var gapSeconds: Double

    private var samples: [Int16] = []
    private var sampleRate = 0
    private var start = 0.0
    private var quietRun = 0
    private var voiced = false
    /// The last piece was cut for length, so the next samples continue it without a gap: the next
    /// piece starts where that one ended (timed by samples, not by jittery arrival).
    private var continues = false

    public init(minSeconds: Double = 45, maxSeconds: Double = 90, quietSeconds: Double = 0.3, quietLevel: Float = 0.01, gapSeconds: Double = 0.5) {
        self.minSeconds = minSeconds; self.maxSeconds = maxSeconds; self.quietSeconds = quietSeconds
        self.quietLevel = quietLevel; self.gapSeconds = gapSeconds
    }

    /// Adds mono samples in [-1, 1] that arrived `at` seconds into the call; returns finished pieces.
    public mutating func append(_ chunk: [Float], sampleRate rate: Int, at time: Double) -> [Piece] {
        guard !chunk.isEmpty, rate > 0 else { return [] }
        var done: [Piece] = []
        let expected = start + Double(samples.count) / Double(max(1, sampleRate))
        if !samples.isEmpty || continues, rate != sampleRate || abs(time - expected) > gapSeconds {
            if let piece = cut() { done.append(piece) }
            continues = false
        }
        if samples.isEmpty {
            if !continues { sampleRate = rate; start = time }
            quietRun = 0; voiced = false
        }
        continues = false
        var sum: Float = 0
        samples.reserveCapacity(samples.count + chunk.count)
        for value in chunk {
            let clipped = max(-1, min(1, value))
            sum += clipped * clipped
            samples.append(Int16((clipped * 32_767).rounded()))
        }
        let loud = (sum / Float(chunk.count)).squareRoot() >= quietLevel
        voiced = voiced || loud
        quietRun = loud ? 0 : quietRun + chunk.count
        let seconds = Double(samples.count) / Double(rate)
        if seconds >= maxSeconds || (seconds >= minSeconds && Double(quietRun) >= quietSeconds * Double(rate)), let piece = cut() {
            done.append(piece)
            continues = true
        }
        return done
    }

    /// The rest, when the stream ends.
    public mutating func finish() -> Piece? { continues = false; return cut() }

    private mutating func cut() -> Piece? {
        guard !samples.isEmpty else { return nil }
        let piece = Piece(samples: samples, sampleRate: sampleRate, start: start, voiced: voiced)
        start += piece.seconds
        samples = []
        quietRun = 0
        voiced = false
        return piece
    }
}

/// A 16-bit PCM mono WAV file (what the voice-message models read from a file).
public enum CallWAV {
    public static func data(_ samples: [Int16], sampleRate: Int) -> Data {
        var data = Data(capacity: 44 + samples.count * 2)
        func put<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        data.append(contentsOf: Array("RIFF".utf8)); put(UInt32(36 + samples.count * 2))
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8)); put(UInt32(16)); put(UInt16(1)); put(UInt16(1))
        put(UInt32(sampleRate)); put(UInt32(sampleRate * 2)); put(UInt16(2)); put(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); put(UInt32(samples.count * 2))
        samples.withUnsafeBufferPointer { buffer in
            for sample in buffer { put(sample) }
        }
        return data
    }
}

/// Transcribes finished pieces one at a time with the voice messages' model and keeps the words,
/// timed from the start of the call and attributed to their stream.
public actor CallPieceTranscriber {
    private let speech: SpeechModel
    private let folder: URL
    private var heard: [CallHeardSegment] = []
    private var queue: Task<Void, Never>?
    public private(set) var failed = false

    public init(speech: SpeechModel, folder: URL = FileManager.default.temporaryDirectory.appendingPathComponent("call-pieces", isDirectory: true)) {
        self.speech = speech
        self.folder = folder
    }

    /// Queues a piece of `speaker`'s stream.
    public func add(_ piece: CallSpeechTape.Piece, speaker: String) {
        guard piece.voiced, piece.seconds >= 0.3 else { return }
        let previous = queue
        queue = Task {
            await previous?.value
            await self.transcribe(piece, speaker: speaker)
        }
    }

    private func transcribe(_ piece: CallSpeechTape.Piece, speaker: String) async {
        let url = folder.appendingPathComponent("\(UUID().uuidString).wav")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            #if os(iOS) || os(watchOS)
            try CallWAV.data(piece.samples, sampleRate: piece.sampleRate).write(to: url, options: [.atomic, .completeFileProtection])
            #else
            try CallWAV.data(piece.samples, sampleRate: piece.sampleRate).write(to: url, options: .atomic)
            #endif
            defer { try? FileManager.default.removeItem(at: url) }
            let result = try await speech.transcribe(audio: url)
            heard += Self.segments(result, speaker: speaker, offset: piece.start, seconds: piece.seconds)
        } catch {
            try? FileManager.default.removeItem(at: url)
            failed = true
        }
    }

    /// The words of a piece's result, moved to call time; the whole text as one segment when the
    /// model gave no word times.
    public static func segments(_ result: SpeechResult, speaker: String, offset: Double, seconds: Double) -> [CallHeardSegment] {
        if !result.words.isEmpty {
            return result.words.compactMap { word in
                let text = word.text.trimmingCharacters(in: .whitespacesAndNewlines)
                return text.isEmpty ? nil : CallHeardSegment(speaker: speaker, text: text, start: offset + word.start, end: offset + word.end)
            }
        }
        let text = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? [] : [CallHeardSegment(speaker: speaker, text: text, start: offset, end: offset + seconds)]
    }

    /// Waits for every queued piece; what was heard, in no particular order.
    public func finish() async -> [CallHeardSegment] {
        await queue?.value
        queue = nil
        let all = heard
        heard = []
        return all
    }
}
