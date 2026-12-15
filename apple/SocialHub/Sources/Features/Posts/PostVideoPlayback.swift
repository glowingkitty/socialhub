// Native playback behind the custom full-screen controls.
// Web counterpart: frontend/src/lib/components/PostMediaViewer.tsx.
//
// Opening a video (or moving to the next one) plays it at once with sound, like the web viewer:
// the play state shows "playing" immediately (optimistic), the audio session is switched to
// `.video` off the main thread (AudioSessionGate; a synchronous activation hung the UI for
// ~1 s), and `play()` runs once that is done and the item is ready to play. `finish()` (viewer
// closed) hands the session back to the feed's ambient, muted autoplay.
import AVKit
import SocialHubKit
import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

@MainActor
@Observable
final class PostVideoPlayback {
    private let player = AVPlayer()
    private let controls = PlaybackSystemControls()
    let layer = AVPlayerLayer()
    private var pip: AVPictureInPictureController?
    private var observers: [NSKeyValueObservation] = []
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var seekID = 0
    private var seeking = false
    /// Bumped per loaded item: a session preparation finishing late never starts an old item.
    private var loadID = 0
    /// The item's ambient or audible playback setup has finished.
    private var sessionReady = false
    /// Playback was asked for (on open, or by the play button) and not stopped by the person.
    private var wantsPlay = false
    /// `play()` has been issued for the current item; before that `playing` is the intent.
    private var started = false
    private var audioTask: Task<Void, Never>?
    private var muted = true
    private var requestedAudioSession = false
    var active = false
    var playing = false
    var ready = false
    var canPiP = false
    var inPiP = false
    var failed = false
    var time = 0.0
    var currentTime: Double { playing ? player.currentTime().seconds : time }
    var duration = 0.0
    var aspectRatio: CGFloat?
    private(set) var subtitleWords: [SpokenWord] = []
    private(set) var subtitlesShown = false
    private(set) var subtitleStatus: String?
    private(set) var preparingSubtitles = false
    @ObservationIgnored private var subtitleTask: Task<Void, Never>?

