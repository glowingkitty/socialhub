// Full-screen media with custom playback, a caption sheet, and zoom/pan on either media type.
// Web counterparts: frontend/src/lib/components/PostMediaViewer.tsx, PostMediaViewer.css.
import SwiftUI
import SocialHubKit
#if os(macOS)
import AppKit
#endif

struct PostMediaViewer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.searchHighlight) private var query
    @Environment(\.reducedMotion) private var reduced
    let posts: [Post]
    let initialIndex: Int
    let close: () -> Void
    var onPost: ((String) -> Void)? = nil

    @State private var index: Int?
    @State private var attachmentIndex = 0
    @State private var shown = false
    @State private var immersive = false
    @State private var captionOpen = false
    @State private var commentsOpen = false
    @AppStorage("socialhub-video-muted") private var muted = true
    @State private var playback = PostVideoPlayback()
    @State private var scrubTime: Double?
    @State private var scale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var posterRatio: CGFloat = 1.5
    @GestureState private var pinch: CGFloat = 1
    @GestureState private var drag: CGSize = .zero
    @FocusState private var keyboardFocused: Bool

    static let stageColor = Color.hex(0x151515)
    private var currentIndex: Int { index ?? initialIndex }
    private var post: Post {
        let fallback = posts[currentIndex]
        return model.postById(fallback.id) ?? fallback
    }
    private var local: PostAttachment? {
        guard let media = post.attachments, media.indices.contains(attachmentIndex) else { return nil }
        return media[attachmentIndex]
    }
    private var canGoBack: Bool { attachmentIndex > 0 || currentIndex > 0 }
    private var canGoForward: Bool {
        attachmentIndex + 1 < (post.attachments?.count ?? 0) || currentIndex + 1 < posts.count
    }

    var body: some View {
        GeometryReader { proxy in
            let item = post
            ZStack(alignment: .topLeading) {
                Self.stageColor.ignoresSafeArea()
                stage(item, size: proxy.size)
                    .focusable()
                    .focused($keyboardFocused)
                    .focusEffectDisabled()
                if GuestPreviewLabel.enabled, model.fixtures.posts.contains(where: { $0.id == item.id }) {
                    GuestPreviewLabel(overlay: true)
                        .padding(.top, 68)
                        .padding(.leading, 16)
                        .allowsHitTesting(false)
                }
                chrome(item, size: proxy.size)
                    .opacity(immersive ? 0 : 1)
                    .allowsHitTesting(!immersive)
                    .accessibilityHidden(immersive)
            }
            .opacity(shown ? 1 : 0)
            .scaleEffect(shown || reduced ? 1 : 0.98)
        }
        .environment(\.colorScheme, .dark)
        .presentationBackground(Self.stageColor)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Fullscreen post media")
        .accessibilityIdentifier("media-viewer")
        .onKeyPress(.escape) {
            leave()
            return .handled
        }
        .onKeyPress(.space) {
            guard playback.active, !commentsOpen else { return .ignored }
            playback.toggle()
            return .handled
        }
        .onKeyPress(.leftArrow) { arrow(-1) }
        .onKeyPress(.rightArrow) { arrow(1) }
        .onAppear {
            loadMedia()
            DispatchQueue.main.async {
                keyboardFocused = true
                animate(reduced, Motion.page(reduced:)) { shown = true }
            }
        }
        .onDisappear { playback.unload() }
        .onChange(of: muted) { _, value in playback.mute(value) }
    }

    // MARK: Media and gestures

    private func stage(_ item: Post, size: CGSize) -> some View {
        let zoom = clampScale(scale * pinch)
        let ratio = playback.aspectRatio ?? posterRatio
        let fit = CGSize(width: min(size.width, size.height * ratio), height: min(size.height, size.width / ratio))
        let translation = boundedOffset(CGSize(width: offset.width + drag.width, height: offset.height + drag.height),
                                        scale: zoom, viewport: size, fitted: fit)
        return ZStack {
            if !playback.ready || playback.inPiP {
                poster(item)
                    .id(local?.id.uuidString ?? item.id)
                    .transition(.opacity)
            }
            if playback.active {
                PostVideoSurface(playerLayer: playback.layer)
                    .opacity(playback.ready && !playback.inPiP ? 1 : 0)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(item.imageAlt ?? "Post video")
                    .accessibilityIdentifier("post-video")
                    .accessibilityHidden(!playback.ready || playback.inPiP)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: size.width, height: size.height)
        .scaleEffect(zoom)
        .offset(translation)
        .frame(width: size.width, height: size.height)
        .clipped()
        .contentShape(Rectangle())
        .gesture(taps)
        .simultaneousGesture(magnification(size, fitted: fit))
        .simultaneousGesture(pan(size, fitted: fit))
        #if os(macOS)
        .background {
            PostMediaWheelView { delta in
                guard immersive || (!captionOpen && !commentsOpen) else { return false }
                scale = clampScale(scale * exp(delta * 0.02))
                offset = boundedOffset(offset, scale: scale, viewport: size, fitted: fit)
                return true
            }
            .allowsHitTesting(false)
        }
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("media-stage")
        .accessibilityValue(zoom > 1 ? "Zoomed in" : "Actual size")
        .accessibilityAction(named: Text(immersive ? "Show controls" : "Hide controls")) { toggleImmersive() }
        .accessibilityAction(named: Text(scale > 1 ? "Reset zoom" : "Zoom in")) { toggleZoom() }
        .accessibilityAction(named: Text("Close fullscreen media")) { leave() }
    }

    private func poster(_ item: Post) -> some View {
        let placeholder = local == nil && item.video != nil && DemoMediaMode.replaces(item.video)
        return Group {
            if let local {
                LocalPostImage(attachment: local, thumbnail: local.isVideo, contentMode: .fit)
            } else {
                WebPhoto(path: item.image ?? "media:post/\(item.id)", contentMode: .fit, placeholderKey: "post/\(item.id)",
                         shape: item.mediaLayout == "portrait" ? .portrait : .landscape)
            }
        }
            .overlay {
                if placeholder { PostPlaySymbol(size: 60) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.imageAlt ?? (local?.isVideo == true || item.video != nil ? "Post video" : "Photo shared with the post"))
            .accessibilityIdentifier(placeholder ? "demo-video-placeholder" : "post-image")
    }

    private var taps: some Gesture {
        TapGesture(count: 2)
            .exclusively(before: TapGesture())
            .onEnded { tap in
                switch tap {
                case .first: toggleZoom()
                case .second: toggleImmersive()
                }
            }
    }

    private func imageRatio(_ item: Post) -> CGFloat {
        if let local { return CGFloat(local.width) / max(1, CGFloat(local.height)) }
        if let path = item.image, !DemoMediaMode.replaces(path),
           let name = AssetName.forWebPath(path), let size = PlatformImage.size(ofAsset: name),
           size.width > 0, size.height > 0 {
            return size.width / size.height
        }
        return item.mediaLayout == "portrait" ? 0.75 : 1.5
    }

    private func magnification(_ size: CGSize, fitted: CGSize) -> some Gesture {
        MagnifyGesture()
            .updating($pinch) { value, live, _ in live = value.magnification }
            .onEnded { value in
                let next = scale * value.magnification
                if next <= 0.85 { leave(); return }
                scale = clampScale(next)
                offset = boundedOffset(offset, scale: scale, viewport: size, fitted: fitted)
            }
    }

    private func pan(_ size: CGSize, fitted: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 14)
            .updating($drag) { value, live, _ in
                if scale > 1 { live = value.translation }
            }
            .onEnded { value in
                guard pinch == 1 else { return }
                if scale > 1 {
                    offset = boundedOffset(CGSize(width: offset.width + value.translation.width,
                                                  height: offset.height + value.translation.height),
                                           scale: scale, viewport: size, fitted: fitted)
                    return
                }
                guard !commentsOpen, !captionOpen || immersive else { return }
                let x = value.translation.width
                let y = value.translation.height
                if abs(x) > abs(y), abs(x) > 65 { move(x < 0 ? 1 : -1) }
                else if y > 115, y > abs(x) { leave() }
            }
    }

    private func clampScale(_ zoom: CGFloat) -> CGFloat { min(max(1, zoom), 4) }

    private func boundedOffset(_ position: CGSize, scale: CGFloat, viewport: CGSize, fitted: CGSize) -> CGSize {
        let x = max(0, (fitted.width * scale - viewport.width) / 2)
        let y = max(0, (fitted.height * scale - viewport.height) / 2)
        return CGSize(width: min(max(position.width, -x), x), height: min(max(position.height, -y), y))
    }

    private func toggleZoom() {
        animate(reduced, Motion.small(reduced:)) {
            scale = scale > 1 ? 1 : 2
            offset = .zero
        }
    }

    private func toggleImmersive() {
        keyboardFocused = true
        animate(reduced, Motion.small(reduced:)) { immersive.toggle() }
    }

    private func arrow(_ direction: Int) -> KeyPress.Result {
        guard !commentsOpen else { return .ignored }
        if playback.active {
            playback.seek(playback.time + Double(direction * 5))
        } else {
            move(direction)
        }
        return .handled
    }

    private func move(_ direction: Int) {
        guard direction < 0 ? canGoBack : canGoForward else { return }
        animate(reduced, Motion.page(reduced:)) {
            let nextAttachment = attachmentIndex + direction
            if let attachments = post.attachments, attachments.indices.contains(nextAttachment) {
                attachmentIndex = nextAttachment
            } else {
                let next = currentIndex + direction
                index = next
                attachmentIndex = direction < 0 ? max(0, (posts[next].attachments?.count ?? 0) - 1) : 0
            }
            scale = 1
            offset = .zero
            captionOpen = false
            commentsOpen = false
            scrubTime = nil
            loadMedia()
        }
    }

    private func loadMedia() {
        posterRatio = imageRatio(post)
        let url = local.flatMap { $0.isVideo ? model.postMedia.url($0) : nil }
        playback.load(post.video, localURL: url, muted: muted)
    }

    private func leave(postId: String? = nil) {
        dismiss {
            if let postId, let onPost { onPost(postId) }
            else { close() }
        }
    }

    private func dismiss(_ complete: @escaping () -> Void) {
        guard shown else { return }
        withAnimation(Motion.page(reduced: reduced), completionCriteria: .logicallyComplete) {
            shown = false
        } completion: { complete() }
    }

    // MARK: Chrome

    private func chrome(_ item: Post, size: CGSize) -> some View {
        let wide = size.width >= AppShell.wideBreakpoint
        return ZStack(alignment: .topLeading) {
            if captionOpen || commentsOpen {
                Color.black.opacity(0.48)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            VStack(spacing: 0) {
                HStack {
                    circleButton("xmark", label: "Close fullscreen media", identifier: "close-media") { leave() }
                    Spacer()
                }
                .padding(18)
                Spacer(minLength: 0)
                if !commentsOpen {
                    HStack(alignment: .bottom) {
                        if item.ai == true {
                            IconView(.ai, size: 19)
                                .foregroundStyle(Color.hex(0x262626))
                                .padding(8)
                                .background(Circle().fill(Color.white.opacity(0.85)))
                                .accessibilityLabel("AI generated")
                        }
                        Spacer()
                        actions(item)
                    }
                    .padding(.horizontal, 18)
                    .padding(.bottom, 10)
                }
                footer(item, height: size.height)
            }
            if posts.count > 1 && !commentsOpen && !captionOpen {
                HStack {
                    if canGoBack {
                        circleButton("chevron.left", label: "Previous media", identifier: "media-previous") { move(-1) }
                    }
                    Spacer()
                    if canGoForward {
                        circleButton("chevron.right", label: "Next media", identifier: "media-next") { move(1) }
                    }
                }
                .padding(.horizontal, 12)
                .frame(maxHeight: .infinity)
            }
            if commentsOpen {
                drawer(item, wide: wide, height: size.height)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .transition(reduced ? .opacity : .move(edge: .bottom))
            }
        }
    }

    private func circleButton(_ symbol: String, label: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(.black.opacity(0.66), in: Circle())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

    private func actions(_ item: Post) -> some View {
        VStack(spacing: 12) {
            Button {
                if !item.liked { Haptics.like() }
                model.togglePostLike(item.id)
            } label: {
                actionTile(icon: .heart, count: item.likes, highlighted: item.liked)
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(item.liked ? "Unlike post" : "Like post")
            .accessibilityValue("\(item.likes) likes")
            .accessibilityIdentifier("media-like")
            Button {
                animate(reduced, Motion.page(reduced:)) {
                    captionOpen = false
                    commentsOpen = true
                }
            } label: {
                actionTile(icon: .comment, count: item.comments.count, highlighted: false)
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("Show comments")
            .accessibilityValue("\(item.comments.count) comments")
            .accessibilityIdentifier("media-comments")
        }
    }

    private func actionTile(icon: ShIcon, count: Int, highlighted: Bool) -> some View {
        HStack(spacing: 5) {
            IconView(icon, size: 20)
            Text("\(count)").font(.lexend(11.2))
        }
        .foregroundStyle(highlighted ? theme.accent : .white)
        .frame(width: 60, height: 44)
        .background(.black.opacity(0.66), in: RoundedRectangle(cornerRadius: 14))
    }

    private func footer(_ item: Post, height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if playback.active {
                playbackControls
            }
            if playback.failed {
                Text("This video could not be played.").font(.lexend(13))
            }
            if !item.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                caption(item.text, height: height)
            }
            authorRow(item)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 18)
        .padding(.top, 16)
        .padding(.bottom, 12)
        .background {
            LinearGradient(colors: [captionOpen ? .black.opacity(0.93) : .black.opacity(0.62), .black.opacity(0.94)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private var playbackControls: some View {
        HStack(spacing: 5) {
            circleButton(playback.playing ? "pause.fill" : "play.fill",
                         label: playback.playing ? "Pause video" : "Play video", identifier: "media-playback") {
                playback.toggle()
            }
            Text(timestamp(scrubTime ?? playback.time))
                .accessibilityIdentifier("media-current-time")
            scrubber
            Text(timestamp(playback.duration))
            circleButton(muted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                         label: muted ? "Unmute video" : "Mute video", identifier: "media-mute") {
                muted.toggle()
            }
            if playback.canPiP || playback.inPiP {
                circleButton(playback.inPiP ? "pip.exit" : "pip.enter",
                             label: playback.inPiP ? "Exit Picture in Picture" : "Picture in Picture", identifier: "media-pip") {
                    playback.togglePiP()
                }
            }
        }
        .font(.lexend(11.2))
        .monospacedDigit()
    }

    private var scrubber: some View {
        GeometryReader { proxy in
            let ratio = playback.duration > 0 ? (scrubTime ?? playback.time) / playback.duration : 0
            let track = max(1, proxy.size.width - 12)
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.4)).frame(height: 4).padding(.horizontal, 6)
                Capsule().fill(.white).frame(width: track * ratio, height: 4).padding(.leading, 6)
                Circle().fill(.white).frame(width: 12, height: 12).offset(x: track * ratio)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in scrubTime = seekTime(x: value.location.x, track: track) }
                .onEnded { value in
                    playback.seek(seekTime(x: value.location.x, track: track))
                    scrubTime = nil
                })
        }
        .frame(minWidth: 44)
        .frame(height: 44)
        .accessibilityElement()
        .accessibilityLabel("Seek video")
        .accessibilityValue("\(timestamp(scrubTime ?? playback.time)) of \(timestamp(playback.duration))")
        .accessibilityIdentifier("media-scrub")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: playback.seek(playback.time + 5)
            case .decrement: playback.seek(playback.time - 5)
            @unknown default: break
            }
        }
    }

    private func seekTime(x: CGFloat, track: CGFloat) -> Double {
        Double(min(max((x - 6) / track, 0), 1)) * playback.duration
    }

    private func timestamp(_ seconds: Double) -> String {
        let whole = Int(max(0, seconds))
        return String(format: "%d:%02d", whole / 60, whole % 60)
    }

    @ViewBuilder
    private func caption(_ text: String, height: CGFloat) -> some View {
        if captionOpen {
            HStack(alignment: .top, spacing: 8) {
                ScrollView {
                    Text(SearchHighlight.text(text, query: query, theme: theme))
                        .font(.lexend(15))
                        .lineSpacing(4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.visible)
                .frame(height: min(height * 0.48, 350))
                .accessibilityIdentifier("media-caption-expanded")
                captionButton
            }
        } else {
            HStack(alignment: .center, spacing: 8) {
                Text(SearchHighlight.text(text, query: query, theme: theme))
                    .font(.lexend(15))
                    .lineSpacing(4)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("media-caption")
                captionButton
            }
        }
    }

    private var captionButton: some View {
        circleButton(captionOpen ? "chevron.up" : "chevron.down",
                     label: captionOpen ? "Collapse caption" : "Expand caption", identifier: "media-caption-toggle") {
            animate(reduced, Motion.page(reduced:)) { captionOpen.toggle() }
        }
    }

    private func authorRow(_ item: Post) -> some View {
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            authorRow(item, time: PostTime.label(item, now: Date()))
        }
    }

    private func authorRow(_ item: Post, time: String) -> some View {
        let author = model.person(item.authorId)
        let audience = item.audience == "close" ? "Close friends" : (item.audience == "met" ? "People you have met" : "Public")
        return HStack(spacing: 8) {
            Button {
                dismiss {
                    close()
                    animate(reduced, Motion.page(reduced:)) { model.openPostAuthor(item.authorId) }
                }
            } label: {
                HStack(spacing: 10) {
                    Avatar(path: author?.avatar, size: 40, id: author?.id, name: author?.name)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(SearchHighlight.text(author?.name ?? "", query: query, theme: theme)).font(.lexend(15, .bold)).lineLimit(1)
                        Text("\(time) · \(audience)").font(.lexend(11)).foregroundStyle(.white.opacity(0.78))
                            .lineLimit(1)
                    }
                }
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel("\(author?.name ?? ""), \(time)")
            .accessibilityHint("Opens the author's profile")
            Spacer(minLength: 0)
            if onPost != nil {
                Button { leave(postId: item.id) } label: {
                    Text("View post")
                        .font(.lexend(13, .bold))
                        .padding(.horizontal, 12)
                        .frame(minHeight: 44)
                        .background(.white.opacity(0.15), in: Capsule())
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("media-view-post")
            }
        }
    }

    private func drawer(_ item: Post, wide: Bool, height: CGFloat) -> some View {
        ScrollView { PostComments(post: item) }
            .scrollIndicators(.hidden)
            .padding(.top, 52)
            .frame(maxWidth: 420)
            .frame(height: wide ? height : min(height * 0.7, 420), alignment: .top)
            .background(theme.surface.ignoresSafeArea(edges: .bottom))
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: wide ? 0 : 23, topTrailingRadius: wide ? 0 : 23))
            .overlay(alignment: .topTrailing) {
                circleButton("xmark", label: "Close comments", identifier: "media-close-comments") {
                    animate(reduced, Motion.page(reduced:)) { commentsOpen = false }
                }
                .padding(.trailing, 12)
                .padding(.top, 8)
            }
            .environment(\.colorScheme, theme.isDark ? .dark : .light)
    }
}

#if os(macOS)
/// Trackpad pinch is handled by MagnifyGesture. Modifier-wheel uses the same bounded zoom.
private struct PostMediaWheelView: NSViewRepresentable {
    var onZoom: (CGFloat) -> Bool

    func makeNSView(context: Context) -> WheelSurface {
        let view = WheelSurface()
        view.onZoom = onZoom
        return view
    }

    func updateNSView(_ view: WheelSurface, context: Context) {
        view.onZoom = onZoom
    }

    static func dismantleNSView(_ view: WheelSurface, coordinator: ()) {
        view.removeMonitor()
    }

    final class WheelSurface: NSView {
        var onZoom: ((CGFloat) -> Bool)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            removeMonitor()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, event.window === self.window,
                      event.modifierFlags.contains(.command) || event.modifierFlags.contains(.control),
                      self.bounds.contains(self.convert(event.locationInWindow, from: nil)),
                      self.onZoom?(event.scrollingDeltaY) == true else { return event }
                return nil
            }
        }

        func removeMonitor() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}
#endif
