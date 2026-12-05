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
            case .denied: return "Allow the microphone for SocialHub in Settings to record a voice message."
            case .failed: return "Recording didn’t start."
            case .microphoneGone: return "The microphone was turned off. Send what was recorded, or start again."
            }
        }
    }

    private var recorder: AVAudioRecorder?
    let url: URL

    init(url: URL) { self.url = url }

    func start() async throws {
        #if os(iOS)
        let granted = await AVAudioApplication.requestRecordPermission()
        guard granted else { throw RecorderError.denied }
        // Off the main thread: activating the session is a synchronous call to the audio server
        // (Marco, 5 Dec 2026: a 971 ms hang when that happened on the main thread).
        try await AudioSessionGate.activate(.recording)
        #else
        let granted = await AVCaptureDevice.requestAccess(for: .audio)
        guard granted else { throw RecorderError.denied }
        #endif
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let settings: [String: Any] = [AVFormatIDKey: Int(kAudioFormatMPEG4AAC), AVSampleRateKey: 44_100.0,
                                       AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 48_000]
        let recorder = try AVAudioRecorder(url: url, settings: settings)
        recorder.isMeteringEnabled = true
        recorder.prepareToRecord()
        guard recorder.record() else { throw RecorderError.failed }
        self.recorder = recorder
    }

    func level() -> Double {
        guard let recorder, recorder.isRecording else { return 0 }
        recorder.updateMeters()
        return max(0, min(1, (Double(recorder.averagePower(forChannel: 0)) + 50) / 50))
    }
    /// The recorder's clock leaves pauses out.
    var elapsed: TimeInterval { recorder?.currentTime ?? 0 }
    var isPaused: Bool { recorder.map { !$0.isRecording } ?? false }
    func pause() { recorder?.pause() }
    func resume() async throws {
        guard let recorder else { throw RecorderError.microphoneGone }
        // After an interruption the session may be inactive: reactivate it off the main thread.
        await AudioSessionGate.prepare(.recording)
        guard recorder.record() else { throw RecorderError.microphoneGone }
    }

    func stop() async throws -> ChatFileUpload {
        guard let recorder else { throw RecorderError.failed }
        let duration = recorder.currentTime
        recorder.stop()
        self.recorder = nil
        deactivate()
        let url = self.url
        return try await Task.detached { try VoiceRecorder.prepare(url, fallback: duration) }.value
    }

    func cancel() {
        recorder?.stop()
        recorder?.deleteRecording()
        recorder = nil
        deactivate()
    }

    private func deactivate() { AudioSessionGate.release() }

    /// A recording (finished, or cut off when the app closed) as a message: AAC in `.m4a`, the
    /// length and the waveform decoded on this device.
    nonisolated static func prepare(_ recording: URL, fallback: TimeInterval) throws -> ChatFileUpload {
        let file = try AVAudioFile(forReading: recording)
        let format = file.processingFormat
        guard file.length > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)) else {
            throw RecorderError.failed
        }
        try file.read(into: buffer)
        let samples = buffer.floatChannelData.map { Array(UnsafeBufferPointer(start: $0[0], count: Int(buffer.frameLength))) } ?? []
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("voice-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: out) }
        do {
            // Closed (and the MP4 finished) when it goes out of scope.
            let writer = try AVAudioFile(forWriting: out, settings: [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC), AVSampleRateKey: format.sampleRate,
                AVNumberOfChannelsKey: Int(format.channelCount), AVEncoderBitRateKey: 48_000,
            ], commonFormat: format.commonFormat, interleaved: format.isInterleaved)
            try writer.write(from: buffer)
        }
        let data = try Data(contentsOf: out)
        let length = format.sampleRate > 0 ? Double(buffer.frameLength) / format.sampleRate : fallback
        return ChatFileUpload(kind: .audio, data: data, filename: "Voice message.m4a", mime: "audio/mp4",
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
    func stop() async throws -> ChatFileUpload {
        ChatFileUpload(kind: .audio, data: Data(repeating: 1, count: 4000), filename: "Voice message.m4a", mime: "audio/mp4",
                       duration: max(0.5, elapsed), waveform: (0..<64).map { ($0 * 37) % 256 })
    }
    func cancel() {}
}
