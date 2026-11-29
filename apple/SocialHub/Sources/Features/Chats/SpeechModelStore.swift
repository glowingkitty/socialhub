// On-device transcription of received voice messages (docs/specs/chat-files.md), native apps
// only and only when the receiver taps Transcribe. The model is Whisper (small, compressed,
// 216 MB) on Core ML through WhisperKit (MIT): an optional download offered on first use (size
// shown, Wi-Fi hint), removable in Settings. Downloading fetches the model and its tokenizer
// from Hugging Face and sends no audio; afterwards WhisperKit loads from this folder with downloads
// turned off, so transcribing makes no network request. Desert Ant Labs Voz was evaluated and not
// used (licence and a mandatory online licence check; see the spec).
//
// Transcripts are saved end-to-end encrypted for the account through the core
// (`LiveSession.saveTranscript`); in the demo they stay on this device.
import Foundation
import Observation
import SocialHubKit
import SwiftUI
import WhisperKit

/// WhisperKit as the kit's `SpeechModel`, loaded from the downloaded folder only.
struct WhisperSpeech: SpeechModel {
    let folder: URL
    func transcribe(audio: URL) async throws -> (text: String, language: String?) {
        let config = WhisperKitConfig(modelFolder: folder.path, tokenizerFolder: folder, verbose: false, logLevel: .none,
                                      prewarm: false, load: true, download: false)
        let pipe = try await WhisperKit(config)
        let results = try await pipe.transcribe(audioPath: audio.path,
                                                decodeOptions: DecodingOptions(task: .transcribe, language: nil, detectLanguage: true))
        let text = results.map(\.text).joined(separator: " ")
        return (text, results.first?.language)
    }
}

@MainActor @Observable
final class SpeechModelStore {
    static let shared = SpeechModelStore()

    enum Phase: Equatable { case absent, downloading(Double), ready, failed(String) }
    private(set) var phase: Phase = .absent

    private var base: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SpeechModel", isDirectory: true)
    }
    private var folderKey: String { "speech-model-folder" }
    private var folder: URL? {
        guard let path = UserDefaults.standard.string(forKey: folderKey) else { return nil }
        let url = URL(fileURLWithPath: path)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    init() { phase = folder == nil ? .absent : .ready }

    var sizeText: String { ChatFilesLogic.format(TranscriptionLogic.modelBytes) }
    var model: SpeechModel? { folder.map(WhisperSpeech.init(folder:)) }

    /// Fetch the model (and, by loading it once, its tokenizer) into Application Support.
    func download() async {
        guard phase != .ready else { return }
        phase = .downloading(0)
        do {
            try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            let folder = try await WhisperKit.download(variant: TranscriptionLogic.modelVariant, downloadBase: base,
                                                       from: TranscriptionLogic.modelRepo) { progress in
                Task { @MainActor in SpeechModelStore.shared.phase = .downloading(progress.fractionCompleted) }
            }
            // One load while the network is allowed caches the tokenizer next to the model.
            let config = WhisperKitConfig(modelFolder: folder.path, tokenizerFolder: folder, verbose: false, logLevel: .none,
                                          prewarm: false, load: true, download: false)
            _ = try await WhisperKit(config)
            UserDefaults.standard.set(folder.path, forKey: folderKey)
            phase = .ready
        } catch {
            phase = .failed("The speech model couldn’t be downloaded. Try again on Wi-Fi.")
        }
    }

    func remove() {
        try? FileManager.default.removeItem(at: base)
        UserDefaults.standard.removeObject(forKey: folderKey)
        phase = .absent
    }
}

/// Transcripts of this account (live: synced, end-to-end encrypted; demo: on this device).
@MainActor @Observable
final class TranscriptStore {
    static let shared = TranscriptStore()
    private(set) var texts: [String: String] = [:]
    private(set) var busy: Set<String> = []
    private var loaded: Set<String> = []
    private let demoKey = "demo-transcripts"

    static func key(_ chat: String, _ message: String, _ index: Int) -> String { "\(chat)/\(message)/\(index)" }

    func text(_ chat: String, _ message: String, _ index: Int) -> String? { texts[Self.key(chat, message, index)] }
    func isBusy(_ chat: String, _ message: String, _ index: Int) -> Bool { busy.contains(Self.key(chat, message, index)) }

    func load(_ chatId: String, live: LiveSession?) async {
        guard !loaded.contains(chatId) else { return }
        loaded.insert(chatId)
        if let live {
            let all = (try? await live.transcripts(chatId)) ?? [:]
            for (key, text) in all { texts["\(chatId)/\(key)"] = text }
        } else if let saved = UserDefaults.standard.dictionary(forKey: demoKey) as? [String: String] {
            for (key, text) in saved where key.hasPrefix("\(chatId)/") { texts[key] = text }
        }
    }

    func transcribe(chat: Conversation, message: Message, index: Int, audio: URL, model: SpeechModel, live: LiveSession?) async throws {
        let key = Self.key(chat.id, message.id, index)
        busy.insert(key)
        defer { busy.remove(key) }
        let text = try await TranscriptionLogic.run(message: message, audio: audio, model: model) { text, language in
            if let live {
                try await live.saveTranscript(chat.id, message: message.id, index: index, text: text, language: language)
            } else {
                var saved = (UserDefaults.standard.dictionary(forKey: self.demoKey) as? [String: String]) ?? [:]
                saved[key] = text
                UserDefaults.standard.set(saved, forKey: self.demoKey)
            }
        }
        texts[key] = text
    }
}

/// Settings: the optional speech model for voice message transcripts (size, Remove).
struct SpeechModelSettingsView: View {
    @Environment(\.theme) private var theme
    private var store: SpeechModelStore { SpeechModelStore.shared }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Voice message transcripts").font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
            Text(store.phase == .ready
                 ? "The speech model (\(store.sizeText)) is on this device. Transcripts are made here when you tap Transcribe; your voice messages never leave the device."
                 : "Not downloaded. Tap Transcribe under a voice message you received to download the speech model (\(store.sizeText)).")
                .font(.lexend(10.4)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            if store.phase == .ready {
                Button { store.remove() } label: {
                    Text("Remove speech model").font(.lexend(12, .semibold)).foregroundStyle(theme.accent)
                        .padding(.horizontal, 14).padding(.vertical, 8).frame(minHeight: 36)
                        .background(Capsule().fill(theme.accentSoft))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("speech-model-remove")
            }
        }
        .padding(.top, 12)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("speech-model-settings")
    }
}
