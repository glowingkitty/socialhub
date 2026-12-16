// Web counterparts: PostAudioRecorder.tsx and post-audio.ts.
import AVFoundation
import SocialHubKit
import SwiftUI

/// Recording for a post: the chat's recorder (`VoiceStrip` over a `VoiceSession`), then the clip
/// is converted and transcribed on this device.
struct PostAudioRecorder: View {
    private static let draft = "post-draft"
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let close: () -> Void
    let recorded: (PreparedPostMedia, Bool) -> Void
    @State private var session = VoiceSession(folder: FileManager.default.temporaryDirectory
        .appendingPathComponent("post-audio-" + UUID().uuidString))
    @State private var transcribing = false
    @State private var error: String?
    @State private var operation: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom, spacing: 7.2) {
                VoiceStrip(session: session, chatId: Self.draft,
                           busyLabel: transcribing ? L10n.Composer.audioTranscribing : nil, discard: close)
                Button { Task { await finish() } } label: {
                    Text(L10n.Common.done)
                        .font(.lexend(12.8, .bold))
                        .foregroundStyle(theme.inverse)
                        .frame(width: 64)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(theme.accent))
                }
                .buttonStyle(.pressable)
                .disabled(transcribing || (session.previews[Self.draft] == nil
                                           && session.live?.phase != .recording && session.live?.phase != .paused))
                .accessibilityIdentifier("post-audio-done")
            }
            if let error { Text(error).font(.lexend(14)).foregroundStyle(theme.ink) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("post-audio-recorder")
        .onAppear(perform: begin)
        .onChange(of: session.live?.elapsed) { _, elapsed in
            if let elapsed, elapsed >= Double(PostAudioPCM.maxSeconds) { Task { await finish() } }
        }
        .onDisappear {
            operation?.cancel()
            session.discardAll()
        }
    }

    private func begin() {
        guard session.live == nil, session.previews[Self.draft] == nil else { return }
        guard model.voice.live == nil else {
            error = L10n.Composer.audioMicrophoneError
            return
        }
        error = nil
        session.notify = { error = $0 }
        session.start(chatId: Self.draft, title: L10n.Composer.recordAudio)
    }

    private func finish() async {
        guard !transcribing else { return }
        var preview = session.previews[Self.draft]
        if preview == nil { preview = await session.stop() }
        guard let upload = preview?.upload else { return }
        transcribing = true
        let files = model.postDraft.files
        let simulated = ProcessInfo.processInfo.arguments.contains("-SHTestVoice")
        operation = Task { @MainActor in
            defer { transcribing = false }
            do {
                let wav = try await Task.detached {
                    if simulated {
                        let count = max(PostAudioPCM.sampleRate * 4, Int((upload.duration ?? 1) * 16_000))
                        return [Float](repeating: 0, count: count).withUnsafeBufferPointer(PostAudioPCM.encode)
                    }
                    let source = FileManager.default.temporaryDirectory
                        .appendingPathComponent(UUID().uuidString + "-" + upload.filename)
                    try upload.data.write(to: source)
                    defer { try? FileManager.default.removeItem(at: source) }
                    return try Self.encode(source)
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
