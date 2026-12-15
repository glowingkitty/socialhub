import Darwin
import Foundation
#if os(iOS)
import SwiftUI
import UIKit

@main
struct SummaryBenchApp: App {
    var body: some Scene {
        WindowGroup { BenchmarkView() }
    }
}

private struct BenchmarkView: View {
    @State private var status = "Waiting for a benchmark fixture."
    @State private var started = false

    var body: some View {
        ScrollView {
            Text(verbatim: status)
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
                .padding()
        }
        .task {
            guard !started else { return }
            started = true
            guard let job = BenchmarkJob(arguments: ProcessInfo.processInfo.arguments) else {
                print("Benchmark fixture options were unavailable.")
                return
            }
            UIApplication.shared.isIdleTimerDisabled = true
            defer { UIApplication.shared.isIdleTimerDisabled = false }
            status = "Preparing \(job.candidate) for \(job.fixture)…"
            print("Preparing benchmark fixture \(job.fixture).")
            status = await Task.detached(priority: .userInitiated) { await job.run() }.value
            print(status)
            await Task.yield()
            captureWindow(runID: job.runID)
        }
    }

    /// The window belongs to this fixture-only app. Capture after the memory metric is written.
    @MainActor private func captureWindow(runID: UUID) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }),
              let window = scene.windows.first(where: \.isKeyWindow) else { return }
        let image = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        try? image.pngData()?.write(to: URL.documentsDirectory.appending(path: "result-\(runID.uuidString).png"))
    }
}
#else
@main
struct SummaryBenchApp {
    static func main() async {
        guard let job = BenchmarkJob(arguments: ProcessInfo.processInfo.arguments) else {
            print("Benchmark fixture options were unavailable.")
            exit(2)
        }
        let status = await job.run()
        print(status)
        exit(status.hasPrefix("Benchmark failed:") ? 1 : 0)
    }
}
#endif

private struct BenchmarkJob: Sendable {
    let candidate: String
    let fixture: String
    let runID: UUID
    let usePipeline: Bool

    init?(arguments: [String]) {
        guard let index = arguments.firstIndex(of: "--fixture"), arguments.count > index + 3,
              ["gemma", "qwen08", "qwen2", "lfm3"].contains(arguments[index + 1]),
              ["en-short", "de-short", "en-long", "de-long", "en-call", "de-call"].contains(arguments[index + 2]),
              let id = UUID(uuidString: arguments[index + 3]) else { return nil }
        candidate = arguments[index + 1]
        fixture = arguments[index + 2]
        runID = id
        usePipeline = arguments.contains("--pipeline")
    }

    private struct Report: Encodable {
        let fixture: String
        let peakFootprintBytes: UInt64
        let osVersion: String
        let physicalMemoryBytes: UInt64
        let result: LocalSummaryEngine.Result
    }

    func run() async -> String {
        do {
            let (model, modelURL) = try await prepareModel()
            let fixtureURL = Bundle.main.url(forResource: fixture, withExtension: "txt")
            guard let fixtureURL else { throw CocoaError(.fileNoSuchFile) }
            let source = try String(contentsOf: fixtureURL, encoding: .utf8)
            let language: LocalSummaryEngine.Language = fixture.hasPrefix("de-") ? .german : .english
            if usePipeline {
                let started = Date()
                print("Loading model…")
                let engine = try LocalSummaryEngine.Model(url: modelURL, template: model)
                let loadSeconds = Date().timeIntervalSince(started)
                print("Summarising… (model loaded in \(loadSeconds) s)")
                let kind: VoiceSummary.Kind = fixture.hasSuffix("-call") ? .call : .voice
                let summary = try engine.summarize(source, kind: kind, cancelled: { Task.isCancelled }) { fraction in
                    print("Completed sections: \(fraction.formatted(.percent))")
                }
                let report = "Elapsed: \(Date().timeIntervalSince(started)) s; peak process footprint: \(peakFootprint()) bytes.\n\(summary)"
                #if os(iOS)
                try Data(report.utf8).write(to: URL.documentsDirectory.appending(path: "result-\(runID.uuidString).json"), options: .atomic)
                #endif
                return report
            }
            let result = try LocalSummaryEngine.generate(modelURL: modelURL, template: model, source: source,
                                                         language: language, outputLimit: 128,
                                                         instructions: "Write one or two short sentences in the source language. Use the final corrected information only. Copy names, dates, places and times as written. Use only facts from the source and preserve who agreed to each task. Finish the sentences. No bullets or heading.")
            let report = Report(fixture: fixture, peakFootprintBytes: peakFootprint(),
                                osVersion: ProcessInfo.processInfo.operatingSystemVersionString,
                                physicalMemoryBytes: ProcessInfo.processInfo.physicalMemory, result: result)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(report)
            #if os(iOS)
            try data.write(to: URL.documentsDirectory.appending(path: "result-\(runID.uuidString).json"), options: .atomic)
            #endif
            return String(decoding: data, as: UTF8.self)
        } catch {
            // The benchmark runs bundled, invented fixtures only.
            let errorMessage = "Benchmark failed: \(error)"
            #if os(iOS)
            try? Data(errorMessage.utf8).write(to: URL.documentsDirectory.appending(path: "result-\(runID.uuidString).json"), options: .atomic)
            #endif
            return errorMessage
        }
    }

    private func prepareModel() async throws -> (LocalSummaryEngine.Template, URL) {
        guard let manifest = Bundle.main.url(forResource: "candidates", withExtension: "tsv") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let rows = try String(contentsOf: manifest, encoding: .utf8).split(whereSeparator: \.isNewline)
        for row in rows {
            let fields = row.split(separator: "\t").map(String.init)
            guard fields.count == 5, fields[0] == candidate, let size = Int64(fields[3]),
                  let url = URL(string: fields[2]), let template = LocalSummaryEngine.Template(rawValue: fields[1])
            else { continue }
            var directory = URL.cachesDirectory.appending(path: "BenchmarkWeights", directoryHint: .isDirectory)
            let manager = FileManager.default
            try manager.createDirectory(at: directory, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try directory.setResourceValues(values)
            let asset = OfflineModelAsset(path: fields[4] + ".gguf", url: url, sha256: fields[4], sizeBytes: size)
            let destination = directory.appending(path: asset.path)
            if OfflineModelAsset.fileSize(destination) == size { return (template, destination) }
            let partial = destination.appendingPathExtension("partial")
            let offset = OfflineModelAsset.fileSize(partial)
            if offset < size { try await asset.transfer(to: partial, offset: offset, unmetered: true) { _, _ in } }
            guard try OfflineModelAsset.digest(partial) == asset.sha256 else {
                try manager.removeItem(at: partial)
                throw OfflineModelAsset.TransferError.incomplete
            }
            try manager.moveItem(at: partial, to: destination)
            return (template, destination)
        }
        throw CocoaError(.fileReadCorruptFile)
    }

    private func peakFootprint() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? max(info.phys_footprint, UInt64(max(0, info.ledger_phys_footprint_peak))) : 0
    }
}
