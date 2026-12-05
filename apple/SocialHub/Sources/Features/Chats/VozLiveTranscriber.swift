// Live on-device transcription for calls (docs/specs/voice-transcription.md "D. Calls"): a
// reusable wrapper around Voz's live mode, with no UI and no consent handling (the calls work owns
// both). Feed it audio buffers from the call's tap (any format; mono is mixed down here) and read
// incremental segments with timestamps; `stop()` returns the final segments. Everything runs on
// this device: no audio and no text leaves it.
//
//   let live = try await VozLiveTranscriber.start()          // throws when no Voz model is here
//   Task { for await update in live.updates { show(update.committed, update.tentative) } }
//   live.append(buffer)                                      // from the audio tap, any thread
//   let segments = await live.stop()                         // everything, committed
//
// Voz re-transcribes the last ≤ 15 s about once a second and commits words once passes agree
// (`Voz.LiveConfiguration`). Voz covers 25 languages and detects none (TranscriptionLanguage).
import AVFoundation
import Foundation
import SocialHubKit
import Voz

final class VozLiveTranscriber: @unchecked Sendable {
    /// A word or phrase with its time in seconds since `start()`.
    struct Segment: Equatable, Sendable {
        var text: String
        var start: TimeInterval
        var end: TimeInterval
    }
    struct Update: Equatable, Sendable {
        /// Final: these never change in later updates.
        var committed: [Segment]
        /// The last seconds, which the next pass may still revise.
        var tentative: [Segment]
        var isFinal: Bool
        var text: String { (committed + tentative).map(\.text).joined(separator: " ") }
    }

    enum LiveError: LocalizedError {
        case noModel
        var errorDescription: String? { "The transcription model isn’t on this device yet." }
    }

    let updates: AsyncStream<Update>
    private let session: LiveTranscriber
    private let continuation: AsyncStream<Update>.Continuation
    private let lock = NSLock()
    private var last: Update?
    private var forwarding: Task<Void, Never>?
    /// Appends stay in order: one serial chain of tasks.
    private var tail: Task<Void, Never>?

    private init(session: LiveTranscriber) {
        self.session = session
        (updates, continuation) = AsyncStream.makeStream()
        forwarding = Task { [weak self] in
            for await update in session.updates {
                let mapped = Update(committed: update.committedWords.map(Self.segment),
                                    tentative: update.tentativeWords.map(Self.segment), isFinal: update.isFinal)
                self?.lock.withLock { self?.last = mapped }
                self?.continuation.yield(mapped)
                if update.isFinal { break }
            }
            self?.continuation.finish()
        }
    }

    private static func segment(_ word: Word) -> Segment { Segment(text: word.text, start: word.start, end: word.end) }

    /// Starts a session on the loaded Voz model (`SpeechModelStore.shared.vozFolder`).
    @MainActor
    static func start(vocabulary: [String] = []) async throws -> VozLiveTranscriber {
        guard let folder = SpeechModelStore.shared.vozFolder else { throw LiveError.noModel }
        let voz = try await VozEngine.shared.load(folder)
        var configuration = Voz.LiveConfiguration()
        configuration.vocabulary = vocabulary
        return VozLiveTranscriber(session: voz.liveTranscriber(configuration: configuration))
    }

    /// Mono Float samples at any rate.
    func append(samples: [Float], sampleRate: Double) {
        guard !samples.isEmpty else { return }
        lock.withLock {
            let previous = tail
            tail = Task { [session] in
                await previous?.value
                await session.append(samples, sampleRate: sampleRate)
            }
        }
    }

    /// A tap buffer in any PCM format: channels are averaged to mono.
    func append(_ buffer: AVAudioPCMBuffer) {
        append(samples: Self.mono(buffer), sampleRate: buffer.format.sampleRate)
    }

    static func mono(_ buffer: AVAudioPCMBuffer) -> [Float] {
        let frames = Int(buffer.frameLength), channels = Int(buffer.format.channelCount)
        guard frames > 0, channels > 0 else { return [] }
        var out = [Float](repeating: 0, count: frames)
        if let data = buffer.floatChannelData {
            for channel in 0..<channels {
                for i in 0..<frames { out[i] += data[channel][i] }
            }
        } else if let data = buffer.int16ChannelData {
            for channel in 0..<channels {
                for i in 0..<frames { out[i] += Float(data[channel][i]) / 32_768 }
            }
        } else {
            return []
        }
        if channels > 1 { for i in 0..<frames { out[i] /= Float(channels) } }
        return out
    }

    /// No more audio: a last pass commits everything; returns the final segments.
    func stop() async -> [Segment] {
        let pending = lock.withLock { tail }
        await pending?.value
        await session.finish()
        await forwarding?.value
        return lock.withLock { last.map { $0.committed + $0.tentative } ?? [] }
    }
}
