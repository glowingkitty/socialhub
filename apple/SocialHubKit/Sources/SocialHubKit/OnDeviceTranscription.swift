// On-device transcription of voice messages (docs/specs/voice-transcription.md, Phase 2): the
// Foundation-only rules behind it, shared by the app, its Background Assets extension and the kit
// tests. The app runs Voz by Desert Ant Labs (NVIDIA Parakeet TDT 0.6B v3 underneath) and keeps
// WhisperKit as the fallback engine; neither is imported here.
//
// - `VozAssets`: the pinned model files (Hugging Face `desert-ant-labs/voz` at `v0.5.0`), their
//   sizes, download URLs and identifiers, and where they are placed (app-group container).
// - `TranscriptionLanguage`: which engine a device uses (Voz covers 25 languages and detects none).
// - `SenderTranscriptRule`: how long sending waits for the sender's transcript (never blocks).
// - `TranscriptLookup`: which transcript a voice message shows, and when the receiver's device
//   makes one as a fallback.
// - `RoutedSpeech`: Voz first, WhisperKit when Voz fails or hears a language it doesn't cover.
//
// The web never transcribes (browsers' speech recognition sends audio away).
import Foundation

// MARK: - Model state (the seam the bubble reads)

/// The transcription model on this device. `.downloading` is the only state the bubble shows
/// ("Transcription model downloading" with a progress bar where a transcript would appear).
public enum TranscriptionModelState: Equatable, Sendable {
    /// 0…1 of the model's bytes on this device.
    case downloading(Double)
    case ready
    /// Why there is no model (removed in Settings, unsupported device, download failed).
    case unavailable(String)
}

// MARK: - Voz model files

public enum VozAssets {
    public static let repo = "desert-ant-labs/voz"
    /// The SDK's pinned revision (`VozModel.revision` in desert-ant-core 6.0.1).
    public static let revision = "v0.5.0"
    /// The commit `v0.5.0` resolved to on 5 Dec 2026 (Hugging Face `x-repo-commit`), for the record.
    public static let commit = "12802bf4e2b5e97e1289b723bc6283b6f1a1ace5"
    /// The app group shared by the app and its Background Assets extension (iOS; macOS uses the
    /// team-prefixed form, read from Info.plist `SocialHubAppGroup`).
    public static let appGroup = "group.dev.socialhub.app"
    /// Identifier prefix of this model's Background Assets downloads.
    public static let downloadPrefix = "voz-v0.5.0:"
    /// The folder inside the app group (or Application Support) that holds the model.
    public static let folderName = "SpeechModels/voz-v0.5.0"
    /// The Background Assets manifest (Info.plist `BAManifestURL`): a small file of this revision.
    /// The extension does not need its contents; the file list below is pinned.
    public static let manifestURL = URL(string: "https://huggingface.co/desert-ant-labs/voz/resolve/v0.5.0/meta.json")!

    public struct File: Equatable, Sendable {
        public let path: String
        public let bytes: Int
    }

    /// The Apple (Core ML) files of `v0.5.0`, measured from the Hugging Face tree API on
    /// 5 Dec 2026: the three compiled `.mlmodelc` folders and the sidecars (`VozModel.files[.apple]`).
    public static let files: [File] = [
        File(path: "decoder.mlmodelc/analytics/coremldata.bin", bytes: 243),
        File(path: "decoder.mlmodelc/coremldata.bin", bytes: 1_093),
        File(path: "decoder.mlmodelc/metadata.json", bytes: 18_528),
        File(path: "decoder.mlmodelc/model.mil", bytes: 99_410),
        File(path: "decoder.mlmodelc/weights/weight.bin", bytes: 12_277_132),
        File(path: "embedding.f16", bytes: 10_487_040),
        File(path: "encoder.mlmodelc/analytics/coremldata.bin", bytes: 243),
        File(path: "encoder.mlmodelc/coremldata.bin", bytes: 430),
        File(path: "encoder.mlmodelc/metadata.json", bytes: 2_739),
        File(path: "encoder.mlmodelc/model.mil", bytes: 820_490),
        File(path: "encoder.mlmodelc/weights/weight.bin", bytes: 312_039_808),
        File(path: "mel.mlmodelc/analytics/coremldata.bin", bytes: 243),
        File(path: "mel.mlmodelc/coremldata.bin", bytes: 405),
        File(path: "mel.mlmodelc/metadata.json", bytes: 2_215),
        File(path: "mel.mlmodelc/model.mil", bytes: 9_728),
        File(path: "mel.mlmodelc/weights/weight.bin", bytes: 826_688),
        File(path: "meta.json", bytes: 584),
        File(path: "vocab.json", bytes: 78_654),
    ]

