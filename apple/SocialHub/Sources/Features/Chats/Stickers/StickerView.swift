// One sticker in any of the library's formats (docs/specs/stickers.md "Display"): WebP/PNG
// through ImageIO, GIF/APNG frames through ImageIO (`CGAnimateImageDataWithBlock`), TGS (Lottie)
// through lottie-ios, and WebM through its converted animated PNG (`anim`) or else its still
// frame (AVFoundation can't decode WebM). Animations loop, pause off screen and show their first
// frame under Reduce Motion. Reusable for the picker, the pack manager and chat messages.
//
// Web counterparts: frontend/src/lib/components/StickerView.tsx (+ .css)
import Lottie
import SwiftUI
import ImageIO
import SocialHubKit

/// Where a sticker's parts come from: a library sticker, a received message or fixed bytes.
struct StickerSource: Equatable {
    /// Identity for caching and view updates (the parts behind one id never change).
    let id: String
    let format: StickerFormat
    let hasStill: Bool
    let hasAnim: Bool
    let load: @MainActor (StickerPart) async throws -> Data

    static func == (a: StickerSource, b: StickerSource) -> Bool { a.id == b.id }
}

struct StickerView: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let source: StickerSource
    /// Accessible name; empty when a labelled button around it names it.
    let alt: String
    let size: CGFloat
    /// Animate at all (pack icons show still frames).
    var animate = true

    enum Plan: Equatable { case image(StickerPart), lottie, nothing }

    @State private var visible = false
    @State private var loaded: Loaded?
    @State private var failed = false

    private struct Loaded {
        let key: String
        let data: Data
        let frame: CGImage?
        let lottie: LottieAnimation?
    }

    private var moving: Bool { animate && !reduced }

    /// What to draw: animated formats show their still (first frame) without motion; video
    /// stickers show their converted animated PNG, else the still (web `plan`, minus VP9 video).
    static func plan(_ source: StickerSource, moving: Bool) -> Plan {
        let still: Plan = source.hasStill ? .image(.still) : .nothing
        switch source.format {
        case .webp, .png: return .image(.main)
        case .gif, .apng: return moving || !source.hasStill ? .image(.main) : still
        case .tgs: return moving || !source.hasStill ? .lottie : still
        case .webm:
            if !moving, source.hasStill { return still }
            return source.hasAnim ? .image(.anim) : still
        }
    }

    private var plan: Plan { Self.plan(source, moving: moving) }
    private var part: StickerPart? {
        switch plan {
        case .image(let part): part
        case .lottie: .main
        case .nothing: nil
        }
    }
    /// Loops while on screen; pauses off screen; rests on the first frame without motion.
    private var lottieMode: LottiePlaybackMode {
        if !moving { return .paused(at: .progress(0)) }
        return visible ? .playing(.fromProgress(0, toProgress: 1, loopMode: .loop)) : .paused(at: .currentFrame)
    }
    private var key: String { "\(source.id)|\(part?.rawValue ?? "")" }

    var body: some View {
        content
            .frame(width: size, height: size)
            .onAppear { visible = true }
            .onDisappear { visible = false }
            .task(id: visible ? key : "") { await load() }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(alt)
            .accessibilityHidden(alt.isEmpty)
            .accessibilityAddTraits(alt.isEmpty ? [] : .isImage)
            .accessibilityValue(failed ? L10n.Stickers.unavailable : "")
    }

    @ViewBuilder
    private var content: some View {
        if failed {
            Text(L10n.Stickers.unavailable)
                .font(.lexend(10.4)).foregroundStyle(theme.muted).multilineTextAlignment(.center)
                .frame(width: size, height: size)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.surfaceSoft))
        } else if plan == .nothing {
            Color.clear
        } else if let loaded, loaded.key == key {
            if let animation = loaded.lottie {
                LottieView(animation: animation)
                    .resizable()
                    .playbackMode(lottieMode)
                    .aspectRatio(1, contentMode: .fit)
            } else if moving, StickerImaging.isAnimated(loaded.data) {
                AnimatedStickerImage(data: loaded.data, playing: visible, first: loaded.frame)
            } else if let frame = loaded.frame {
                Image(decorative: frame, scale: 1).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
            }
        } else {
            Color.clear
        }
    }

    private func load() async {
        guard visible, let part else { return }
        if loaded?.key == key { return }
        do {
            let data = try await source.load(part)
            if plan == .lottie {
                guard let json = StickerImaging.lottieJSON(fromTgs: data) else { throw StickerError("unsupported_sticker_type") }
                let animation = try LottieAnimation.from(data: json)
                loaded = Loaded(key: key, data: data, frame: nil, lottie: animation)
            } else {
                guard let frame = StickerImaging.firstFrame(data) else { throw StickerError("unsupported_image") }
                loaded = Loaded(key: key, data: data, frame: frame, lottie: nil)
            }
            failed = false
        } catch is CancellationError {
        } catch {
            failed = true
        }
    }
}

/// Plays a GIF or APNG with ImageIO while `playing`; stops (and frees the decoder) otherwise.
private struct AnimatedStickerImage: View {
    let data: Data
    let playing: Bool
    let first: CGImage?
    @State private var player = FramePlayer()

    var body: some View {
        Group {
            if let frame = player.frame ?? first {
                Image(decorative: frame, scale: 1).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
            } else {
                Color.clear
            }
        }
        .onAppear { if playing { player.start(data) } }
        .onChange(of: playing) { _, now in if now { player.start(data) } else { player.stop() } }
        .onDisappear { player.stop() }
    }
}

@MainActor
@Observable
private final class FramePlayer {
    var frame: CGImage?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var running = false

    func start(_ data: Data) {
        guard !running else { return }
        running = true
        generation += 1
        let mine = generation
        // ImageIO calls back on the main queue with each frame, honouring the file's delays.
        _ = CGAnimateImageDataWithBlock(data as CFData, nil) { [weak self] _, image, stop in
            MainActor.assumeIsolated {
                guard let self, self.running, self.generation == mine else {
                    stop.pointee = true
                    return
                }
                self.frame = image
            }
        }
    }

    func stop() {
        running = false
        generation += 1
    }
}
