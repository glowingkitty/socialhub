// Records a voice message on this device (docs/specs/chat-files.md): AAC in an `.m4a` file
// (AVAudioRecorder), a live level for the recording strip, and on Stop the duration and the
// 64-bar waveform computed here from the decoded samples (ChatFilesLogic.waveform), so only the
// bars travel in the encrypted message, never the audio in the clear.
//
// Web counterpart: frontend/src/lib/chat-files.ts (startVoice, analyseVoice)
import AVFoundation
import Foundation
import SocialHubKit

@MainActor
final class VoiceRecorder {
    enum RecorderError: LocalizedError {
        case denied, failed
        var errorDescription: String? {
            switch self {
            case .denied: return "Allow the microphone for SocialHub in Settings to record a voice message."
            case .failed: return "Recording didn’t start."
            }
        }
    }

    private var recorder: AVAudioRecorder?
    private let url = FileManager.default.temporaryDirectory.appendingPathComponent("voice-\(UUID().uuidString).m4a")

    func start() async throws {
        #if os(iOS)
        let granted = await AVAudioApplication.requestRecordPermission()
        guard granted else { throw RecorderError.denied }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .spokenAudio, options: [.defaultToSpeaker, .allowBluetooth])
        try session.setActive(true)
        #else
        let granted = await AVCaptureDevice.requestAccess(for: .audio)
        guard granted else { throw RecorderError.denied }
        #endif
        let settings: [String: Any] = [AVFormatIDKey: Int(kAudioFormatMPEG4AAC), AVSampleRateKey: 44_100.0,
                                       AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 48_000]
        let recorder = try AVAudioRecorder(url: url, settings: settings)
        recorder.isMeteringEnabled = true
        guard recorder.record() else { throw RecorderError.failed }
        self.recorder = recorder
    }

    /// 0…1 for the live bars.
    func level() -> Double {
        guard let recorder else { return 0 }
        recorder.updateMeters()
        return max(0, min(1, (Double(recorder.averagePower(forChannel: 0)) + 50) / 50))
    }
    var elapsed: TimeInterval { recorder?.currentTime ?? 0 }

    func stop() throws -> ChatFileUpload {
        guard let recorder else { throw RecorderError.failed }
        let duration = recorder.currentTime
        recorder.stop()
        self.recorder = nil
        deactivate()
        let data = try Data(contentsOf: url)
        let samples = (try? Self.samples(url)) ?? []
        let length = samples.isEmpty ? duration : max(duration, 0.1)
        try? FileManager.default.removeItem(at: url)
        return ChatFileUpload(kind: .audio, data: data, filename: "Voice message.m4a", mime: "audio/mp4",
                              duration: length, waveform: ChatFilesLogic.waveform(samples))
    }

    func cancel() {
        recorder?.stop()
        recorder?.deleteRecording()
        recorder = nil
        deactivate()
    }

    private func deactivate() {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    /// The first channel's samples, decoded on this device.
    nonisolated static func samples(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)) else { return [] }
        try file.read(into: buffer)
        guard let channel = buffer.floatChannelData?[0] else { return [] }
        return Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
    }
}
