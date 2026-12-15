// Web counterpart: frontend/src/lib/voice-playback.ts.
import AVFoundation
import Observation
import SocialHubKit
#if os(iOS)
import UIKit
#endif

/// The app owns the active audio and queue even when no message bubble is on screen.
@MainActor @Observable
final class VoicePlaybackModel {
    static let shared = VoicePlaybackModel()
    private(set) var current: VoiceSlot?
    /// Paused from the mini-player (or the lock screen): kept to be resumed (Marco, 15 Dec 2026).
    private(set) var held: VoiceSlot?
    /// Chats whose messages are on screen: the mini-player shows only outside the playing chat.
    private(set) var shownChats: [String] = []
    /// The mini-player was tapped: the chat opens at this message.
    var pendingJump: VoiceSlot?
    private(set) var lastFinished: VoiceSlot?
    private var player: AVAudioPlayer?
    private var errors: [VoiceSlot: String] = [:]
    private var rates: [VoiceSlot: Float] = [:]
    private var finish: VoicePlayerFinish?
    private var starting: Task<Void, Never>?
    private struct Prepared: Sendable {
        let audio: Data
        let attachment: ChatMedia
    }
    private var preparing: Task<Prepared, Error>?
    private var preparingSlot: VoiceSlot?
    private var monitoring: Task<Void, Never>?
    private let controls = PlaybackSystemControls()
    private var generation = 0
    private var requestedSession = false
    #if os(iOS)
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    #endif

