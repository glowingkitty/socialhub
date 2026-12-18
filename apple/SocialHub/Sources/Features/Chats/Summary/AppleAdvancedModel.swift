// i18n-ignore-file: model prompts and framework names do not render as UI strings.
import Foundation
import SocialHubKit
#if compiler(>=6.4)
import FoundationModels
#endif

/// Apple's AFM 3 Core Advanced (OS 27), the only Apple tier used for summaries: the baseline
/// AFM 3 Core is left alone. The tier comes from the framework, never from a device list
/// (developer.apple.com/documentation/foundationmodels/detecting-available-apple-foundation-models).
/// Built only with the OS 27 SDK; older toolchains (today's CI) see a device without it.
enum AppleAdvancedModel {
    static var hasTier: Bool {
        #if compiler(>=6.4)
        if #available(iOS 27.0, macOS 27.0, *) { return SystemLanguageModel.default.variant == .coreAdvanced3 }
        #endif
        return false
    }

    static var available: Bool {
        #if compiler(>=6.4)
        if #available(iOS 27.0, macOS 27.0, *) { return hasTier && SystemLanguageModel.default.isAvailable }
        #endif
        return false
    }

    /// One new session per message, so nothing of an earlier one is in its context.
    static func respond(to text: String, instructions: String, limit: Int) async throws -> String {
        #if compiler(>=6.4)
        if #available(iOS 27.0, macOS 27.0, *), available {
            let session = LanguageModelSession(instructions: instructions)
            return try await session.respond(to: text, options: GenerationOptions(sampling: .greedy,
                                                                                  maximumResponseTokens: limit)).content
        }
        #endif
        throw VoiceSummary.Failure.unavailable
    }

    static func summarize(_ text: String, kind: VoiceSummary.Kind, names: [String]) async throws -> String {
        var instructions = VoiceSummary.instructions(kind, language: nil, names: names)
        for _ in 0..<2 {
            try Task.checkCancellation()
            let output = try await respond(to: text, instructions: instructions,
                                           limit: VoiceSummary.tokenLimit(source: text))
            if let summary = VoiceSummary.accept(output, source: text, kind: kind) { return summary }
            instructions += "\nBe brief and finish your last sentence."
        }
        throw VoiceSummary.Failure.format
    }
}
