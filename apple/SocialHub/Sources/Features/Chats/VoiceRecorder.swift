// Records a voice message on this device (docs/specs/chat-files.md): AAC into a CAF file in the
// protected working folder (AVAudioRecorder; VoiceSession seals it into the drafts), a live level for the recording strip and the pill, pause and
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
    func sample() async -> AudioSessionGate.RecorderSample?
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

    // The UI stores only sampled values and an opaque handle to the audio queue.
    private var handle: RecorderHandle?
    private var paused = false
    private var completedDuration: TimeInterval = 0
    private var elapsed: TimeInterval = 0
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

    func sample() async -> AudioSessionGate.RecorderSample? {
        guard let handle, var sample = await AudioSessionGate.recorderSample(handle),
              self.handle === handle else { return nil }
        elapsed = max(elapsed, completedDuration + sample.elapsed)
        sample.elapsed = elapsed
        return sample
    }

    func pause() {
        guard let handle else { return }
        completedDuration = elapsed
        self.handle = nil
        paused = true
        // Closing the CAF makes it playable even on devices that finalize the AAC packet table
        // only on stop. Resume opens a fresh segment and Send joins their samples in order.
        AudioSessionGate.closeRecorder(handle)
    }

    func resume() async throws {
        guard paused else { return }
        let next = segment + 1
        let nextURL = Self.segmentsFolder(url).appendingPathComponent("\(next).caf")
        do {
            let recorder = try await AudioSessionGate.startRecorder(url: nextURL, settings: Self.settings)
            if Task.isCancelled {
                AudioSessionGate.closeRecorder(recorder, discard: true)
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
        // Capture the segment before awaiting the close. A fast Resume can create the next file
        // while this snapshot is being prepared.
        let url = self.url, duration = elapsed, lastSegment = segment
        try await AudioSessionGate.run {}
        try Task.checkCancellation()
        return try await Task.detached {
            try VoiceRecorder.prepare(url, fallback: duration, through: lastSegment)
        }.value
    }

    func stop() async throws -> ChatFileUpload {
        if handle != nil { pause() }
        return try await playback()
    }

    func cancel() {
        guard let handle else { return }
        self.handle = nil
        AudioSessionGate.closeRecorder(handle, discard: true)
    }

    nonisolated static func segmentsFolder(_ recording: URL) -> URL {
        recording.appendingPathExtension("segments")
    }

    nonisolated static func prepare(_ recording: URL, fallback: TimeInterval, through lastSegment: Int = .max) throws -> ChatFileUpload {
        let additional = (try? FileManager.default.contentsOfDirectory(
            at: segmentsFolder(recording), includingPropertiesForKeys: nil)) ?? []
        let ordered = additional.compactMap { url -> (Int, URL)? in
            guard let index = Int(url.deletingPathExtension().lastPathComponent), index <= lastSegment else { return nil }
            return (index, url)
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
    private var isPaused = false
    #if os(iOS) && targetEnvironment(simulator)
    private var interrupt = ProcessInfo.processInfo.arguments.contains("-SHTestVoiceInterruption")
    #endif
    func start() async throws { clock = VoiceSessionLogic.Clock(started: Date()) }
    func sample() async -> AudioSessionGate.RecorderSample? {
        #if os(iOS) && targetEnvironment(simulator)
        if interrupt, elapsed >= 2 {
            interrupt = false
            NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: nil,
                userInfo: [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue])
        }
        #endif
        let level = isPaused ? 0 : 0.3 + 0.4 * abs(sin(Date().timeIntervalSince1970 * 3))
        return .init(elapsed: elapsed, level: level, recording: !isPaused)
    }
    private var elapsed: TimeInterval { clock.elapsed(at: Date()) }
    func pause() { isPaused = true; clock.pause(at: Date()) }
    func resume() async throws { isPaused = false; clock.resume(at: Date()) }
    func playback() async throws -> ChatFileUpload {
        let fixtureHasPauses = ProcessInfo.processInfo.arguments.contains("-SHTestVoicePauses")
        let duration = fixtureHasPauses ? 10 : max(0.5, elapsed)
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
            let second = frame / sampleRate
            let quiet = fixtureHasPauses && ((1..<7).contains(second) || second == 8)
            append(quiet ? Int16(0) : Int16(4000 * sin(Double(frame) * 2 * .pi * 220 / Double(sampleRate))))
        }
        return ChatFileUpload(kind: .audio, data: audio, filename: "Voice message.wav", mime: "audio/wav", // i18n-ignore: file name
                              duration: duration, waveform: fixtureHasPauses
                                ? [160, 0, 0, 0, 0, 0, 0, 180, 0, 200]
                                : (0..<64).map { ($0 * 37) % 256 })
    }
    func stop() async throws -> ChatFileUpload { try await playback() }
    func cancel() {}
}