    func toggleSubtitles() {
        if !subtitleWords.isEmpty {
            subtitlesShown.toggle()
            return
        }
        guard !preparingSubtitles, let asset = player.currentItem?.asset else { return }
        guard let speech = SpeechModelStore.shared.speech else {
            subtitleStatus = L10n.Posts.downloadSpeechModel
            return
        }

        preparingSubtitles = true
        subtitleStatus = nil
        let id = loadID
        subtitleTask = Task { [weak self] in
            defer { if self?.loadID == id { self?.preparingSubtitles = false } }
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("post-audio-\(UUID().uuidString).m4a")
            defer { try? FileManager.default.removeItem(at: file) }
            do {
                guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
                    if self?.loadID == id { self?.subtitleStatus = L10n.Posts.noSpeech }
                    return
                }
                try await exporter.export(to: file, as: .m4a)
                try Task.checkCancellation()
                let result = try await speech.transcribe(audio: file)
                guard self?.loadID == id, !Task.isCancelled else { return }
                self?.subtitleWords = result.words
                self?.subtitlesShown = !result.words.isEmpty
                if result.words.isEmpty { self?.subtitleStatus = L10n.Posts.noSpeech }
            } catch {
                if self?.loadID == id, !Task.isCancelled { self?.subtitleStatus = L10n.Posts.transcriptionFailed }
            }
        }
    }


    static func bundledURL(_ path: String) -> URL? {
        let name = (path as NSString).lastPathComponent as NSString
        let base = name.deletingPathExtension
        let ext = name.pathExtension
        return Bundle.main.url(forResource: base, withExtension: ext, subdirectory: "Media/demo-posts")
            ?? Bundle.main.url(forResource: base, withExtension: ext, subdirectory: "Media")
            ?? Bundle.main.url(forResource: base, withExtension: ext)
    }

    func load(_ path: String?, localURL: URL? = nil, muted: Bool) {
        unload()
        let url: URL?
        if let localURL { url = localURL }
        else {
            guard let path, !DemoMediaMode.replaces(path) else { return }
            url = Self.bundledURL(path)
        }
        guard let url else {
            failed = true
            return
        }
        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        self.muted = muted
        player.isMuted = true
        #if os(iOS)
        player.audiovisualBackgroundPlaybackPolicy = muted ? .pauses : .continuesIfPossible
        #endif
        layer.player = player
        layer.videoGravity = .resizeAspect
        active = true
        // Optimistic: the controls show "playing" now; the sound starts once the session and the item are ready.
        wantsPlay = true
        playing = true
        let id = loadID

        observers = [
            player.observe(\.timeControlStatus, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.refresh(item) }
            },
            item.observe(\.status, options: [.initial, .new]) { [weak self] _, _ in
                Task { @MainActor in self?.refresh(item) }
            },
            item.observe(\.presentationSize, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.refresh(item) }
            },
            layer.observe(\.isReadyForDisplay, options: [.new]) { [weak self] _, _ in
                Task { @MainActor in self?.refresh(item) }
            },
        ]
        timeObserver = player.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.1, preferredTimescale: 600),
                                                      queue: .main) { [weak self] time in
            Task { @MainActor in
                guard self?.player.currentItem === item else { return }
                self?.updateTime(time.seconds)
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification,
                                                              object: item, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard self?.player.currentItem === item else { return }
                self?.wantsPlay = false
                self?.playing = false
                self?.releaseAudioSession()
                self?.publishNowPlaying()
            }
        }
        if AVPictureInPictureController.isPictureInPictureSupported(),
           let controller = AVPictureInPictureController(playerLayer: layer) {
            pip = controller
            observers.append(controller.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] controller, _ in
                Task { @MainActor in
                    guard self?.pip === controller else { return }
                    self?.canPiP = controller.isPictureInPicturePossible
                }
            })
            observers.append(controller.observe(\.isPictureInPictureActive, options: [.new]) { [weak self] controller, _ in
                Task { @MainActor in
                    guard self?.pip === controller else { return }
                    self?.inPiP = controller.isPictureInPictureActive
                }
            })
        }
        prepareAudio()
    }

    /// Closes the viewer and releases any audible video session it acquired.
    func finish() { unload() }

    private func prepareAudio() {
        audioTask?.cancel()
        sessionReady = false
        let silent = muted
        if !silent {
            requestedAudioSession = true
            // A video with its sound on is a tap: it pauses a voice message or read-aloud playing in
            // the background (it stays in the mini-player). Muted, both go on (Marco, 15 Dec 2026).
            VoicePlaybackModel.shared.pauseHeld()
            ReadAloudPlayer.shared.pauseFromMiniPlayer()
        }
        let id = loadID
        audioTask = Task { [weak self] in
            if silent { await AudioSessionGate.prepareMutedPlayback() }
            else { await AudioSessionGate.prepare(.video) }
            guard !Task.isCancelled, let self, self.loadID == id, self.wantsPlay else { return }
            self.player.isMuted = silent
            self.sessionReady = true
            self.startIfReady()
            if !silent { self.installNowPlaying() }
        }
    }

    /// Issues `play()` once: the person still wants playback, the session is set up and the item is ready.
    private func startIfReady() {
        guard active, wantsPlay, !started, sessionReady,
              let item = player.currentItem, item.status == .readyToPlay else { return }
        started = true
        player.play()
        playing = true
    }

    func unload() {
        audioTask?.cancel()
        audioTask = nil
        subtitleTask?.cancel()
        subtitleTask = nil
        subtitleWords = []
        subtitlesShown = false
        subtitleStatus = nil
        preparingSubtitles = false
        pip?.stopPictureInPicture()
        pip = nil
        observers.removeAll()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        timeObserver = nil
        endObserver = nil
        player.pause()
        releaseAudioSession()
        controls.clear()
        layer.player = nil
        player.replaceCurrentItem(with: nil)
        active = false
        playing = false
        ready = false
        canPiP = false
        inPiP = false
        failed = false
        time = 0
        duration = 0
        aspectRatio = nil
        seekID += 1
        seeking = false
        wantsPlay = false
        started = false
        sessionReady = false
        loadID += 1
    }

    /// The post's audio clip plays over the video: the video goes on, quieter (web viewer and
    /// feed alike, 0.15).
    func duck(_ clipPlaying: Bool) {
        player.volume = clipPlaying ? 0.15 : 1
    }

    func toggle() {
        guard active else { return }
        if playing {
            wantsPlay = false
            audioTask?.cancel()
            player.pause()
            releaseAudioSession()
            started = false
            playing = false
            publishNowPlaying()
        } else {
            if duration > 0, time >= duration - 0.1 { seek(0) }
            wantsPlay = true
            playing = true
            prepareAudio()
        }
    }

    func seek(_ seconds: Double) {
        guard active, duration > 0 else { return }
        time = min(max(seconds, 0), duration)
        seekID += 1
        let id = seekID
        seeking = true
        let target = CMTime(seconds: time, preferredTimescale: 600)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.seekID == id else { return }
                self.seeking = false
                self.updateTime(self.player.currentTime().seconds)
                self.publishNowPlaying()
            }
        }
    }

    func mute(_ muted: Bool) {
        guard self.muted != muted else { return }
        self.muted = muted
        #if os(iOS)
        player.audiovisualBackgroundPlaybackPolicy = muted ? .pauses : .continuesIfPossible
        #endif
        if muted {
            controls.clear()
            player.isMuted = true
            releaseAudioSession()
        }
        if wantsPlay { prepareAudio() }
    }

    private func releaseAudioSession() {
        guard requestedAudioSession else { return }
        requestedAudioSession = false
        AudioSessionGate.release(.video)
    }

    private func installNowPlaying() {
        controls.claim(play: { [weak self] in if let self, !self.wantsPlay { self.toggle() } },
                       pause: { [weak self] in if let self, self.wantsPlay { self.toggle() } },
                       toggle: { [weak self] in self?.toggle() }, onReplaced: { [weak self] in
                           if let self, self.wantsPlay { self.toggle() }
                       })
        publishNowPlaying()
    }

    private func publishNowPlaying() {
        controls.publish(title: L10n.Posts.altPostVideo, rate: player.timeControlStatus == .playing ? 1 : 0,
                         elapsed: currentTime, duration: duration)
    }

    func togglePiP() {
        guard let pip else { return }
        if inPiP { pip.stopPictureInPicture() }
        else if canPiP { pip.startPictureInPicture() }
    }

    private func updateTime(_ seconds: Double) {
        if !seeking, seconds.isFinite { time = max(0, seconds) }
        if let length = player.currentItem?.duration.seconds, length.isFinite { duration = max(0, length) }
    }

    private func refresh(_ item: AVPlayerItem) {
        guard player.currentItem === item else { return }
        updateTime(player.currentTime().seconds)
        startIfReady()
        // Until `play()` is issued the state is the intent (optimistic); then the player's own.
        playing = started ? player.timeControlStatus != .paused : wantsPlay
        publishNowPlaying()
        ready = layer.isReadyForDisplay
        failed = item.status == .failed
        let size = item.presentationSize
        if size.width > 0, size.height > 0 { aspectRatio = size.width / size.height }
    }
}

