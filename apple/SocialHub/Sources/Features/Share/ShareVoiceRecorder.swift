// The share sheet's voice message (docs/specs/share-extension.md "Voice message"): the microphone
// next to the message field records AAC into the share's folder (AVAudioRecorder, a few hundred
// KB for minutes of speech, well inside the extension's memory limit); Send hands the file to the
// app with the share, and the app prepares it (duration, waveform) and sends it as a voice
// message through its encrypted upload. Compiled into the app (in-app sheet, UI tests) and the
// Share Extension. UI tests (`-SHTestVoice`) record a synthetic tone: the simulator has no
// microphone to drive.
//
// At rest: only the in-app sheet passes a folder (ShareSheetView `voiceFolder`; the extension shows
// no microphone), its temporary fixture folder; a recording there is read through
// ShareInbox.withReadableFile like the sealed shared files (docs/legal/data-inventory.md section 1).
//
// Web counterpart: the sheet records with voice-session.ts (ShareIncomingSheet.tsx).
import AVFoundation
import Foundation
import Observation
import SocialHubKit

@MainActor
@Observable
final class ShareVoiceRecorder {
    static let fileName = "voice.m4a"

    private(set) var recording = false
    private(set) var elapsed: TimeInterval = 0
    /// Why the recording couldn't start (no microphone permission, …).
    private(set) var problem: String?

    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var started: Date?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let synthetic = ProcessInfo.processInfo.arguments.contains("-SHTestVoice")

    init(folder: URL) { self.folder = folder }

    private var url: URL { folder.appendingPathComponent(Self.fileName) }

    func start() async {
        guard !recording else { return }
        problem = nil
        try? FileManager.default.removeItem(at: url)
        if !synthetic {
            guard await Self.permission() else {
                problem = L10n.Voice.micNeededApp
                return
            }
            do {
                #if os(iOS)
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playAndRecord, mode: .spokenAudio, options: [.defaultToSpeaker, .allowBluetooth])
                try session.setActive(true)
                #endif
                let recorder = try AVAudioRecorder(url: url, settings: [
                    AVFormatIDKey: Int(kAudioFormatMPEG4AAC), AVSampleRateKey: 44_100.0,
                    AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 48_000,
                ])
                guard recorder.record(forDuration: ChatFilesLogic.maxVoiceSeconds) else { throw CocoaError(.fileWriteUnknown) }
                self.recorder = recorder
            } catch {
                problem = L10n.Voice.startFailed
                deactivate()
                return
            }
        }
        started = Date()
        elapsed = 0
        recording = true
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, self.recording, let started = self.started else { return }
                self.elapsed = Date().timeIntervalSince(started)
                // At the limit the recorder stopped by itself; the recording stays ready to send.
                if self.elapsed >= ChatFilesLogic.maxVoiceSeconds { self.elapsed = ChatFilesLogic.maxVoiceSeconds; return }
            }
        }
    }

    /// Ends the recording; the file's name in the folder, or nil if nothing usable was recorded.
    func finish() -> String? {
        guard recording else { return nil }
        let length = started.map { Date().timeIntervalSince($0) } ?? 0
        end()
        if synthetic { Self.writeTone(to: url, seconds: max(1, min(length, 10))) }
        guard length >= 0.5, FileManager.default.fileExists(atPath: url.path) else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        return Self.fileName
    }

    func cancel() {
        guard recording else { return }
        end()
        try? FileManager.default.removeItem(at: url)
    }

    private func end() {
        ticker?.cancel()
        ticker = nil
        recorder?.stop()
        recorder = nil
        recording = false
        deactivate()
    }

    private func deactivate() {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }

    private static func permission() async -> Bool {
        #if os(iOS)
        switch AVAudioApplication.shared.recordPermission {
        case .granted: return true
        case .denied: return false
        default: return await AVAudioApplication.requestRecordPermission()
        }
        #else
        return await AVCaptureDevice.requestAccess(for: .audio)
        #endif
    }

    /// UI tests: a quiet 440 Hz tone as long as the "recording".
    private static func writeTone(to url: URL, seconds: TimeInterval) {
        let rate = 16_000.0
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(rate * seconds)),
              let channel = buffer.floatChannelData?[0] else { return }
        buffer.frameLength = buffer.frameCapacity
        for frame in 0..<Int(buffer.frameLength) {
            channel[frame] = 0.2 * Float(sin(2 * Double.pi * 440 * Double(frame) / rate))
        }
        try? FileManager.default.removeItem(at: url)
        if let file = try? AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: Int(kAudioFormatMPEG4AAC), AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
        ]) {
            try? file.write(from: buffer)
        }
    }
}
