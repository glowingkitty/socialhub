// Records a voice message on this device (docs/specs/chat-files.md): AAC into a CAF file in the
// drafts folder (AVAudioRecorder), a live level for the recording strip and the pill, pause and
// resume, and on Stop an `.m4a` with the duration and the 64-bar waveform computed here from the
// decoded samples (ChatFilesLogic.waveform), so only the bars travel in the encrypted message,
// never the audio in the clear. CAF stays readable when the app is closed mid-recording, so the
// recorded part comes back as a draft ("Recording while you move around"). With the `audio`
// background mode the recording continues while the app is in the background (iOS shows its red
// recording indicator).
//
// Web counterpart: frontend/src/lib/chat-files.ts (startVoice, prepareVoice, analyseVoice)
import AVFoundation
import Foundation
import SocialHubKit

/// Something that records a voice message for `VoiceSession`: the microphone, or (UI tests, the
/// simulator has no microphone to drive) a synthetic recording.
@MainActor
protocol VoiceSource: AnyObject {
    func start() async throws
    func level() -> Double
    var elapsed: TimeInterval { get }
    var isPaused: Bool { get }
    func pause()
    func resume() async throws
    func playback() async throws -> ChatFileUpload
    /// Ends the recording; the file stays as the chat's draft until it is sent or deleted.
    func stop() async throws -> ChatFileUpload
    func cancel()
}

@MainActor
final class VoiceRecorder: VoiceSource {
    enum RecorderError: LocalizedError {
        case denied, failed, microphoneGone
        var errorDescription: String? {
            switch self {
            case .denied: return L10n.Voice.micNeededApp
            case .failed: return L10n.Voice.startFailed
            case .microphoneGone: return L10n.Voice.micGone
            }
        }
    }

    /// The recorder lives on the audio queue (AudioSessionGate): creating, preparing, starting,
    /// pausing and stopping it there keeps the hardware start off the main thread (a mic tap
    /// showed a 588 ms hang, Marco 7 Dec 2026). Meters and time are read here, as before.
    private var handle: RecorderHandle?
    private var paused = false
    private var completedDuration: TimeInterval = 0
    private var segment = 0
    let url: URL

    init(url: URL) { self.url = url }

    private static let settings: [String: Any] = [AVFormatIDKey: Int(kAudioFormatMPEG4AAC), AVSampleRateKey: 44_100.0,
                                                  AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 48_000]

