// Apple's built-in on-device speech recognition (Speech framework: SpeechAnalyzer and
// SpeechTranscriber, iOS / iPadOS / macOS 26 or later; there is no watchOS API). The model is
// managed by the system and shared with other apps, so it adds nothing to the app's size and needs
// no consent download here. Audio stays on this device. Docs and numbers:
// docs/reports/apple-speech-evaluation-2026-12.md.
import AVFoundation
import Foundation
import Speech
import SocialHubKit

enum AppleSpeechSupport {
    /// The locale Apple's transcriber would use for this device's first preferred language, or nil
    /// when the OS or the hardware doesn't support it.
    static func locale() async -> Locale? {
        guard #available(iOS 26.0, macOS 26.0, *), SpeechTranscriber.isAvailable else { return nil }
        let wanted = Locale(identifier: Locale.preferredLanguages.first ?? "en-US")
        return await SpeechTranscriber.supportedLocale(equivalentTo: wanted)
    }

    static func isInstalled(_ locale: Locale) async -> Bool {
        guard #available(iOS 26.0, macOS 26.0, *) else { return false }
        let installed = await SpeechTranscriber.installedLocales
        return installed.contains { $0.identifier(.bcp47) == locale.identifier(.bcp47) }
    }

    /// Asks the system to download Apple's model for `locale` if it is not installed yet. The
    /// system manages and shares it; nothing of ours is uploaded.
    static func install(_ locale: Locale) async throws {
        guard #available(iOS 26.0, macOS 26.0, *) else { return }
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [],
                                            attributeOptions: [.audioTimeRange])
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }
    }
}

/// Apple's recognition as the kit's `SpeechModel`: a finished audio file in, text and word times out.
@available(iOS 26.0, macOS 26.0, *)
struct AppleSpeech: SpeechModel {
    let locale: Locale

    func transcribe(audio: URL) async throws -> SpeechResult {
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [],
                                            attributeOptions: [.audioTimeRange])
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let file = try AVAudioFile(forReading: audio)
        let collected = Task { () -> (String, [SpokenWord]) in
            var text = ""
            var words: [SpokenWord] = []
            for try await result in transcriber.results {
                let part = String(result.text.characters)
                text += (text.isEmpty ? "" : " ") + part.trimmingCharacters(in: .whitespaces)
                for run in result.text.runs {
                    guard let range = run.audioTimeRange else { continue }
                    let word = String(result.text[run.range].characters).trimmingCharacters(in: .whitespaces)
                    if !word.isEmpty {
                        words.append(SpokenWord(text: word, start: range.start.seconds, end: range.end.seconds))
                    }
                }
            }
            return (text, words)
        }
        do {
            if let last = try await analyzer.analyzeSequence(from: file) {
                try await analyzer.finalizeAndFinish(through: last)
            } else {
                await analyzer.cancelAndFinishNow()
            }
        } catch {
            collected.cancel()
            throw error
        }
        let (text, words) = try await collected.value
        return SpeechResult(text: text, language: locale.language.languageCode?.identifier, words: words)
    }
}
