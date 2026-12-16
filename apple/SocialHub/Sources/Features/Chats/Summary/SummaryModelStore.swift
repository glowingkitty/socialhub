import Foundation
import Metal
import Network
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
        var verifying = false
    }

    static let shared = SummaryModelStore()
    let candidates: [Candidate]
    let engine: LocalSummaries.Engine
    /// Nil until the person switched summaries on or off (or answered the card).
    private(set) var choice: Bool?
    /// The one message that shows the "Turn on" card.
    private(set) var offeredAt: String?
    private(set) var installed: Set<String> = []
    private(set) var progress: [String: Progress] = [:]
    private(set) var failed: Set<String> = []
    /// The check after the download closed the app last time (shown instead of trying again by itself).
    private(set) var interrupted: Set<String> = []
    private let checkingKey = "chatSummaryModelChecking"
    @ObservationIgnored private var verifications: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var monitor: NWPathMonitor?
    @ObservationIgnored private var unmetered = true
    @ObservationIgnored private var retries = 0
    private let downloads = ModelBackgroundDownload.shared
    private var folder: URL { downloads.folder }
    private let pendingKey = "chatSummaryModelDownloading"
    /// The model asked for and not yet installed: it goes on after the app was closed.
    private var pending: String? {
        get { UserDefaults.standard.string(forKey: pendingKey) }
        set { UserDefaults.standard.set(newValue, forKey: pendingKey) }
    }
    private let preference = "localSummariesEnabled"

    var supported: Bool { engine == .gemma }
    var isOn: Bool { LocalSummaries.isOn(choice, engine: engine) }
    var gemma: Candidate? { candidates.first { $0.id == LocalSummaries.gemmaModel } }

    private init() {
        let memory = ProcessInfo.processInfo.physicalMemory
        #if targetEnvironment(simulator)
        let gpu = false
        #else
        let gpu = MTLCreateSystemDefaultDevice() != nil
        #endif
        var found = LocalSummaries.engine(coreAdvanced: AppleAdvancedModel.hasTier, memory: memory, gpu: gpu)
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-SHTestSummaryDownload") { found = .gemma }
        #endif
        engine = found
        if let url = Bundle.main.url(forResource: "SummaryModels", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let catalog = try? JSONDecoder().decode([Candidate].self, from: data) {
            candidates = catalog
        } else {
            candidates = []
        }
        removeRetiredFiles()
        installed = Set(candidates.filter { OfflineModelAsset.fileSize(destination($0)) == $0.asset.sizeBytes }.map(\.id))
        choice = UserDefaults.standard.object(forKey: preference) as? Bool
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-SHTestSummaryDownload") { choice = nil }
        #endif
        // The model picker of earlier builds: who had Gemma selected keeps summaries on.
        if let old = UserDefaults.standard.string(forKey: "chatSummaryModel") {
            if old == LocalSummaries.gemmaModel { setChoice(true) }
            UserDefaults.standard.removeObject(forKey: "chatSummaryModel")
        }
        if let id = pending, id != LocalSummaries.gemmaModel || !supported { pending = nil }
        // A check that never came back took the app with it: don't run it again on every launch.
        if let id = UserDefaults.standard.string(forKey: checkingKey) {
            UserDefaults.standard.removeObject(forKey: checkingKey)
            if !installed.contains(id) {
                if pending == id { pending = nil }
                failed.insert(id)
                interrupted.insert(id)
            }
        }
        downloads.connect { [weak self] event in self?.handle(event) }
        recover()
    }

    var selection: Selection? {
        guard supported, isOn, let candidate = gemma, installed.contains(candidate.id) else { return nil }
        return Selection(candidate: candidate, url: destination(candidate))
    }

    /// The switch in Settings and the card's two answers. Turning on fetches Gemma where it is needed.
    func turn(_ on: Bool) {
        setChoice(on)
        guard supported, let candidate = gemma else { return }
        if on { download(candidate, confirmed: true) }
        else if progress[candidate.id] != nil { cancel(candidate) }
    }

    /// True for the one message that shows the card.
    func offers(_ key: String, received: Bool, text: String) -> Bool {
        guard let candidate = gemma, progress.isEmpty, offeredAt == nil || offeredAt == key else { return false }
        return LocalSummaries.offers(engine: engine, choice: choice, installed: installed.contains(candidate.id),
                                     received: received, text: text)
    }

    func offered(_ key: String) { if offeredAt == nil { offeredAt = key } }

    private func setChoice(_ on: Bool) {
        choice = on
        UserDefaults.standard.set(on, forKey: preference)
    }

    /// Frees the space of models the app no longer offers (the Qwen ones), and of Gemma on a device
    /// that does not use it.
    private func removeRetiredFiles() {
        // Kept too while Apple's model is still getting ready.
        let wanted = engine == .gemma || (engine == .apple && !AppleAdvancedModel.available)
        let keep = wanted ? gemma?.asset.path ?? "" : ""
        downloads.cancelOthers(than: keep)
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where keep.isEmpty || !file.lastPathComponent.hasPrefix(keep) {
            try? FileManager.default.removeItem(at: file)
        }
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
        guard supported, progress.isEmpty, !installed.contains(id), confirmed || hasConsent(candidate) else { return }
        if confirmed { UserDefaults.standard.set(true, forKey: consentKey(candidate)) }
        progress[id] = Progress(fraction: 0, waitingForWiFi: false)
        failed.remove(id)
        interrupted.remove(id)
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-SHTestSummaryDownload") {
            show(candidate, bytes: candidate.asset.sizeBytes * 2 / 5)
            return
        }
        #endif
        // Only one at a time: an older unfinished request is given up.
        if let old = pending, old != id { downloads.cancel(candidates.first { $0.id == old }?.asset.path ?? "") }
        pending = id
        retries = 0
        // Everything already arrived (a check that was cut off): only check it, no second download.
        if OfflineModelAsset.fileSize(downloads.partial(candidate.asset.path)) == candidate.asset.sizeBytes {
            verify(candidate)
        } else {
            begin(candidate)
        }
    }

    func cancel(_ candidate: Candidate) {
        let id = candidate.id
        if pending == id { pending = nil }
        downloads.cancel(candidate.asset.path)
        verifications[id]?.cancel()
        progress[id] = nil
        stopMonitoring()
        activity(candidate, nil)
    }

    func hasPartial(_ candidate: Candidate) -> Bool {
        downloads.hasResumeData(candidate.asset.path)
            || FileManager.default.fileExists(atPath: downloads.partial(candidate.asset.path).path)
    }

    func remove(_ candidate: Candidate) {
        let id = candidate.id
        guard progress[id] == nil else { return }
        let file = destination(candidate)
        failed.remove(id)
        interrupted.remove(id)
        do {
            if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
        } catch { failed.insert(id) }
        downloads.discard(candidate.asset.path)
        if !FileManager.default.fileExists(atPath: file.path) {
            installed.remove(id)
            UserDefaults.standard.removeObject(forKey: consentKey(candidate))
            setChoice(false)
        }
    }

    /// The background launch's events are all delivered: let the system suspend the app again.
    func backgroundEventsFinished() {
        let running = Array(verifications.values)
        Task {
            for task in running { await task.value }
            downloads.takeCompletion()?()
        }
    }

    /// Pick up a download from before the app was suspended or closed.
    private func recover() {
        guard let id = pending, let candidate = candidates.first(where: { $0.id == id }) else { return }
        if !installed.contains(id) { progress[id] = Progress(fraction: 0, waitingForWiFi: false) }
        Task {
            // Events the system held for the app arrive first.
            try? await Task.sleep(for: .seconds(1))
            let path = candidate.asset.path
            let running = await downloads.running(path)
            guard pending == id, verifications[id] == nil else { return }
            switch ModelDownloadRecovery.decide(
                pending: true, installed: installed.contains(id), running: running,
                completeFile: OfflineModelAsset.fileSize(downloads.partial(path)) == candidate.asset.sizeBytes) {
            case .nothing:
                pending = nil
                progress[id] = nil
            case .attach: startMonitoring()
            case .verify: verify(candidate)
            case .restart: begin(candidate)
            }
        }
    }

    private func begin(_ candidate: Candidate) {
        var root = folder.appending(path: candidate.asset.path).deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? root.setResourceValues(values)
        show(candidate, bytes: 0)
        startMonitoring()
        downloads.start(path: candidate.asset.path, url: candidate.asset.url)
    }

    private func handle(_ event: ModelBackgroundDownload.Event) {
        let path = switch event {
        case .progress(let path, _), .waiting(let path), .received(let path), .failed(let path, _): path
        }
        guard let candidate = candidates.first(where: { $0.asset.path == path }), pending == candidate.id else { return }
        switch event {
        case .progress(_, let bytes): show(candidate, bytes: bytes)
        case .waiting: show(candidate, bytes: received(candidate), waiting: true)
        case .received: verify(candidate)
        case .failed(_, let cancelledBySystem):
            // Force-quitting cancels the transfer; other errors get two more tries from where it stopped.
            if cancelledBySystem { begin(candidate) }
            else if retries < 2 { retries += 1; begin(candidate) }
            else { fail(candidate) }
        }
    }

    private func verify(_ candidate: Candidate) {
        let id = candidate.id
        guard verifications[id] == nil else { return }
        stopMonitoring()
        progress[id] = Progress(fraction: 1, waitingForWiFi: false, verifying: true)
        activity(candidate, .verifying)
        let partial = downloads.partial(candidate.asset.path)
        let file = destination(candidate)
        let asset = candidate.asset
        UserDefaults.standard.set(id, forKey: checkingKey)
        verifications[id] = Task {
            defer {
                verifications[id] = nil
                UserDefaults.standard.removeObject(forKey: checkingKey)
            }
            do {
                try await Self.install(asset, from: partial, to: file)
                guard pending == id else { return }
                pending = nil
                progress[id] = nil
                installed.insert(id)
                activity(candidate, .done)
            } catch {
                if !Task.isCancelled, pending == id { fail(candidate) }
            }
        }
    }

    private func fail(_ candidate: Candidate) {
        pending = nil
        progress[candidate.id] = nil
        failed.insert(candidate.id)
        stopMonitoring()
        activity(candidate, .failed)
    }

    private func received(_ candidate: Candidate) -> Int64 {
        Int64((progress[candidate.id]?.fraction ?? 0) * Double(candidate.asset.sizeBytes))
    }

    private func show(_ candidate: Candidate, bytes: Int64, waiting: Bool = false) {
        let waiting = waiting || !unmetered
        // A restart from resume data reports zero first: keep what is shown.
        let bytes = max(bytes, received(candidate))
        progress[candidate.id] = Progress(fraction: Double(bytes) / Double(candidate.asset.sizeBytes), waitingForWiFi: waiting)
        activity(candidate, waiting ? .waiting : .downloading, bytes: bytes)
    }

    private func activity(_ candidate: Candidate, _ phase: ModelDownloadPhase?, bytes: Int64? = nil) {
        #if os(iOS)
        let size = candidate.asset.sizeBytes
        let status = phase.map {
            ModelDownloadStatus(phase: $0, received: bytes ?? ($0 == .failed ? 0 : size), total: size)
        }
        switch phase {
        case .downloading, .waiting, .verifying:
            if let status { ModelDownloadActivity.shared.update(model: candidate.name, status) }
        case .done, .failed, nil: ModelDownloadActivity.shared.end(status)
        }
        #endif
    }

    /// The session waits for Wi-Fi by itself; this only tells the screen why nothing moves.
    private func startMonitoring() {
        guard monitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let usable = path.status == .satisfied && !path.isExpensive && !path.isConstrained
            Task { @MainActor in
                guard let self, self.unmetered != usable else { return }
                self.unmetered = usable
                if let candidate = self.candidates.first(where: { $0.id == self.pending }), self.verifications.isEmpty {
                    self.show(candidate, bytes: self.received(candidate))
                }
            }
        }
        monitor.start(queue: DispatchQueue(label: "socialhub.summary-model-network"))
        self.monitor = monitor
    }

    private func stopMonitoring() {
        monitor?.cancel()
        monitor = nil
        unmetered = true
    }

    private func destination(_ candidate: Candidate) -> URL {
        folder.appending(path: candidate.asset.path)
    }

    /// Checksum, then an atomic move into place. A wrong file is deleted.
    private nonisolated static func install(_ asset: OfflineModelAsset, from partial: URL, to destination: URL) async throws {
        let manager = FileManager.default
        guard OfflineModelAsset.fileSize(partial) == asset.sizeBytes, try OfflineModelAsset.digest(partial) == asset.sha256 else {
            try? manager.removeItem(at: partial)
            throw OfflineModelAsset.TransferError.incomplete
        }
        try Task.checkCancellation()
        if manager.fileExists(atPath: destination.path) { _ = try manager.replaceItemAt(destination, withItemAt: partial) }
        else { try manager.moveItem(at: partial, to: destination) }
    }
}
