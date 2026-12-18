import Foundation
import os
import SocialHubKit

@MainActor
enum OnDeviceSummary {
    struct Output: Codable, Equatable, Sendable {
        let text: String
        let model: String
    }

    enum Phase: Equatable, Sendable {
        case reading(Double?)
        case loading
        case generating(Double?)
    }

    private static let log = Logger(subsystem: "dev.socialhub.app", category: "summary")

    static func record(_ failure: VoiceSummary.Failure) {
        Diagnostics.record(.console, [failure.rawValue])
        log.error("Summary failed (reason \(failure.rawValue, privacy: .public))")
    }

    static var model: String? {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-SHTestNoMessageSummary") { return nil }
        if testing { return "gemma-4-e2b" }
        #endif
        let store = SummaryModelStore.shared
        guard store.isOn else { return nil }
        if store.engine == .apple { return AppleAdvancedModel.available ? LocalSummaries.appleModel : nil }
        return store.selection?.candidate.id
    }

    /// False on devices that never show summaries, not even ones made elsewhere.
    static var visible: Bool { available && UserDefaults.standard.object(forKey: shownKey) as? Bool ?? true }

    /// Settings "Show AI summaries" (web `useSummariesShown`).
    static let shownKey = "showSummaries"

    static var available: Bool {
        #if DEBUG
        if testing { return true }
        #endif
        #if targetEnvironment(simulator)
        return true
        #else
        return SummaryModelStore.shared.engine != .none
        #endif
    }

    #if DEBUG
    private static var testing: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.contains("-SHTestVoiceSummary") || arguments.contains("-SHTestTextSummary")
            || arguments.contains("-SHTestCallSummary")
    }
    #endif

    static func correctNames(_ text: String, names: [String]) async throws -> String? {
        guard let id = model else { return nil }
        if id == LocalSummaries.appleModel {
            return try await AppleAdvancedModel.respond(to: text, instructions: NameCorrection.instructions(names: names),
                                                        limit: text.utf8.count / 2 + 64)
        }
        guard let selection = SummaryModelStore.shared.selection, selection.candidate.id == id else { return nil }
        let cancellation = SummaryCancellation()
        return try await withTaskCancellationHandler {
            try await SummaryInference.shared.correct(text, names: names, selection: selection, cancellation: cancellation)
        } onCancel: {
            cancellation.cancel()
        }
    }

    static func summarize(_ text: String, kind: VoiceSummary.Kind, model id: String,
                          progress: @escaping @MainActor @Sendable (Phase) -> Void = { _ in }) async throws -> Output {
        #if DEBUG
        if testing {
            progress(.loading)
            let inspect = ProcessInfo.processInfo.arguments.contains("-SHTestSummaryProgress")
            try await Task.sleep(for: inspect ? .seconds(3) : .milliseconds(200))
            progress(.generating(nil))
            try await Task.sleep(for: inspect ? .seconds(3) : .milliseconds(200))
            if ProcessInfo.processInfo.arguments.contains("-SHTestSummaryError") {
                record(.format)
                throw VoiceSummary.Failure.format
            }
            let sample = kind == .call
                ? "Lena and you meet on Saturday at nine at the market. Lena brings the bikes and you bring coffee." // i18n-ignore: synthetic UI test output
                : "The repair workshop is on Saturday at ten in the ground-floor room. Omar brings the extension cord and a sewing kit is still needed." // i18n-ignore: synthetic UI test output
            return Output(text: sample, model: id)
        }
        #endif
        do {
            if id == LocalSummaries.appleModel {
                guard VoiceSummary.isEligible(text: text) else { throw VoiceSummary.Failure.short }
                progress(.generating(nil))
                let summary = try await AppleAdvancedModel.summarize(text, kind: kind, names: LocalNames.shared)
                try Task.checkCancellation()
                return Output(text: summary, model: id)
            }
            guard let selection = SummaryModelStore.shared.selection, selection.candidate.id == id else {
                throw VoiceSummary.Failure.unavailable
            }
            guard VoiceSummary.isEligible(text: text) else { throw VoiceSummary.Failure.short }
            progress(.loading)
            let cancellation = SummaryCancellation()
            let summary = try await withTaskCancellationHandler {
                try await SummaryInference.shared.run(text, kind: kind, names: LocalNames.shared, selection: selection,
                                                      cancellation: cancellation, progress: progress)
            } onCancel: {
                cancellation.cancel()
            }
            // A space or event heard wrongly is corrected in the summary too (public names only).
            var shown = summary
            if NameCorrection.mightApply(summary, names: LocalNames.shared),
               let proposed = try? await correctNames(summary, names: LocalNames.shared) {
                shown = NameCorrection.accept(original: summary, corrected: proposed, names: LocalNames.shared) ?? summary
            }
            try Task.checkCancellation()
            guard model == id else { throw VoiceSummary.Failure.unavailable }
            return Output(text: shown, model: id)
        } catch let failure as VoiceSummary.Failure {
            record(failure)
            throw failure
        }
    }
}