    /// 336,665,673 bytes (≈ 337 MB).
    public static var totalBytes: Int { files.reduce(0) { $0 + $1.bytes } }

    /// "337 MB" for Settings.
    public static var sizeText: String {
        let megabytes = Int((Double(totalBytes) / 1_000_000).rounded())
        return L10n.Voice.modelSize(megabytes: megabytes)
    }

    /// Hugging Face resolve URL of one file at the pinned revision (redirects to `*.hf.co`).
    public static func url(_ file: File) -> URL {
        URL(string: "https://huggingface.co/\(repo)/resolve/\(revision)/\(file.path)")!
    }

    public static func identifier(_ file: File) -> String { downloadPrefix + file.path }

    /// The file a Background Assets download identifier stands for (nil: not ours).
    public static func file(forIdentifier identifier: String) -> File? {
        guard identifier.hasPrefix(downloadPrefix) else { return nil }
        let path = String(identifier.dropFirst(downloadPrefix.count))
        return files.first { $0.path == path }
    }

    public static func destination(_ file: File, in folder: URL) -> URL {
        folder.appendingPathComponent(file.path, isDirectory: false)
    }

    /// Whether `file` is in `folder` with its full size.
    public static func isPresent(_ file: File, in folder: URL, fileManager: FileManager = .default) -> Bool {
        let path = destination(file, in: folder).path
        guard let size = (try? fileManager.attributesOfItem(atPath: path))?[.size] as? NSNumber else { return false }
        return size.intValue == file.bytes
    }

    public static func missing(in folder: URL, fileManager: FileManager = .default) -> [File] {
        files.filter { !isPresent($0, in: folder, fileManager: fileManager) }
    }

    public static func isComplete(_ folder: URL, fileManager: FileManager = .default) -> Bool {
        missing(in: folder, fileManager: fileManager).isEmpty
    }

    /// Share of the model on disk, plus `inFlight` bytes of files still downloading.
    public static func progress(in folder: URL, inFlight: Int = 0, fileManager: FileManager = .default) -> Double {
        let present = files.filter { isPresent($0, in: folder, fileManager: fileManager) }.reduce(0) { $0 + $1.bytes }
        return min(1, Double(present + max(0, inFlight)) / Double(totalBytes))
    }

    /// Moves a finished download into place (replacing a partial or older copy). Used by the
    /// Background Assets extension and by the app when it receives the download itself.
    @discardableResult
    public static func place(identifier: String, from downloaded: URL, in folder: URL,
                             fileManager: FileManager = .default) throws -> File? {
        guard let file = file(forIdentifier: identifier) else { return nil }
        let target = destination(file, in: folder)
        try fileManager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fileManager.fileExists(atPath: target.path) { try fileManager.removeItem(at: target) }
        try fileManager.moveItem(at: downloaded, to: target)
        return file
    }

    /// A marker in the model's parent folder: the person removed the model in Settings, so neither
    /// the app nor the extension downloads it again until they ask.
    public static let removedMarker = "voz-removed-by-user"
}

// MARK: - Language and engine

public enum TranscriptionLanguage {
    public enum Engine: String, Equatable, Sendable { case voz, whisper }

    /// `Voz.supportedLanguages` (desert-ant-core 6.0.1): ISO 639-1 codes.
    public static let voz: Set<String> = ["bg", "cs", "da", "de", "el", "en", "es", "et", "fi", "fr", "hr", "hu", "it",
                                          "lt", "lv", "mt", "nl", "pl", "pt", "ro", "ru", "sk", "sl", "sv", "uk"]

    /// "de-DE" → "de", "pt_BR" → "pt", "zh-Hans-CN" → "zh".
    public static func code(_ tag: String) -> String {
        String(tag.split(whereSeparator: { $0 == "-" || $0 == "_" }).first ?? "").lowercased()
    }

    /// Voz has no language detection, so the engine follows the device's preferred language:
    /// Voz when it covers it (or no language is known), else WhisperKit (≈ 99 languages, detects).
    public static func engine(preferredLanguages: [String]) -> Engine {
        guard let first = preferredLanguages.first else { return .voz }
        return voz.contains(code(first)) ? .voz : .whisper
    }

