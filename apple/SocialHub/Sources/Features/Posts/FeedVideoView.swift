// Web counterpart: frontend/src/lib/components/FeedVideo.tsx.
import AVFoundation
import SwiftUI
import SocialHubKit

@MainActor
@Observable
final class MutedInlinePlayback {
    static weak var current: MutedInlinePlayback?
    let layer = AVPlayerLayer()
    private var player: AVQueuePlayer?
    private var loadedURL: URL?
    private var loop: AVPlayerLooper?
    private var observation: NSKeyValueObservation?
    private var preparation: NSKeyValueObservation?
    private var playbackTask: Task<Void, Never>?
    private(set) var ready = false

    func prepare(_ url: URL, gravity: AVLayerVideoGravity = .resizeAspect) {
        guard loadedURL != url else { return }
        stop()
        loadedURL = url
        let queue = AVQueuePlayer()
        queue.isMuted = true
        loop = AVPlayerLooper(player: queue, templateItem: AVPlayerItem(url: url))
        player = queue
        layer.videoGravity = gravity
        layer.player = queue
        preparation = queue.observe(\.status, options: [.initial, .new]) { [weak self] _, _ in
            Task { @MainActor in
                await AudioSessionGate.prepareMutedPlayback()
                guard let self, self.loadedURL == url, let player = self.player, player.status == .readyToPlay,
                      self.playbackTask == nil, player.timeControlStatus == .paused else { return }
                player.preroll(atRate: 1) { _ in }
            }
        }
        observation = layer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] _, _ in
            Task { @MainActor in
                guard let self, self.player != nil else { return }
                self.ready = self.layer.isReadyForDisplay
            }
        }
    }

    func play(exclusive: Bool = true) {
        guard let player else { return }
        if exclusive {
            guard Self.current !== self else { return }
            Self.current?.pause()
            Self.current = self
        }
        playbackTask?.cancel()
        playbackTask = Task { [weak self, weak player] in
            await AudioSessionGate.prepareMutedPlayback()
            guard !Task.isCancelled, let self, let player, self.player === player else { return }
            self.playbackTask = nil
            player.cancelPendingPrerolls()
            player.play()
        }
    }

    func setVoiceOverlay(_ playing: Bool) {
        player?.volume = 0.15
        player?.isMuted = !playing
    }

    func pause() {
        playbackTask?.cancel()
        playbackTask = nil
        player?.pause()
        if Self.current === self { Self.current = nil }
    }

    func stop() {
        pause()
        observation = nil
        preparation = nil
        player?.cancelPendingPrerolls()
        layer.player = nil
        player = nil
        loop = nil
        ready = false
        loadedURL = nil
    }
}

struct FeedVideoView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var playback = MutedInlinePlayback()
    @State private var visible = false
    @State private var nearby = false

    private struct PlaybackState: Equatable {
        let near: Bool
        let play: Bool
        let url: URL?
    }
    let post: Post
    let attachment: PostAttachment?
    let enabled: Bool
    var voicePlaying = false

    var body: some View {
        let active = enabled && scenePhase == .active
        let state = PlaybackState(near: active && (nearby || visible), play: active && visible, url: source())
        PostVideoSurface(playerLayer: playback.layer)
            .opacity(state.play && playback.ready ? 1 : 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onScrollVisibilityChange(threshold: 0.30) { visible = $0 }
            .onGeometryChange(for: Bool.self) { geometry in
                guard let scroll = geometry.bounds(of: .scrollView) else { return false }
                let rect = geometry.frame(in: .scrollView)
                let preloadArea = CGRect(origin: .zero, size: scroll.size).insetBy(dx: 0, dy: -350)
                return rect.intersects(preloadArea)
            } action: { nearby = $0 }
            .task(id: state.near && state.url == nil) {
                guard state.near, state.url == nil else { return }
                try? await Task.sleep(for: .milliseconds(180))
                if !Task.isCancelled { model.loadFullLiveMedia(post.id) }
            }
            .onChange(of: state, initial: true) { _, updated in
                guard updated.near, let url = updated.url else { playback.stop(); return }
                playback.prepare(url)
                playback.setVoiceOverlay(voicePlaying)
                if updated.play { playback.play() } else { playback.pause() }
            }
            .onChange(of: voicePlaying) { _, value in playback.setVoiceOverlay(value) }
            .onDisappear { playback.stop() }
    }

    private func source() -> URL? {
        _ = model.liveMediaRevision
        if let attachment, attachment.isVideo, model.postMedia.exists(attachment, .full) {
            return model.postMedia.url(attachment, .full)
        }
        if let publicVideo = model.publicVideoURL(post: post.id, position: 0) { return publicVideo }
        guard let path = post.video, !DemoMediaMode.replaces(path) else { return nil }
        return PostVideoPlayback.bundledURL(path)
    }
}