#if os(iOS)
struct PostVideoSurface: UIViewRepresentable {
    let playerLayer: AVPlayerLayer

    func makeUIView(context: Context) -> PostVideoSurfaceView {
        PostVideoSurfaceView(playerLayer: playerLayer)
    }

    func updateUIView(_ view: PostVideoSurfaceView, context: Context) {}
}

final class PostVideoSurfaceView: UIView {
    private let playerLayer: AVPlayerLayer

    init(playerLayer: AVPlayerLayer) {
        self.playerLayer = playerLayer
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.addSublayer(playerLayer)
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        resizePlayerLayer(playerLayer, to: bounds)
    }
}
#elseif os(macOS)
struct PostVideoSurface: NSViewRepresentable {
    let playerLayer: AVPlayerLayer

    func makeNSView(context: Context) -> PostVideoSurfaceView {
        PostVideoSurfaceView(playerLayer: playerLayer)
    }

    func updateNSView(_ view: PostVideoSurfaceView, context: Context) {}
}

final class PostVideoSurfaceView: NSView {
    private let playerLayer: AVPlayerLayer

    init(playerLayer: AVPlayerLayer) {
        self.playerLayer = playerLayer
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(playerLayer)
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        resizePlayerLayer(playerLayer, to: bounds)
    }
}
#endif

private func resizePlayerLayer(_ layer: AVPlayerLayer, to bounds: CGRect) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer.frame = bounds
    CATransaction.commit()
}
