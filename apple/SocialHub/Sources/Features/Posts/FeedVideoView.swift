// Web counterpart: frontend/src/lib/components/FeedVideo.tsx.
import AVFoundation
import SwiftUI
import SocialHubKit

@MainActor
@Observable
private final class FeedPlayback {
    static weak var current: FeedPlayback?
    let layer = AVPlayerLayer()
    private var player: AVQueuePlayer?
    private var loop: AVPlayerLooper?
    private var observation: NSKeyValueObservation?
    private(set) var ready = false

    func play(_ url: URL) {
        if Self.current === self, player != nil { return }
        Self.current?.stop()
        Self.current = self
        let queue = AVQueuePlayer()
        queue.isMuted = true
        loop = AVPlayerLooper(player: queue, templateItem: AVPlayerItem(url: url))
        player = queue
        layer.videoGravity = .resizeAspectFill
        layer.player = queue
        observation = layer.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] _, _ in
            Task { @MainActor in
                guard let self, self.player != nil else { return }
                self.ready = self.layer.isReadyForDisplay
            }
        }
        queue.play()
    }

    func stop() {
        player?.pause()
        observation = nil
        layer.player = nil
        player = nil
        loop = nil
        ready = false
        if Self.current === self { Self.current = nil }
    }
}

struct FeedVideoView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var playback = FeedPlayback()
    @State private var visible = false
    let post: Post
    let attachment: PostAttachment?
    let enabled: Bool

    var body: some View {
        let eligible = enabled && visible && scenePhase == .active
        let url = source()
        PostVideoSurface(playerLayer: playback.layer)
            .opacity(playback.ready ? 1 : 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .onScrollVisibilityChange(threshold: 0.30) { visible = $0 }
            .task(id: eligible) {
                guard eligible else { playback.stop(); return }
                if url == nil {
                    try? await Task.sleep(for: .milliseconds(180))
                    if !Task.isCancelled { model.loadFullLiveMedia(post.id) }
                }
            }
            .onChange(of: eligible, initial: true) { _, play in
                if play, let url { playback.play(url) } else { playback.stop() }
            }
            .onChange(of: url) { _, updated in
                if eligible, let updated { playback.play(updated) }
            }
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
