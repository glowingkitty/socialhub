// Native Supertonic read-aloud. Web uses its local browser speech capability.
import AVFoundation
#if os(iOS)
import UIKit
#endif
import Observation
import SocialHubKit

@MainActor @Observable
final class ReadAloudPlayer {
    struct Request {
        let chat: String
        let first: String
        let unreadEnd: ReadAloud.UnreadEnd?
        let recordingsOnly: Bool
        let messages: () -> [Message]
        let confirmMessage: (String) async -> Message?
        let following: (String) async throws -> [Message]
        let sender: (Message) -> String
        let voices: () -> [String: ReadAloud.Voice]
        let voiceData: (Message, Int) async throws -> Data
        let failed: () -> Void

        func message(_ id: String) -> Message? { messages().first { $0.id == id } }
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
    private static let testPlayback = ProcessInfo.processInfo.arguments.contains("-SHTestReadAloudPlayback")
    #else
    private let testing = false
    private static let testPlayback = false
    #endif

    static let shared = ReadAloudPlayer()
    private let model = try? ReadAloudModel()
    private let runtime = ReadAloudRuntime()
    private var installedDirectory: URL? {
        Self.testPlayback ? FileManager.default.temporaryDirectory : model?.installed
    }
    private var downloadTask: Task<Void, Never>?
    private var playbackTask: Task<Void, Never>?
    private var player: AVAudioPlayer?
    private var finish: VoicePlayerFinish?
    private var prepared: Task<Data?, Error>?
    private var request: Request?
    private var clips: [ReadAloud.Clip] = []
    private var spokenPage: [String: Message] = [:]
    private var pageCursor: String?

    private var voices: [String: ReadAloud.Voice] = [:]
    private var index = 0
    private var transport = ReadAloud.Transport()
    private var resumeTask: Task<Void, Never>?
    private var sessionRequested = false
    private let controls = PlaybackSystemControls()
    private var clipCompletion: CheckedContinuation<Bool?, Never>?
    private var progressTask: Task<Void, Never>?
    #if os(iOS)
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    #endif
    private var queued: Request?
    private var generation = 0
    private var speedSample = (bytes: Int64(0), time: TimeInterval.zero)
    private var errorTarget: (chat: String, message: String)?
    struct SpokenProgress: Equatable {
        let text: String
        let offset: Int
    }
    private(set) var progressChat: String?
    private(set) var spoken: [String: SpokenProgress] = [:]
    private(set) var voiceTimes: [VoiceSlot: Double] = [:]

    func interruptForVoice(_ slot: VoiceSlot) {
        stop()
        voiceTimes.removeValue(forKey: slot)
    }

    func setVoiceRate(_ rate: Float, for slot: VoiceSlot) {
        guard currentVoice == slot else { return }
        player?.rate = rate
        updateNowPlaying()
    }

    func forgetVoiceTime(_ slot: VoiceSlot) {
        voiceTimes.removeValue(forKey: slot)
    }

    private var callActive = false
    private var pausedForCall = false
    private(set) var details = false
    private(set) var currentChat: String?
    private(set) var currentMessage: String?
    var currentVoice: VoiceSlot? {
        guard let currentChat, clips.indices.contains(index),
              case .voice(let attachment) = clips[index].source else { return nil }
        return VoiceSlot(chatId: currentChat, messageId: clips[index].messageID, index: attachment)
    }
    private(set) var confirmation = false
    private(set) var state: ModelState
    private(set) var error: String?
    var isPaused: Bool { transport.paused }
    var requestingChat: String? { queued?.chat }
    var download: Download? {
        guard case .downloading(let progress) = state else { return nil }
        return progress
    }
    var blocked: Bool { download != nil || state == .removing }

    func errorFor(chat: String) -> String? {
        errorTarget?.chat == chat ? error : nil
    }

    private init() {
        state = !Self.testPlayback && (testing || model?.installed == nil) ? .missing : .ready
        #if os(iOS)
        observeAudioSession()
        #endif
    }

