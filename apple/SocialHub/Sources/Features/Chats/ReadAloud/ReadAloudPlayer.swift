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

    enum ModelState: Equatable { case missing, downloading(Double), ready, removing }

    static let shared = ReadAloudPlayer()
    private let model = try? ReadAloudModel()
    private let runtime = ReadAloudRuntime()
    private var downloadTask: Task<Void, Never>?
    private var playbackTask: Task<Void, Never>?
    private var player: AVAudioPlayer?
    private var queued: Request?
    private var generation = 0
    private(set) var currentChat: String?
    private(set) var currentMessage: String?
    private(set) var confirmation = false
    private(set) var state: ModelState
    private(set) var error: String?
    var requestingChat: String? { queued?.chat }
    var requestingMessage: String? { queued?.ids.first }

    private init() { state = model?.installed == nil ? .missing : .ready }

    func request(_ request: Request) {
        guard !request.ids.isEmpty else { return }
        stop()
        queued = request
        switch state {
        case .ready: startQueued()
        case .missing: confirmation = true
        case .downloading: break
        case .removing: queued = nil
        }
    }

    func askToDownload() {
        guard state == .missing else { return }
        confirmation = true
    }

    func dismissDownload() {
        confirmation = false
        queued = nil
    }

    func confirmDownload() {
        confirmation = false
        guard state == .missing else { return }
        guard let model else { error = L10n.Voice.speechUnavailable; queued = nil; return }
        error = nil
        state = .downloading(0)
        downloadTask = Task { [weak self] in
            do {
                let work = Task.detached(priority: .utility) {
                    try await model.download { [weak self] share in
                        await self?.recordProgress(share)
                    }
                }
                _ = try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
                guard let self, !Task.isCancelled else { return }
                self.state = .ready
                self.startQueued()
            } catch {
                guard let self else { return }
                self.state = model.installed == nil ? .missing : .ready
                self.queued = nil
                if !Task.isCancelled { self.error = L10n.Voice.speechDownloadFailed }
            }
            self?.downloadTask = nil
        }
    }

    private func recordProgress(_ share: Double) {
        if case .downloading(let current) = state { state = .downloading(min(1, max(current, share))) }
    }

    func cancelDownload() {
        queued = nil
        downloadTask?.cancel()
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
        if queued?.chat == chat { dismissDownload() }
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
        queued = nil
    }

    private func startQueued() {
        guard let request = queued, let directory = model?.installed else { return }
        queued = nil
        error = nil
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
