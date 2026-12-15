import Foundation
import Metal
import Observation
import SocialHubKit

/// Download and selection state. The downloader sees only the pinned weight file.
@MainActor @Observable
final class SummaryModelStore {
    struct Candidate: Decodable, Identifiable, Sendable {
        let id: String
        let template: LocalSummaryEngine.Template
        let asset: OfflineModelAsset

        var name: String { MessageSummaries.note(id) }
        var size: String {
            let gb = Double(asset.sizeBytes) / 1_000_000_000
            return gb >= 1
                ? gb.formatted(.number.precision(.fractionLength(2)).locale(L10n.locale)) + " GB"
                : Int((Double(asset.sizeBytes) / 1_000_000).rounded(.up)).formatted(.number.locale(L10n.locale)) + " MB"
        }
    }

    struct Selection: Sendable {
        let candidate: Candidate
        let url: URL
    }

    struct Progress: Equatable {
        let fraction: Double
        let waitingForWiFi: Bool
    }

    static let shared = SummaryModelStore()
    let candidates: [Candidate]
    let supported: Bool
    private(set) var selected: String?
    private(set) var installed: Set<String> = []
    private(set) var progress: [String: Progress] = [:]
    private(set) var failed: Set<String> = []
    @ObservationIgnored private var transfers: [String: Task<Void, Never>] = [:]
    private let folder = URL.applicationSupportDirectory.appending(path: "SocialHubSummaries", directoryHint: .isDirectory)
    private let preference = "chatSummaryModel"

    private init() {
        #if targetEnvironment(simulator)
        let supportsModel = false
        #else
        let supportsModel = MTLCreateSystemDefaultDevice() != nil && ProcessInfo.processInfo.physicalMemory >= 5_000_000_000
        #endif
        #if DEBUG
        supported = supportsModel || ProcessInfo.processInfo.arguments.contains("-SHTestSummaryDownload")
        #else
        supported = supportsModel
        #endif
        if let url = Bundle.main.url(forResource: "SummaryModels", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let catalog = try? JSONDecoder().decode([Candidate].self, from: data) {
            candidates = catalog
        } else {
            candidates = []
        }
        installed = Set(candidates.filter { OfflineModelAsset.fileSize(destination($0)) == $0.asset.sizeBytes }.map(\.id))
        if let saved = UserDefaults.standard.string(forKey: preference), installed.contains(saved) {
            selected = saved
        }
    }

    var selection: Selection? {
        guard supported, let candidate = candidates.first(where: { $0.id == selected }), installed.contains(candidate.id) else { return nil }
        return Selection(candidate: candidate, url: destination(candidate))
    }

    func select(_ id: String?) {
        guard id == nil || (supported && installed.contains(id ?? "")) else { return }
        selected = id
        UserDefaults.standard.set(id, forKey: preference)
    }

    func hasConsent(_ candidate: Candidate) -> Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-SHTestSummaryDownload") { return false }
        #endif
        return UserDefaults.standard.bool(forKey: consentKey(candidate))
    }

    private func consentKey(_ candidate: Candidate) -> String {
        "chatSummaryModelConsent." + candidate.asset.sha256
    }

    func download(_ candidate: Candidate, confirmed: Bool = false) {
        let id = candidate.id
        guard supported, transfers.isEmpty, !installed.contains(id), confirmed || hasConsent(candidate) else { return }
        if confirmed { UserDefaults.standard.set(true, forKey: consentKey(candidate)) }
        progress[id] = Progress(fraction: 0, waitingForWiFi: false)
        failed.remove(id)
        let file = destination(candidate)
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-SHTestSummaryDownload") {
            progress[id] = Progress(fraction: 0.4, waitingForWiFi: false)
            return
        }
        #endif
        transfers[id] = Task {
            defer { transfers[id] = nil; progress[id] = nil }
            do {
                try await Self.install(candidate.asset, at: file) { bytes, waiting in
                    Task { @MainActor in
                        guard self.progress[id] != nil else { return }
                        self.progress[id] = Progress(fraction: Double(bytes) / Double(candidate.asset.sizeBytes), waitingForWiFi: waiting)
                    }
                }
                installed.insert(id)
            } catch {
                if !Task.isCancelled { failed.insert(id) }
            }
        }
    }

    func cancel(_ candidate: Candidate) {
        if let transfer = transfers[candidate.id] { transfer.cancel() }
        else { progress[candidate.id] = nil }
    }

    func hasPartial(_ candidate: Candidate) -> Bool {
        OfflineModelAsset.fileSize(destination(candidate).appendingPathExtension("partial")) > 0
    }

    func remove(_ candidate: Candidate) {
        let id = candidate.id
        guard transfers[id] == nil else { return }
        let file = destination(candidate)
        failed.remove(id)
        do {
            for url in [file, file.appendingPathExtension("partial")] where FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
        } catch { failed.insert(id) }
        if !FileManager.default.fileExists(atPath: file.path) {
            installed.remove(id)
            UserDefaults.standard.removeObject(forKey: consentKey(candidate))
            if selected == id { select(nil) }
        }
    }

    private func destination(_ candidate: Candidate) -> URL {
        folder.appending(path: candidate.asset.path)
    }

    private nonisolated static func install(_ asset: OfflineModelAsset, at destination: URL,
                                            progress: @escaping @Sendable (Int64, Bool) -> Void) async throws {
        let manager = FileManager.default
        var root = destination.deletingLastPathComponent()
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try root.setResourceValues(values)
        let partial = destination.appendingPathExtension("partial")
        if OfflineModelAsset.fileSize(partial) > asset.sizeBytes { try manager.removeItem(at: partial) }
        let offset = OfflineModelAsset.fileSize(partial)
        progress(offset, false)
        if offset < asset.sizeBytes {
            try await asset.transfer(to: partial, offset: offset, unmetered: true, report: progress)
        }
        guard try OfflineModelAsset.digest(partial) == asset.sha256 else {
            try manager.removeItem(at: partial)
            throw OfflineModelAsset.TransferError.incomplete
        }
        try Task.checkCancellation()
        if manager.fileExists(atPath: destination.path) { try manager.removeItem(at: destination) }
        try manager.moveItem(at: partial, to: destination)
    }
}