    func request(_ request: Request) {
        guard !blocked else { return }
        stop()
        queued = request
        switch state {
        case .ready: startQueued()
        case .missing:
            if request.recordingsOnly { startQueued() } else { askToDownload() }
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
        if progressChat == chat {
            progressChat = nil
            spoken.removeAll()
            voiceTimes.removeAll()
        }
        if queued?.chat == chat {
            if download != nil { hideDownloadDetails() }
            else { dismissDownload() }
        }
    }

    func stop() {
        cancelPlayback()
        controls.clear()
        if sessionRequested {
            sessionRequested = false
            AudioSessionGate.release(.readAloud)
        }
        request = nil
        clips.removeAll()
        spokenPage.removeAll()
        pageCursor = nil
        voices.removeAll()
        transport = .init()
        pausedForCall = false
        currentChat = nil
        currentMessage = nil
        if download == nil { queued = nil }
    }

    private func cancelPlayback() {
        generation += 1
        playbackTask?.cancel()
        playbackTask = nil
        resumeTask?.cancel()
        resumeTask = nil
        prepared?.cancel()
        prepared = nil
        finish?.done = nil
        finish = nil
        progressTask?.cancel()
        progressTask = nil
        resolveClip(nil)
        player?.stop()
        player = nil
        endPreparation()
    }

    private func startQueued() {
        guard let request = queued else { return }
        let directory = installedDirectory
        guard directory != nil || request.recordingsOnly else { return }
        queued = nil
        error = nil
        errorTarget = nil
        if VoicePlaybackModel.shared.active != nil { VoicePlaybackModel.shared.stopAll() }
        guard let first = request.message(request.first) else { return }
        spokenPage = [first.id: first]
        append([first], for: request)
        self.request = request
        if callActive {
            pausedForCall = true
            transport.pause()
        }
        voices = request.voices()
        progressChat = request.chat
        spoken.removeAll()
        voiceTimes.removeAll()
        currentChat = request.chat
        attachRemoteCommands()
        play(from: 0, directory: directory)
    }

    private func append(_ page: [Message], for request: Request) {
        if let end = request.unreadEnd {
            let batch = end.clips(in: page)
            clips.append(contentsOf: batch.clips)
            pageCursor = batch.reachedEnd ? nil : page.last?.id
        } else {
            clips.append(contentsOf: page.flatMap(ReadAloud.clips))
            pageCursor = page.last?.id
        }
    }

    private func playbackMessage(_ id: String) -> Message? {
        request?.message(id) ?? spokenPage[id]
    }

    private func confirmedMessage(_ id: String, request: Request) async -> Message? {
        if let message = request.message(id), message.details?.expiry == nil { return message }
        // A retained playback page can outlive a deletion, view-once close or account change.
        let current = await request.confirmMessage(id)
        spokenPage[id] = current
        return current
    }

    private func available(_ clip: ReadAloud.Clip) -> Bool {
        playbackMessage(clip.messageID).map { clip.matches($0) } == true
    }

    private func prepare(_ clip: ReadAloud.Clip, directory: URL?, request: Request) -> Task<Data?, Error> {
        let voice = voices[clip.authorID] ?? .fallback
        return Task {
            try Task.checkCancellation()
            guard let message = await confirmedMessage(clip.messageID, request: request), clip.matches(message) else { return nil }
            switch clip.source {
            case .speech(let text):
                let data: Data
                #if DEBUG
                if Self.testPlayback {
                    data = try ReadAloudRuntime.testClip()
                    return data
                }
                #endif
                guard let directory else { throw ReadAloudModel.ModelError.unavailable }
                data = try await runtime.synthesize(text, voice: voice, from: directory)
                return data
            case .voice(let attachment):
                // The existing loader enforces media consent, expiry and availability.
                // Long pauses were already shortened on the sender's device (docs/specs/chat-files.md "Pauses").
                return try? await request.voiceData(message, attachment)
            }
        }
    }

    private func play(from start: Int, directory: URL?) {
        guard let request else { return }
        cancelPlayback()
        index = start
        if clips.indices.contains(start) { currentMessage = clips[start].messageID }
        updateNowPlaying()
        let id = generation
        beginPreparation()
        playbackTask = Task { [weak self] in
            guard let self else { return }
            defer { if generation == id { stop() } }
            do {
                var next = start
                while true {
                    try Task.checkCancellation()
                    if next >= clips.count {
                        guard let cursor = pageCursor else { break }
                        let page = try await request.following(cursor)
                        try Task.checkCancellation()
                        guard let last = page.last?.id, last != cursor else { break }
                        spokenPage = Dictionary(uniqueKeysWithValues: page.map { ($0.id, $0) })
                        append(page, for: request)
                        continue
                    }
                    let position = next
                    next += 1
                    index = position
                    let clip = clips[position]
                    currentMessage = clip.messageID
                    if position == start || clips[position - 1].messageID != clip.messageID {
                        switch clip.content {
                        case .speech(let text):
                            spoken[clip.messageID] = SpokenProgress(text: text, offset: 0)
                        case .voice(let indices):
                            for index in indices {
                                voiceTimes.removeValue(forKey: VoiceSlot(chatId: request.chat, messageId: clip.messageID, index: index))
                            }
                        }
                    }
                    updateNowPlaying()
                    let work = prepared ?? prepare(clip, directory: directory, request: request)
                    prepared = work
                    let data = try await work.value
                    try Task.checkCancellation()
                    prepared = nil
                    guard let data, let current = await confirmedMessage(clip.messageID, request: request), clip.matches(current) else { continue }
                    let slot = currentVoice
                    let report = progressReporter(for: clip, chat: request.chat)
                    let ready = try AVAudioPlayer(data: data)
                    if let slot {
                        ready.enableRate = true
                        ready.rate = VoicePlaybackModel.shared.rate(for: slot)
                    }
                    let completion = VoicePlayerFinish()
                    ready.delegate = completion
                    finish = completion
                    player = ready
                    if position + 1 < clips.count {
                        prepared = prepare(clips[position + 1], directory: directory, request: request)
                    }
                    let timings = slot.flatMap { slot in
                        playbackMessage(slot.messageId).map { message in
                            Task<Void, Never> { await TranscriptStore.shared.prepareTiming(message, slot.index, audio: data) }
                        }
                    }
                    // Register completion before starting the player even for very short recordings.
                    let completed: Bool?
                    do {
                        defer { timings?.cancel() }
                        completed = try await playClip(ready, clip: clip, completion: completion, report: report)
                    }
                    try Task.checkCancellation()
                    if completed == true { report(.infinity, ready.duration) }
                    if completed == false { throw ReadAloudModel.ModelError.unavailable }
                    beginPreparation()
                    completion.done = nil
                    ready.stop()
                    player = nil
                    finish = nil
                }
            } catch {
                if !Task.isCancelled { request.failed() }
            }
        }
    }

    private func resolveClip(_ result: Bool?) {
        let pending = clipCompletion
        clipCompletion = nil
        pending?.resume(returning: result)
    }

    private func playClip(_ ready: AVAudioPlayer, clip: ReadAloud.Clip, completion: VoicePlayerFinish,
                          report: @escaping (Double, Double) -> Void) async throws -> Bool? {
        let id = generation
        var failure: Error?
        let result = await withCheckedContinuation { continuation in
            clipCompletion = continuation
            completion.done = { [weak self] succeeded in
                guard let self, self.generation == id else { return }
                self.beginPreparation()
                self.resolveClip(succeeded)
            }
            progressTask = Task { [weak self] in
                guard let self else { return }
                do {
                    if !self.transport.paused { try await self.startAudio(ready, clip: clip) }
                    try Task.checkCancellation()
                    guard self.generation == id else { return }
                    self.endPreparation()
                    self.updateNowPlaying()
                    // Progress and expiry checks do not advance the playback queue.
                    while !Task.isCancelled {
                        guard self.available(clip) else {
                            self.beginPreparation()
                            ready.stop()
                            self.resolveClip(nil)
                            return
                        }
                        report(ready.currentTime, ready.duration)
                        if ready.isPlaying, (ready.duration - ready.currentTime) / Double(ready.rate) < 1 { self.beginPreparation() }
                        try await Task.sleep(for: .milliseconds(50))
                    }
                } catch {
                    guard !Task.isCancelled, self.generation == id else { return }
                    failure = error
                    self.resolveClip(false)
                }
            }
        }
        // A superseded clip must not cancel the next clip's progress task.
        if generation == id {
            progressTask?.cancel()
            progressTask = nil
        }
        if let failure { throw failure }
        return result
    }

    private func progressReporter(for clip: ReadAloud.Clip, chat: String) -> (Double, Double) -> Void {
        switch (clip.source, clip.content) {
        case (.speech(let part), .speech(let text)):
            let prior = spoken[clip.messageID]?.offset ?? 0
            let searchStart = text.index(text.startIndex, offsetBy: prior)
            let start = text.range(of: part, range: searchStart..<text.endIndex)?.lowerBound ?? searchStart
            let offset = text.distance(from: text.startIndex, to: start)
            let ends = SpokenWord.wordEnds(in: part)
            return { [weak self] time, duration in
                let end = SpokenWord.estimatedOffset(ends, at: time, duration: duration)
                guard let self, end > 0 else { return }
                let progress = SpokenProgress(text: text, offset: offset + end)
                if spoken[clip.messageID] != progress { spoken[clip.messageID] = progress }
            }
        case (.voice(let index), _):
            let slot = VoiceSlot(chatId: chat, messageId: clip.messageID, index: index)
            return { [weak self] time, _ in
                guard let self, voiceTimes[slot] != time else { return }
                voiceTimes[slot] = time
            }
        default:
            return { _, _ in }
        }
    }

    private func startAudio(_ player: AVAudioPlayer, clip: ReadAloud.Clip) async throws {
        if !sessionRequested {
            sessionRequested = true
            let id = generation
            do { try await AudioSessionGate.activate(.readAloud) }
            catch {
                if generation == id { sessionRequested = false }
                throw error
            }
        }
        try Task.checkCancellation()
        guard self.player === player, !transport.paused, available(clip) else { return }
        guard player.play() else { throw ReadAloudModel.ModelError.unavailable }
    }

    // MARK: Mini-player (Marco, 15 Dec 2026): reading goes on when you leave the chat.

    /// The person whose message is being read, for the mini-player.
    var speakingSender: (id: String, name: String)? {
        guard let request, let currentMessage, let message = playbackMessage(currentMessage) else { return nil }
        return (message.authorId, request.sender(message))
    }
    /// How far through the messages being read (0...1).
    var progress: Double {
        guard !clips.isEmpty else { return 0 }
        let within = player.map { $0.duration > 0 ? min(1, $0.currentTime / $0.duration) : 0 } ?? 0
        return min(1, (Double(index) + within) / Double(clips.count))
    }
    func pauseFromMiniPlayer() { pause() }
    func togglePause() { if transport.paused { resume() } else { pause() } }

    func setCallActive(_ active: Bool) {
        callActive = active
        if active, request != nil, !transport.paused {
            pausedForCall = true
            transport.pause()
            suspendAudio()
        } else if !active, pausedForCall {
            resume()
        }
    }

    private func pause() {
        guard request != nil else { return }
        pausedForCall = false
        transport.pause()
        suspendAudio()
    }

    private func suspendAudio() {
        if player != nil { endPreparation() }
        player?.pause()
        updateNowPlaying()
    }

    func resume() {
        guard request != nil, transport.paused, !callActive else { return }
        pausedForCall = false
        transport.resume()
        updateNowPlaying()
        guard let player else { return }
        let clip = clips[index]
        resumeTask?.cancel()
        resumeTask = Task {
            do {
                try await startAudio(player, clip: clip)
                updateNowPlaying()
            } catch {
                guard !Task.isCancelled else { return }
                pause()
            }
        }
    }

    private func adjacent(_ forward: Bool) -> Int? {
        ReadAloud.adjacentMessage(in: clips, at: index, forward: forward, available: available)
    }

    func canSkip(_ forward: Bool) -> Bool {
        !callActive && (adjacent(forward) != nil || (forward && pageCursor != nil))
    }

    func skip(_ forward: Bool) {
        guard canSkip(forward) else { return }
        play(from: adjacent(forward) ?? clips.count, directory: installedDirectory)
    }

    private func attachRemoteCommands() {
        controls.claim(play: { [weak self] in self?.resume() },
                       pause: { [weak self] in self?.pause() },
                       toggle: { [weak self] in self?.togglePause() },
                       next: { [weak self] in self?.skip(true) },
                       previous: { [weak self] in self?.skip(false) },
                       onReplaced: { [weak self] in self?.stop() })
    }

    private func updateNowPlaying() {
        guard let request, let currentMessage, let message = playbackMessage(currentMessage) else { return }
        controls.publish(title: request.sender(message), rate: player?.isPlaying == true ? Double(player?.rate ?? 1) : 0,
                         elapsed: player?.currentTime, duration: player?.duration,
                         next: adjacent(true) != nil, previous: adjacent(false) != nil)
    }

    private func beginPreparation() {
        #if os(iOS)
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Read-aloud audio") { [weak self] in
            self?.stop()
        }
        #endif
    }

    private func endPreparation() {
        #if os(iOS)
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
        #endif
    }

    #if os(iOS)
    private func observeAudioSession() {
        // This player is an app-lifetime singleton.
        let center = NotificationCenter.default
        _ = center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let options = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            MainActor.assumeIsolated {
                guard let self, self.request != nil else { return }
                if type == AVAudioSession.InterruptionType.began.rawValue {
                    self.sessionRequested = false
                    self.transport.interruptionBegan()
                    if self.player != nil { self.endPreparation() }
                    self.player?.pause()
                    self.updateNowPlaying()
                } else if type == AVAudioSession.InterruptionType.ended.rawValue,
                          self.transport.interruptionEnded(shouldResume: AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume)) {
                    self.resume()
                }
            }
        }
        _ = center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            guard reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
            MainActor.assumeIsolated { self?.stop() }
        }
    }
    #endif
}
