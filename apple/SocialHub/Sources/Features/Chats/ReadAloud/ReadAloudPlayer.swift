// Web counterpart: read-aloud/player.ts.
import AVFoundation
import Observation
import SocialHubKit

@MainActor @Observable
final class ReadAloudPlayer {
    struct Request {
        let chat: String
        let ids: [String]
        let message: (String) -> Message?
        let failed: () -> Void
    }

    struct Download: Equatable {
        var bytes: Int64 = 0
        var total: Int64
        var speed: Double = 0
        var waiting = false
        var fraction: Double { min(1, Double(bytes) / Double(total)) }
    }

    enum ModelState: Equatable { case missing, downloading(Download), ready, removing }
    private static let consentKey = "read-aloud-model-consent"
    #if DEBUG
    private let testing = ProcessInfo.processInfo.arguments.contains("-SHTestReadAloudDownload")
    #else
    private let testing = false
    #endif

    static let shared = ReadAloudPlayer()
    private let model = try? ReadAloudModel()
    private let runtime = ReadAloudRuntime()
    private var downloadTask: Task<Void, Never>?
    private var playbackTask: Task<Void, Never>?
    private var player: AVAudioPlayer?
    private var queued: Request?
    private var generation = 0
    private var speedSample = (bytes: Int64(0), time: TimeInterval.zero)
    private var errorTarget: (chat: String, message: String)?
    private(set) var details = false
    private(set) var currentChat: String?
    private(set) var currentMessage: String?
    private(set) var confirmation = false
    private(set) var state: ModelState
    private(set) var error: String?
    var requestingChat: String? { queued?.chat }
    var requestingMessage: String? { queued?.ids.first }
    var download: Download? {
        guard case .downloading(let progress) = state else { return nil }
        return progress
    }
    var blocked: Bool { download != nil || state == .removing }

    func errorFor(chat: String, message: String) -> String? {
        errorTarget?.chat == chat && errorTarget?.message == message ? error : nil
    }

    private init() {
        state = testing || model?.installed == nil ? .missing : .ready
    }

    func request(_ request: Request) {
        guard !request.ids.isEmpty, !blocked else { return }
        stop()
        queued = request
        switch state {
        case .ready: startQueued()
        case .missing: askToDownload()
        case .downloading: break
        case .removing: queued = nil
        }
    }

    func askToDownload() {
        guard state == .missing else { return }
        error = nil
        errorTarget = nil
        if !testing && UserDefaults.standard.bool(forKey: Self.consentKey) { beginDownload() }
        else { confirmation = true }
    }

    func dismissDownload() {
        guard confirmation else { return }
        confirmation = false
        queued = nil
    }

    func confirmDownload() {
        guard confirmation else { return }
        confirmation = false
        if !testing { UserDefaults.standard.set(true, forKey: Self.consentKey) }
        beginDownload()
    }

    private func beginDownload() {
        guard state == .missing else { return }
        guard let model else { failDownload(L10n.Voice.speechUnavailable); return }
        error = nil
        errorTarget = nil
        speedSample = (0, ProcessInfo.processInfo.systemUptime)
        state = .downloading(Download(total: model.total))
        if testing {
            state = .downloading(Download(bytes: 176_400_000, total: model.total, speed: 4_300_000))
            return
        }
        downloadTask = Task { [weak self] in
            do {
                let work = Task.detached(priority: .utility) {
                    try await model.download { [weak self] bytes, waiting in
                        Task { @MainActor in self?.recordProgress(bytes, waiting: waiting) }
                    }
                }
                _ = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
                try Task.checkCancellation()
                guard let self else { return }
                self.details = false
                self.state = .ready
                self.startQueued()
            } catch {
                guard let self else { return }
                self.state = model.installed == nil ? .missing : .ready
                self.details = false
                if !Task.isCancelled { self.failDownload(L10n.Voice.speechDownloadFailed) }
                self.queued = nil
            }
            self?.downloadTask = nil
        }
    }

    private func failDownload(_ message: String) {
        if let queued, let first = queued.ids.first { errorTarget = (queued.chat, first) }
        error = message
        queued = nil
    }

    private func recordProgress(_ bytes: Int64, waiting: Bool) {
        guard var progress = download else { return }
        progress.bytes = min(progress.total, max(progress.bytes, bytes))
        progress.waiting = waiting
        let now = ProcessInfo.processInfo.systemUptime
        let elapsed = now - speedSample.time
        if waiting {
            progress.speed = 0
            speedSample = (progress.bytes, now)
        } else if elapsed >= 0.65 {
            let instant = Double(progress.bytes - speedSample.bytes) / elapsed
            progress.speed = progress.speed > 0 ? 0.6 * progress.speed + 0.4 * instant : instant
            speedSample = (progress.bytes, now)
        }
        state = .downloading(progress)
    }

    func showDownloadDetails() {
        guard download != nil else { return }
        details = true
    }

    func hideDownloadDetails() { details = false }

    func cancelDownload() {
        queued = nil
        details = false
        downloadTask?.cancel()
        if testing { state = .missing }
    }

    func remove() async {
        guard state == .ready, let model else { return }
        stop()
        state = .removing
        error = nil
        await runtime.unload()
        do {
            try model.remove()
            state = .missing
        } catch {
            state = .ready
            self.error = L10n.Voice.speechRemoveFailed
        }
    }

    func leave(_ chat: String) {
        if currentChat == chat { stop() }
        if queued?.chat == chat {
            if download != nil { hideDownloadDetails() }
            else { dismissDownload() }
        }
    }

    func stop() {
        generation += 1
        playbackTask?.cancel()
        playbackTask = nil
        VoicePlaybackModel.shared.cancelSequence()
        player?.stop()
        player = nil
        currentChat = nil
        currentMessage = nil
        if download == nil { queued = nil }
    }

    private func startQueued() {
        guard let request = queued, let directory = model?.installed else { return }
        queued = nil
        error = nil
        errorTarget = nil
        if let voice = VoicePlaybackModel.shared.current { VoicePlaybackModel.shared.paused(voice) }
        currentChat = request.chat
        currentMessage = request.ids.first
        let id = generation
        playbackTask = Task { [weak self] in
            guard let self else { return }
            defer { if self.generation == id { self.stop() } }
            do {
                for messageID in request.ids {
                    try Task.checkCancellation()
                    guard let message = request.message(messageID), let content = ReadAloud.content(message) else { continue }
                    self.currentMessage = messageID
                    switch content {
                    case .voice(let indices):
                        for index in indices {
                            try Task.checkCancellation()
                            let slot = VoiceSlot(chatId: request.chat, messageId: messageID, index: index)
                            guard await VoicePlaybackModel.shared.playInSequence(slot) else { return }
                        }
                    case .speech(let text):
                        for chunk in ReadAloud.chunks(text) {
                            let speech = try await self.runtime.synthesize(chunk, from: directory)
                            try Task.checkCancellation()
                            guard request.message(messageID).flatMap({ ReadAloud.text($0) }) == text else { break }
                            await AudioSessionGate.prepare(.voice)
                            try Task.checkCancellation()
                            let player = try AVAudioPlayer(data: speech)
                            self.player = player
                            guard player.play() else { throw ReadAloudModel.ModelError.unavailable }
                            while player.isPlaying {
                                try await Task.sleep(for: .milliseconds(100))
                                if request.message(messageID).flatMap({ ReadAloud.text($0) }) != text {
                                    player.stop()
                                    break
                                }
                            }
                            self.player = nil
                        }
                    }
                }
            } catch {
                if !Task.isCancelled { request.failed() }
            }
        }
    }
}
