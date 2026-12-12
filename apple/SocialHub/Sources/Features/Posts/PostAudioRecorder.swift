// Web counterparts: PostAudioRecorder.tsx and post-audio.ts.
import AVFoundation
import SocialHubKit
import SwiftUI

struct PostAudioRecorder: View {
    private enum Phase { case ready, permission, recording, transcribing }
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let close: () -> Void
    let recorded: (PreparedPostMedia, Bool) -> Void
    @State private var phase = Phase.ready
    @State private var source: VoiceSource?
    @State private var seconds = 0.0
    @State private var error: String?
    @State private var operation: Task<Void, Never>?

    var body: some View {
        PostsDialog(label: L10n.Composer.recordAudio, closeLabel: L10n.Common.cancel,
                    identifier: "post-audio-recorder", padding: 20, maxWidth: 540, showsClose: false, close: close) {
            VStack(alignment: .leading, spacing: 16) {
                ChatDialogTitle(text: L10n.Composer.recordAudio)
                if phase == .recording {
                    Text("\(PostMediaPreparation.durationLabel(seconds)) / \(PostMediaPreparation.durationLabel(Double(PostAudioPCM.maxSeconds)))")
                        .monospacedDigit()
                        .accessibilityIdentifier("post-audio-elapsed")
                }
                if phase == .transcribing {
                    HStack { ProgressView(); Text(L10n.Composer.audioTranscribing) }
                }
                if let error { Text(error).font(.lexend(14)).foregroundStyle(theme.ink) }
                HStack {
                    ItemButton(title: L10n.Common.cancel, identifier: "post-audio-cancel", action: close)
                        .keyboardShortcut(.cancelAction)
                    if phase != .transcribing {
                        ItemButton(title: phase == .recording ? L10n.Composer.stopAudio : L10n.Composer.startAudio,
                                   kind: .primary, identifier: "post-audio-record") {
                            if phase == .recording { stop() } else { begin() }
                        }
                        .disabled(phase == .permission)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .task(id: phase) {
            while phase == .recording && !Task.isCancelled {
                guard let source, let sample = await source.sample(), !Task.isCancelled,
                      phase == .recording, self.source === source else { break }
                seconds = sample.elapsed
                if !sample.recording || seconds >= Double(PostAudioPCM.maxSeconds) { stop(); break }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        #if os(iOS)
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) { note in
            if phase == .recording,
               note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue {
                stop()
            }
        }
        #endif
        .onDisappear {
            operation?.cancel()
            let running = phase == .recording ? source : nil
            source = nil
            if let running { Task { await discard(running) } }
        }
    }

    private func begin() {
        guard model.voice.live == nil else {
            error = L10n.Composer.audioMicrophoneError
            return
        }
        error = nil
        seconds = 0
        phase = .permission
        let simulated = ProcessInfo.processInfo.arguments.contains("-SHTestVoice")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("post-audio-" + UUID().uuidString)
        let recorder: VoiceSource = simulated ? SyntheticVoiceSource() : VoiceRecorder(url: folder.appendingPathComponent("recording.m4a"))
        source = recorder
        operation = Task { @MainActor in
            do {
                try await recorder.start()
                guard !Task.isCancelled else {
                    await discard(recorder)
                    return
                }
                phase = .recording
            } catch {
                try? FileManager.default.removeItem(at: folder)
                guard !Task.isCancelled else { return }
                source = nil
                phase = .ready
                self.error = L10n.Composer.audioMicrophoneError
            }
        }
    }

    private func discard(_ recorder: VoiceSource) async {
        recorder.cancel()
        guard let url = (recorder as? VoiceRecorder)?.url else { return }
        // The queued stop owns the file until the recorder has finalized and released it.
        try? await AudioSessionGate.run {
            try FileManager.default.removeItem(at: url.deletingLastPathComponent())
        }
    }

    private func stop() {
        guard let source else { return }
        self.source = nil
        phase = .transcribing
        let files = model.postDraft.files
        operation = Task { @MainActor in
            let original = (source as? VoiceRecorder)?.url
            defer { if let original { try? FileManager.default.removeItem(at: original.deletingLastPathComponent()) } }
            do {
                let voice = try await source.stop()
                let wav = try await Task.detached {
                    if let original { return try Self.encode(original) }
                    let samples = [Float](repeating: 0, count: max(PostAudioPCM.sampleRate * 4, Int((voice.duration ?? 1) * 16_000)))
                    return samples.withUnsafeBufferPointer(PostAudioPCM.encode)
                }.value
                guard !Task.isCancelled else { return }
                var item = PreparedPostMedia(kind: .audio, fileExtension: "wav", width: 0, height: 0,
                                             duration: Double(wav.count - 44) / 32_000, fileBytes: wav.count)
                try files.write(wav, item, .full)
                let result = try? await SpeechModelStore.shared.speech?.transcribe(audio: files.url(item, .full))
                guard !Task.isCancelled else { files.remove(item.id); return }
                let generated = result?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let text = String(generated.unicodeScalars.prefix(PostTextLimit.limit))
                item.audioTranscript = PostAudioTranscript(text: text, lang: result?.language,
                                                           words: text == generated ? result?.words : nil)
                recorded(item, text.isEmpty)
            } catch {
                guard !Task.isCancelled else { return }
                phase = .ready
                self.error = L10n.Composer.audioRecordingError
            }
        }
    }

    nonisolated private static func encode(_ url: URL) throws -> Data {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let frames = min(file.length, Int64(format.sampleRate * Double(PostAudioPCM.maxSeconds)))
        guard frames > 0, format.channelCount == 1,
              let input = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else {
            throw VoiceRecorder.RecorderError.failed
        }
        try file.read(into: input, frameCount: AVAudioFrameCount(frames))
        guard let channel = input.floatChannelData?[0] else { throw VoiceRecorder.RecorderError.failed }
        let ratio = format.sampleRate / Double(PostAudioPCM.sampleRate)
        let count = Int(Double(input.frameLength) / ratio)
        guard count > 0 else { throw VoiceRecorder.RecorderError.failed }
        let samples: [Float] = (0..<count).map { index in
            let begin = Int(Double(index) * ratio)
            let end = max(begin + 1, Int(Double(index + 1) * ratio))
            var sum: Float = 0
            for sample in begin..<end { sum += channel[sample] }
            return sum / Float(end - begin)
        }
        return samples.withUnsafeBufferPointer(PostAudioPCM.encode)
    }
}