    /// The transcript's language tag: what was recognised from the text when known (the app uses
    /// on-device NaturalLanguage), else nil. Never a guess from the device language.
    public static func tag(detected: String?) -> String? {
        guard let detected, !detected.isEmpty, detected != "und" else { return nil }
        return String(detected.prefix(16))
    }

    /// Voz's text is trusted only when its language is one Voz covers: audio in another language
    /// comes out as confident nonsense (vendor docs), so it is redone with WhisperKit if present.
    public static func vozResultIsPlausible(detected: String?) -> Bool {
        guard let detected = tag(detected: detected) else { return true }
        return voz.contains(code(detected))
    }
}

// MARK: - Sender rule

/// The sender's device transcribes each voice message right after recording stops; the transcript
/// travels encrypted inside the same message. Sending never waits for a model that isn't ready.
///
/// The exact rule:
/// 1. When Stop (or hold-to-record release) ends a recording, transcription starts at once, off
///    the main thread, if the model is `.ready`. Otherwise this message has no transcript.
/// 2. Sending shows the bubble at once ("Preparing…"); the upload waits for that transcription
///    only while it runs and at most until `deadline` seconds after Stop, then sends with the
///    transcript if there is one and without it otherwise.
/// 3. An empty transcript (silence) is no transcript. There is no editing step.
public enum SenderTranscriptRule {
    public static let deadline: TimeInterval = 10

    /// How much longer sending may wait for the transcript of a recording stopped at `stoppedAt`.
    public static func remainingWait(stoppedAt: Date, now: Date) -> TimeInterval {
        max(0, deadline - now.timeIntervalSince(stoppedAt))
    }

    /// Whether a transcription is started for a recording that just stopped.
    public static func shouldTranscribe(_ state: TranscriptionModelState) -> Bool { state == .ready }

    /// The engine's output as a transcript: trimmed, at most `TranscriptionLogic.maxCharacters`, nil when empty.
    public static func transcript(text: String, language: String?) -> VoiceTranscript? {
        let trimmed = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(TranscriptionLogic.maxCharacters))
        return trimmed.isEmpty ? nil : VoiceTranscript(text: trimmed, lang: TranscriptionLanguage.tag(detected: language))
    }
}

// MARK: - Which transcript a bubble shows

public enum TranscriptLookup {
    /// The sent transcript (inside the message) first, then this account's saved one (the
    /// receiver's fallback, synced end-to-end encrypted, or the guest's on this device).
    public static func transcript(message: Message, index: Int, saved: [String: VoiceTranscript]) -> VoiceTranscript? {
        guard let item = message.media?[safe: index], item.kind == .audio else { return nil }
        if let sent = item.transcript, !sent.text.isEmpty { return sent }
        return saved[TranscriptionLogic.key(message: message.id, index: index)]
    }

    /// The receiver's device transcribes only as a fallback: a received, delivered voice message
    /// that has no transcript yet, or only a rough one from the web (replaced by this device's own;
    /// docs/specs/voice-transcription.md "Web"). Your own messages show the transcript you sent (or none).
    public static func needsFallback(message: Message, index: Int, saved: [String: VoiceTranscript]) -> Bool {
        guard message.authorId != "me", message.upload == nil,
              let item = message.media?[safe: index], item.kind == .audio else { return false }
        guard let found = transcript(message: message, index: index, saved: saved) else { return true }
        return found.isRough
    }
}

// MARK: - Engine routing

/// Voz first; WhisperKit when Voz is missing, fails, or recognises a language it doesn't cover.
public struct RoutedSpeech: SpeechModel {
    public let primary: SpeechModel?
    public let fallback: SpeechModel?
    public init(primary: SpeechModel?, fallback: SpeechModel?) { self.primary = primary; self.fallback = fallback }

    public enum RoutingError: LocalizedError, Equatable {
        case noModel
        public var errorDescription: String? { L10n.Voice.modelNotOnDevice }
    }

    public func transcribe(audio: URL) async throws -> (text: String, language: String?) {
        guard let primary else {
            guard let fallback else { throw RoutingError.noModel }
            return try await fallback.transcribe(audio: audio)
        }
        do {
            let result = try await primary.transcribe(audio: audio)
            if let fallback, !TranscriptionLanguage.vozResultIsPlausible(detected: result.language) {
                return (try? await fallback.transcribe(audio: audio)) ?? result
            }
            return result
        } catch {
            guard let fallback else { throw error }
            return try await fallback.transcribe(audio: audio)
        }
    }
}