/// The C model-loader callback can run outside the Swift task.
private final class SummaryCancellation: Sendable {
    private let flag = OSAllocatedUnfairLock(initialState: false)
    var isCancelled: Bool { flag.withLock { $0 } }
    func cancel() { flag.withLock { $0 = true } }
}

/// Run one generation at a time to keep two sets of model weights from competing for memory.
private actor SummaryInference {
    static let shared = SummaryInference()

    /// Its own serial thread: loading and decoding block for seconds and run one message at a time.
    private nonisolated let thread = DispatchSerialQueue(label: "dev.socialhub.summary", qos: .userInitiated)
    nonisolated var unownedExecutor: UnownedSerialExecutor { thread.asUnownedSerialExecutor() }

    func correct(_ text: String, names: [String], selection: SummaryModelStore.Selection,
                 cancellation: SummaryCancellation) throws -> String {
        #if os(iOS)
        guard os_proc_available_memory() > Int(selection.candidate.asset.sizeBytes) + 400_000_000 else {
            throw VoiceSummary.Failure.memory
        }
        #endif
        let engine = try LocalSummaryEngine.Model(url: selection.url, template: selection.candidate.template,
                                                  cancelled: { cancellation.isCancelled })
        return try engine.correctNames(text, names: names, cancelled: { cancellation.isCancelled })
    }

    func run(_ text: String, kind: VoiceSummary.Kind, names: [String], selection: SummaryModelStore.Selection,
             cancellation: SummaryCancellation, progress: @escaping @MainActor @Sendable (OnDeviceSummary.Phase) -> Void) throws -> String {
        try Task.checkCancellation()
        guard OfflineModelAsset.fileSize(selection.url) == selection.candidate.asset.sizeBytes else {
            throw VoiceSummary.Failure.missingModel
        }
        #if os(iOS)
        // Leave headroom for Metal buffers and the rest of the app.
        guard os_proc_available_memory() > Int(selection.candidate.asset.sizeBytes) + 400_000_000 else {
            throw VoiceSummary.Failure.memory
        }
        #endif
        Diagnostics.record(.console, [56])
        do {
            let engine = try LocalSummaryEngine.Model(url: selection.url, template: selection.candidate.template,
                                                      cancelled: { cancellation.isCancelled })
            try Task.checkCancellation()
            Diagnostics.record(.console, [57])
            Task { @MainActor in progress(.generating(nil)) }
            let summary = try engine.summarize(text, kind: kind, names: names, cancelled: { cancellation.isCancelled }) { fraction in
                Task { @MainActor in progress(.generating(fraction)) }
            }
            try Task.checkCancellation()
            return summary
        } catch let failure as LocalSummaryEngine.Failure {
            switch failure {
            case .noMetal: throw VoiceSummary.Failure.noMetal
            case .modelLoad: throw VoiceSummary.Failure.modelLoad
            case .context: throw VoiceSummary.Failure.context
            case .contextAllocation: throw VoiceSummary.Failure.contextAllocation
            case .template, .tokenization: throw VoiceSummary.Failure.tokenization
            case .decode: throw VoiceSummary.Failure.decode
            case .emptyOutput: throw VoiceSummary.Failure.empty
            case .outputLimit: throw VoiceSummary.Failure.outputLimit
            }
        }
    }
}
