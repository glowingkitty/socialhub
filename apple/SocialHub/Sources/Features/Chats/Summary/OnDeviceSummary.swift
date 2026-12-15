import Foundation
#if os(iOS)
import Darwin
#endif
import NaturalLanguage
import SocialHubKit

@MainActor
enum OnDeviceSummary {
    struct Output: Codable, Equatable, Sendable {
        let text: String
        let model: String
    }

    enum Failure: Error { case unavailable, unusable }

    static var model: String? {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-SHTestNoMessageSummary") { return nil }
        if testing { return "gemma-4-e2b" }
        #endif
        return SummaryModelStore.shared.selection?.candidate.id
    }

    #if DEBUG
    private static var testing: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.contains("-SHTestVoiceSummary") || arguments.contains("-SHTestTextSummary")
            || arguments.contains("-SHTestCallSummary")
    }
    #endif

    static func summarize(_ text: String, kind: VoiceSummary.Kind, model id: String,
                          progress: @escaping @MainActor @Sendable (Double) -> Void = { _ in }) async throws -> Output {
        #if DEBUG
        if testing {
            try await Task.sleep(for: .milliseconds(400))
            progress(1)
            let sample = kind == .call
                ? "Lena and you meet on Saturday at nine at the market. Lena brings the bikes and you bring coffee." // i18n-ignore: synthetic UI test output
                : "The repair workshop is on Saturday at ten in the ground-floor room. Omar brings the extension cord and a sewing kit is still needed." // i18n-ignore: synthetic UI test output
            return Output(text: sample, model: id)
        }
        #endif
        guard let selection = SummaryModelStore.shared.selection, selection.candidate.id == id else { throw Failure.unavailable }
        guard VoiceSummary.isEligible(text: text) else { throw Failure.unusable }
        let summary = try await SummaryInference.shared.run(text, kind: kind, selection: selection, progress: progress)
        guard model == id else { throw CancellationError() }
        progress(1)
        return Output(text: summary, model: id)
    }
}

/// Run one generation at a time to keep two sets of model weights from competing for memory.
private actor SummaryInference {
    static let shared = SummaryInference()

    func run(_ text: String, kind: VoiceSummary.Kind, selection: SummaryModelStore.Selection,
             progress: @escaping @MainActor @Sendable (Double) -> Void) throws -> String {
        try Task.checkCancellation()
        let language = NLLanguageRecognizer.dominantLanguage(for: text)
        let hint: LocalSummaryEngine.Language = language == .german ? .german : language == .english ? .english : .source
        #if os(iOS)
        // Leave headroom for Metal buffers and the rest of the app.
        guard os_proc_available_memory() > Int(selection.candidate.asset.sizeBytes) + 400_000_000 else {
            throw OnDeviceSummary.Failure.unavailable
        }
        #endif
        let engine = try LocalSummaryEngine.Model(url: selection.url, template: selection.candidate.template)
        let prompt = VoiceSummary.instructions(kind, language: nil, sourceCharacters: text.count)
        var source = text

        func generate(_ input: String, instructions: String, limit: Int) throws -> String {
            try engine.generate(input, language: hint, outputLimit: limit, instructions: instructions,
                                cancelled: { Task.isCancelled }).text
        }

        // Try the complete source first. Reduce oversized inputs in chronological batches without clipping.
        var attempt = 0
        while attempt < 2 {
            let instructions = attempt == 0 ? prompt : prompt + "\nCopy names, dates, places and numbers exactly. Prefer leaving out uncertain details." // i18n-ignore: model instructions
            do {
                let proposed = try generate(source, instructions: instructions, limit: 128)
                if let accepted = VoiceSummary.accept(proposed, source: text, kind: kind),
                   grounded(accepted, in: text, language: language) {
                    return accepted
                }
                attempt += 1
            } catch LocalSummaryEngine.Failure.context {
                let pieces = VoiceSummary.chunks(source).filter { $0.contains { !$0.isWhitespace } }
                guard pieces.count > 1 else { throw OnDeviceSummary.Failure.unusable }
                var notes: [String] = []
                for (index, piece) in pieces.enumerated() {
                    let note = try generate(piece, instructions: LocalSummaryEngine.passageInstructions, limit: 160)
                    notes.append(note)
                    let fraction = Double(index + 1) / Double(pieces.count + 1)
                    Task { @MainActor in progress(fraction) }
                }
                let combined = notes.joined(separator: "\n")
                guard combined.utf8.count < source.utf8.count else { throw OnDeviceSummary.Failure.unusable }
                source = combined
            } catch LocalSummaryEngine.Failure.outputLimit {
                attempt += 1
            }
        }
        throw OnDeviceSummary.Failure.unusable
    }

    private func grounded(_ summary: String, in source: String, language: NLLanguage?) -> Bool {
        if let language, let detected = NLLanguageRecognizer.dominantLanguage(for: summary), detected != language {
            return false
        }
        let tags = NLTagger(tagSchemes: [.nameType])
        tags.string = summary
        let tokens = Set(source.lowercased().split { !$0.isLetter && !$0.isNumber })
        var supported = true
        tags.enumerateTags(in: summary.startIndex..<summary.endIndex, unit: .word, scheme: .nameType,
                          options: [.omitPunctuation, .omitWhitespace, .joinNames]) { tag, range in
            if tag == .personalName || tag == .placeName || tag == .organizationName {
                supported = summary[range].lowercased().split { !$0.isLetter && !$0.isNumber }.allSatisfy(tokens.contains)
            }
            return supported
        }
        return supported
    }
}