    private init() {
        #if os(iOS)
        let center = NotificationCenter.default
        _ = center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard type == AVAudioSession.InterruptionType.began.rawValue else { return }
            MainActor.assumeIsolated { self?.stop() }
        }
        _ = center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            guard reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
            MainActor.assumeIsolated { self?.stop() }
        }
        #endif
    }

    func player(for slot: VoiceSlot) -> AVAudioPlayer? { current == slot ? player : nil }
    func failure(for slot: VoiceSlot) -> String? { errors[slot] }
    func rate(for slot: VoiceSlot) -> Float { rates[slot] ?? 1 }
    func setRate(_ rate: Float, for slot: VoiceSlot) {
        rates[slot] = rate
        player(for: slot)?.rate = rate
        ReadAloudPlayer.shared.setVoiceRate(rate, for: slot)
        publish()
    }
    func seek(_ time: Double, in slot: VoiceSlot) {
        player(for: slot)?.currentTime = time
        publish()
    }

    func play(_ slot: VoiceSlot, in chat: Conversation, model: AppModel, at time: Double, rate: Float) {
        stop()
        ReadAloudPlayer.shared.interruptForVoice(slot)
        errors[slot] = nil
        rates[slot] = rate
        lastFinished = nil
        controls.claim(play: { [weak self] in self?.resumeHeld() }, pause: { [weak self] in self?.pauseHeld() },
                       toggle: { [weak self] in self?.togglePlayback() }, onReplaced: { [weak self] in self?.stop() })
        beginPreparation()
        start(slot, in: chat, model: model, at: time, automatic: false)
    }

    func paused(_ slot: VoiceSlot) { if current == slot { stop() } }

    func stopAll() { stop() }

    // MARK: App-wide playback (Marco, 15 Dec 2026): leaving the chat never stops it.

    /// The slot the mini-player shows: playing, or paused from the mini-player.
    var active: VoiceSlot? { current ?? held }
    var isPlaying: Bool { current != nil && player?.isPlaying == true }
    var senderName: String? { sender }
    private(set) var senderId: String?
    var elapsed: Double { player?.currentTime ?? 0 }
    var duration: Double { player?.duration ?? 0 }

    func pauseHeld() {
        guard let slot = current, let player else { return }
        player.pause()
        held = slot
        current = nil
        endPreparation()
        publish()
    }

    func resumeHeld() {
        guard current == nil, let slot = held, let player else { return }
        current = slot
        held = nil
        ReadAloudPlayer.shared.interruptForVoice(slot)
        _ = player.play()
        publish()
    }

    func togglePlayback() { if current != nil { pauseHeld() } else { resumeHeld() } }

    /// Stop from the mini-player: nothing plays and the mini-player goes away.
    func stopHeld() { stop() }

    /// This chat's messages are on screen until `hiding` runs.
    func showing(_ chat: String) { shownChats.append(chat) }
    func hiding(_ chat: String) {
        if let at = shownChats.firstIndex(of: chat) { shownChats.remove(at: at) }
    }

    private func stop() {
        generation += 1
        starting?.cancel()
        starting = nil
        preparing?.cancel()
        preparing = nil
        preparingSlot = nil
        monitoring?.cancel()
        monitoring = nil
        finish?.done = nil
        finish = nil
        player?.stop()
        player = nil
        current = nil
        held = nil
        sender = nil
        senderId = nil
        controls.clear()
        if requestedSession {
            requestedSession = false
            AudioSessionGate.release(.voice)
        }
        endPreparation()
    }

    private var sender: String?

    private func message(_ slot: VoiceSlot, in chat: Conversation) -> Message? {
        guard let message = chat.messages.first(where: { $0.id == slot.messageId }),
              case .voice(let indices) = ReadAloud.content(message), indices.contains(slot.index) else { return nil }
        return message
    }

    private func load(_ slot: VoiceSlot, chat: Conversation, model: AppModel, automatic: Bool) async throws -> Prepared {
        guard let latest = model.conversation(chat.id), let message = message(slot, in: latest),
              let attachment = message.media?[safe: slot.index],
              !automatic || !CommunityReviewPolicy.protects(latest, message) else {
            throw URLError(.resourceUnavailable)
        }
        let data = try await model.chatMediaData(latest, message, index: slot.index, part: .full)
        // Long pauses were already shortened on the sender's device (docs/specs/chat-files.md "Pauses").
        return Prepared(audio: data, attachment: attachment)
    }

    private func start(_ slot: VoiceSlot, in chat: Conversation, model: AppModel, at time: Double, automatic: Bool) {
        finish?.done = nil
        finish = nil
        monitoring?.cancel()
        monitoring = nil
        player = nil
        current = slot
        guard let latest = model.conversation(chat.id), let message = message(slot, in: latest) else { stop(); return }
        sender = model.person(message.authorId)?.name ?? chat.title
        senderId = message.authorId
        publish()

        let id = generation
        let prefetched = preparingSlot == slot ? preparing : nil
        if prefetched == nil { preparing?.cancel() }
        preparing = nil
        preparingSlot = nil
        starting = Task { [weak self, weak model] in
            guard let self, let model else { return }
            do {
                let audio: Prepared
                if let prefetched {
                    audio = try await withTaskCancellationHandler { try await prefetched.value } onCancel: { prefetched.cancel() }
                } else {
                    audio = try await self.load(slot, chat: chat, model: model, automatic: automatic)
                }
                try Task.checkCancellation()
                guard self.generation == id, self.current == slot else { return }
                let ready = try AVAudioPlayer(data: audio.audio)
                let delegate = VoicePlayerFinish()
                delegate.done = { [weak self, weak model] succeeded in
                    guard let self, self.generation == id, self.current == slot else { return }
                    guard succeeded, let model else { self.stop(); return }
                    self.lastFinished = slot
                    guard let next = model.conversation(chat.id).flatMap({ VoicePlaybackRule.next(in: $0.messages, after: slot) }) else {
                        self.stop()
                        return
                    }
                    self.beginPreparation()
                    self.start(next, in: chat, model: model, at: 0, automatic: true)
                }
                ready.delegate = delegate
                ready.enableRate = true
                ready.rate = self.rates[slot] ?? 1
                ready.currentTime = min(time, ready.duration)
                if !self.requestedSession {
                    self.requestedSession = true
                    try await AudioSessionGate.activate(.voice)
                }
                try Task.checkCancellation()
                guard self.generation == id, self.current == slot else { return }
                guard let current = model.conversation(chat.id).flatMap({ self.message(slot, in: $0) }),
                      current.media?[safe: slot.index] == audio.attachment else { self.stop(); return }
                self.finish = delegate
                self.player = ready
                guard ready.play() else { throw URLError(.cannotDecodeContentData) }
                self.endPreparation()
                self.publish()
                if let next = VoicePlaybackRule.next(in: latest.messages, after: slot) {
                    self.preparingSlot = next
                    self.preparing = Task { try await self.load(next, chat: chat, model: model, automatic: true) }
                }
                self.monitor(ready, slot: slot, attachment: audio.attachment, model: model)
                await TranscriptStore.shared.prepareTiming(message, slot.index, audio: audio.audio)
            } catch {
                guard !Task.isCancelled, self.generation == id, self.current == slot else { return }
                self.stop()
                let state = await ChatMediaTile.state(for: error, chat: chat, message: message, index: slot.index, model: model)
                self.errors[slot] = state
                if !automatic && !["expired", "unavailable", "requested", "tap"].contains(state) {
                    model.notify(L10n.Voice.playbackFailedDevice)
                }
            }
        }
    }

    private func monitor(_ ready: AVAudioPlayer, slot: VoiceSlot, attachment: ChatMedia, model: AppModel) {
        monitoring = Task { [weak self, weak model] in
            while !Task.isCancelled, let self, let model, self.player === ready {
                guard let current = model.conversation(slot.chatId).flatMap({ self.message(slot, in: $0) }),
                      current.media?[safe: slot.index] == attachment else {
                    self.stop()
                    return
                }
                if ready.isPlaying, (ready.duration - ready.currentTime) / Double(ready.rate) < 1 { self.beginPreparation() }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    private func publish() {
        guard let sender else { return }
        controls.publish(title: sender, rate: player?.isPlaying == true ? Double(player?.rate ?? 1) : 0,
                         elapsed: player?.currentTime, duration: player?.duration)
    }

    private func beginPreparation() {
        #if os(iOS)
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Voice message") { [weak self] in self?.stop() }
        #endif
    }

    private func endPreparation() {
        #if os(iOS)
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
        #endif
    }
}