    func start() async throws {
        #if os(iOS)
        switch await AudioSessionGate.recordAccess() {
        case .granted: break
        case .denied: throw RecorderError.denied
        case .undetermined: guard await AVAudioApplication.requestRecordPermission() else { throw RecorderError.denied }
        }
        #else
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw RecorderError.denied }
        #endif
        try Task.checkCancellation()
        handle = try await AudioSessionGate.startRecorder(url: url, settings: Self.settings)
        paused = false
    }

    func level() -> Double {
        guard let recorder = handle?.recorder, !paused, recorder.isRecording else { return 0 }
        recorder.updateMeters()
        return max(0, min(1, (Double(recorder.averagePower(forChannel: 0)) + 50) / 50))
    }
    var elapsed: TimeInterval { completedDuration + (handle?.recorder.currentTime ?? 0) }
    var isPaused: Bool { paused }

    func pause() {
        guard let handle else { return }
        completedDuration = elapsed
        self.handle = nil
        paused = true
        // Closing the CAF makes it playable even on devices that finalize the AAC packet table
        // only on stop. Resume opens a fresh segment and Send joins their samples in order.
        AudioSessionGate.recorder(handle) { $0.stop() }
        AudioSessionGate.release()
    }

    func resume() async throws {
        guard paused else { return }
        let next = segment + 1
        let nextURL = Self.segmentsFolder(url).appendingPathComponent("\(next).caf")
        do {
            let recorder = try await AudioSessionGate.startRecorder(url: nextURL, settings: Self.settings)
            if Task.isCancelled {
                AudioSessionGate.recorder(recorder) { $0.stop(); $0.deleteRecording() }
                AudioSessionGate.release()
                throw CancellationError()
            }
            handle = recorder
            segment = next
            paused = false
        } catch {
            try? FileManager.default.removeItem(at: nextURL)
            throw error
        }
    }

    func playback() async throws -> ChatFileUpload {
        // Wait for the pause operation to close the last segment before opening it.
        try await AudioSessionGate.run {}
        let url = self.url, duration = elapsed
        return try await Task.detached { try VoiceRecorder.prepare(url, fallback: duration) }.value
    }

    func stop() async throws -> ChatFileUpload {
        if handle != nil { pause() }
        return try await playback()
    }

    func cancel() {
        guard let handle else { return }
        self.handle = nil
        AudioSessionGate.recorder(handle) { $0.stop(); $0.deleteRecording() }
        AudioSessionGate.release()
    }

    nonisolated static func segmentsFolder(_ recording: URL) -> URL {
        recording.appendingPathExtension("segments")
    }

    nonisolated static func prepare(_ recording: URL, fallback: TimeInterval) throws -> ChatFileUpload {
        let additional = (try? FileManager.default.contentsOfDirectory(
            at: segmentsFolder(recording), includingPropertiesForKeys: nil)) ?? []
        let ordered = additional.compactMap { url in
            Int(url.deletingPathExtension().lastPathComponent).map { ($0, url) }
        }.sorted { $0.0 < $1.0 }.map { $0.1 }
        var buffers: [AVAudioPCMBuffer] = []
        var samples: [Float] = []
        for url in [recording] + ordered {
            guard let file = try? AVAudioFile(forReading: url), file.length > 0,
                  let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
                  (try? file.read(into: buffer)) != nil else { continue }
            buffers.append(buffer)
            if let channel = buffer.floatChannelData {
                samples.append(contentsOf: UnsafeBufferPointer(start: channel[0], count: Int(buffer.frameLength)))
            }
        }
        guard let format = buffers.first?.format else { throw RecorderError.failed }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("voice-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: out) }
        do {
            // Closed (and the MP4 finished) when it goes out of scope.
            let writer = try AVAudioFile(forWriting: out, settings: [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC), AVSampleRateKey: format.sampleRate,
                AVNumberOfChannelsKey: Int(format.channelCount), AVEncoderBitRateKey: 48_000,
            ], commonFormat: format.commonFormat, interleaved: format.isInterleaved)
            for buffer in buffers { try writer.write(from: buffer) }
        }
        let data = try Data(contentsOf: out)
        let length = format.sampleRate > 0 ? Double(samples.count) / format.sampleRate : fallback
        return ChatFileUpload(kind: .audio, data: data, filename: "Voice message.m4a", mime: "audio/mp4", // i18n-ignore: file name
                              duration: length > 0 ? length : fallback, waveform: ChatFilesLogic.waveform(samples))
    }
}

/// UI tests (`-SHTestVoice`): a recording without a microphone, with the same clock, pause and
/// stop as the real one; Stop gives a voice message as long as the time recorded.
@MainActor
final class SyntheticVoiceSource: VoiceSource {
    private var clock = VoiceSessionLogic.Clock(started: Date())
    private(set) var isPaused = false
    func start() async throws { clock = VoiceSessionLogic.Clock(started: Date()) }
    func level() -> Double { isPaused ? 0 : 0.3 + 0.4 * abs(sin(Date().timeIntervalSince1970 * 3)) }
    var elapsed: TimeInterval { clock.elapsed(at: Date()) }
    func pause() { isPaused = true; clock.pause(at: Date()) }
    func resume() async throws { isPaused = false; clock.resume(at: Date()) }
    func playback() async throws -> ChatFileUpload {
        let duration = max(0.5, elapsed)
        let sampleRate = 8_000
        let frames = Int(duration * Double(sampleRate))
        var audio = Data("RIFF".utf8)
        func append<T: FixedWidthInteger>(_ number: T) {
            var value = number.littleEndian
            withUnsafeBytes(of: &value) { audio.append(contentsOf: $0) }
        }
        append(UInt32(36 + frames * 2))
        audio.append(contentsOf: "WAVEfmt ".utf8)
        append(UInt32(16))
        append(UInt16(1)); append(UInt16(1))
        append(UInt32(sampleRate)); append(UInt32(sampleRate * 2))
        append(UInt16(2)); append(UInt16(16))
        audio.append(contentsOf: "data".utf8)
        append(UInt32(frames * 2))
        for frame in 0..<frames {
            append(Int16(4000 * sin(Double(frame) * 2 * .pi * 220 / Double(sampleRate))))
        }
        return ChatFileUpload(kind: .audio, data: audio, filename: "Voice message.wav", mime: "audio/wav", // i18n-ignore: file name
                              duration: duration, waveform: (0..<64).map { ($0 * 37) % 256 })
    }
    func stop() async throws -> ChatFileUpload { try await playback() }
    func cancel() {}
}
