// Native playback behind the custom full-screen controls.
// Web counterpart: frontend/src/lib/components/PostMediaViewer.tsx.
import AVKit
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
    let layer = AVPlayerLayer()
    private var pip: AVPictureInPictureController?
    private var observers: [NSKeyValueObservation] = []
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var seekID = 0
    private var seeking = false
    var active = false
    var playing = false
    var ready = false
    var canPiP = false
    var inPiP = false
    var failed = false
    var time = 0.0
    var duration = 0.0
    var aspectRatio: CGFloat?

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
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
        try? session.setActive(true)
        #endif
        let item = AVPlayerItem(url: url)
        player.replaceCurrentItem(with: item)
        player.isMuted = muted
        layer.player = player
        layer.videoGravity = .resizeAspect
        active = true
        playing = localURL == nil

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
                self?.playing = false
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
        if playing { player.play() }
    }

    func unload() {
        let hadVideo = active
        pip?.stopPictureInPicture()
        pip = nil
        observers.removeAll()
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        timeObserver = nil
        endObserver = nil
        player.pause()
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
        #if os(iOS)
        if hadVideo { try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation]) }
        #endif
    }

    func toggle() {
        guard active else { return }
        if playing {
            player.pause()
            playing = false
        } else {
            if duration > 0, time >= duration - 0.1 { seek(0) }
            player.play()
            playing = true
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
            }
        }
    }

    func mute(_ muted: Bool) { player.isMuted = muted }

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
        playing = player.timeControlStatus != .paused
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
