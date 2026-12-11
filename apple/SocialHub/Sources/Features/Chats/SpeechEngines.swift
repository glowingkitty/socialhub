// The on-device speech engines behind the kit's `SpeechModel` (docs/specs/voice-transcription.md):
// Voz by Desert Ant Labs (default; 25 languages, Core ML on the Neural Engine) and WhisperKit
// (fallback for other languages and when Voz fails). Both run on this device only: no audio and no
// text ever leaves it. Voz's only network use is its model download (when the Background Assets
// extension hasn't fetched it) and its monthly licence check (`events.desertant.com`: a random
// install id, the model name and version, the SDK version, the platform and the app's bundle id;
// docs/reports/voz-evaluation-2026-12.md section 5).
//
// The language tag of a transcript is recognised from its text on this device (NaturalLanguage);
// Voz itself has no language detection.
import DesertAnt
import Foundation
import NaturalLanguage
import SocialHubKit
import Voz
import WhisperKit

/// Configured once, before the first Voz model loads.
enum DesertAntSetup {
    static let apiKey: String = {
        let key = (Bundle.main.object(forInfoDictionaryKey: "DesertAntAPIKey") as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return key.hasPrefix("$(") ? "" : key
    }()
    /// The production key comes from the build setting `DESERT_ANT_API_KEY` (Info.plist
    /// `DesertAntAPIKey`; empty by default, never committed). Optional: without it the SDK
    /// loads and runs models the same way (no key required, Marco 5 Dec 2026).
    static let configured: Void = {
        _ = URLProtocol.registerClass(DesertAntPhotoLicenseProtocol.self)
        // Avoid the private Core ML key the SDK sets on M6/A20 Pro chips (App Review risk).
        DesertAnt.fasterNeuralEngineCompile = false
        DesertAnt.logLevel = .error
        if !apiKey.isEmpty { DesertAnt.configure(apiKey: apiKey) }
    }()
}

/// The Voz SDK's own model download (Hugging Face, the pinned revision), used when Background
/// Assets can't deliver the model; and whether a folder holds it.
enum VozFiles {
    static func isDownloaded(_ folder: URL) -> Bool { Voz.isDownloaded(directory: folder.path) }

    static func download(_ folder: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        _ = DesertAntSetup.configured
        try await Voz.download(directory: folder.path) { progress($0.fraction) }
    }
}

/// One loaded Voz model for the whole app (loading specialises it for the Neural Engine: 10–30 s
/// the first time after a download, about 0.2 s afterwards).
actor VozEngine {
    static let shared = VozEngine()
    private var voz: Voz?
    private var folder: URL?
    private var loading: Task<Voz, Error>?

    func load(_ folder: URL) async throws -> Voz {
        if let voz, self.folder == folder { return voz }
        if let loading, self.folder == folder { return try await loading.value }
        self.folder = folder
        voz = nil
        let task = Task.detached(priority: .utility) { () throws -> Voz in
            _ = DesertAntSetup.configured
            let start = Date()
            let before = Diagnostics.residentBytes()
            let model = try Voz(modelDirectory: folder)
            let after = Diagnostics.residentBytes()
            Diagnostics.record(.model, [3, 500, UInt64(VozAssets.totalBytes), 3,
                UInt64(max(0, Date().timeIntervalSince(start) * 1000)), after > before ? after - before : 0, 2])
            return model
        }
        loading = task
        do {
            let loaded = try await task.value
            voz = loaded
            loading = nil
            return loaded
        } catch {
            loading = nil
            self.folder = nil
            throw error
        }
    }

    /// Memory pressure or the model removed: the next use loads it again.
    func unload() {
        voz = nil
        folder = nil
        loading?.cancel()
        loading = nil
    }
}

enum SpeechLanguage {
    /// The dominant language of `text`, recognised on this device ("de", "en", …), or nil.
    static func detect(_ text: String) -> String? {
        guard text.count >= 12 else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let language = recognizer.dominantLanguage,
              (recognizer.languageHypotheses(withMaximum: 1)[language] ?? 0) >= 0.6 else { return nil }
        return language.rawValue
    }
}

/// Voz as the kit's `SpeechModel`, loaded from a folder of model files on this device.
struct VozSpeech: SpeechModel {
    let folder: URL
    func transcribe(audio: URL) async throws -> SpeechResult {
        let voz = try await VozEngine.shared.load(folder)
        let result = try await voz.transcribe(audio)
        let words = result.words.map { SpokenWord(text: $0.text, start: Double($0.start), end: Double($0.end)) }
        return SpeechResult(text: result.text, language: SpeechLanguage.detect(result.text), words: words)
    }
}

/// WhisperKit as the kit's `SpeechModel`, loaded from the downloaded folder only (no network).
struct WhisperSpeech: SpeechModel {
    let folder: URL
    func transcribe(audio: URL) async throws -> SpeechResult {
        let config = WhisperKitConfig(modelFolder: folder.path, tokenizerFolder: folder, verbose: false, logLevel: .none,
                                      prewarm: false, load: true, download: false)
        let start = Date()
        let before = Diagnostics.residentBytes()
        let pipe = try await WhisperKit(config)
        let after = Diagnostics.residentBytes()
        Diagnostics.record(.model, [4, 1, UInt64(TranscriptionLogic.modelBytes), 3,
            UInt64(max(0, Date().timeIntervalSince(start) * 1000)), after > before ? after - before : 0, 2])
        let results = try await pipe.transcribe(audioPath: audio.path,
                                                decodeOptions: DecodingOptions(task: .transcribe, language: nil, detectLanguage: true, wordTimestamps: true))
        let text = results.map(\.text).joined(separator: " ")
        let words = results.flatMap(\.allWords).map {
            SpokenWord(text: $0.word, start: Double($0.start), end: Double($0.end))
        }
        return SpeechResult(text: text, language: results.first?.language, words: words)
    }
}

/// UI tests (`-SHTestTranscriber`): a fixed transcript at once, no model and no download.
struct TestSpeech: SpeechModel {
    static let sentText = "Bring the drill to the workshop on Saturday." // i18n-ignore: sample message content
    static let receivedText = "See you at the workshop at ten." // i18n-ignore: sample message content
    func transcribe(audio: URL) async throws -> SpeechResult {
        try? await Task.sleep(for: .milliseconds(200))
        // The seeded received message (AppModel.seedTranscriptFixture) vs. a recording just sent.
        let text = audio.lastPathComponent.contains("fixture-received") ? Self.receivedText : Self.sentText
        let words = text.split(separator: " ").enumerated().map { index, word in
            SpokenWord(text: String(word), start: Double(index) * 0.5, end: Double(index + 1) * 0.5)
        }
        return SpeechResult(text: text, language: "en", words: words)
    }
}
