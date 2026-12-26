// Full-screen media with custom playback, a caption sheet, and zoom/pan on either media type.
// One swipe axis: up and down (drag, trackpad scroll, Up/Down keys) move through a linear sequence
// (a post's photos and videos, then the next post); a rightward or past-the-end drag closes it.
// Left/Right keys seek a video. Hiding the controls by tap lasts across items until the next tap.
// Web counterparts: frontend/src/lib/components/PostMediaViewer.tsx, PostMediaViewer.css,
// frontend/src/lib/components/viewer-gestures.ts, MediaBadges.tsx (`AiLabel`, per item: post-ai.ts),
// AudienceIcon.tsx (the author's own posts only).
// Draft mode (`draft`, composer attachments before posting; ComposerMediaPreview.swift): the same
// viewer and gestures without likes, comments, the AI label or the author; photos get Edit.
// Owner requests (29 Nov 2026, web a59d08d): the comments drawer eases in and out (a fade with
// Reduce Motion); "show full text" only when the caption is really cut, never over the comments;
// like and comment on the right, centred, the arrows 28pt clear of them; no flicker when swiping
// (the current item and its neighbours keep their views, overlays fade with the slide, a video
// crossfades from its poster on its first frame); past the last post the viewer closes onto what
// follows (`closesPastEnd`); `onExit` tells the list which post was viewed last; the author's
// name follows the audience (SocialHubKit DisplayName). Logic: SocialHubKit PostViewerFlow.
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
    /// The dialog holding the card this viewer came from (map "posts here"): it closes too.
    @Environment(\.closePostContainer) private var closeContainer
    let posts: [Post]
    let initialIndex: Int
    let close: () -> Void
    var onPost: ((String) -> Void)? = nil
    /// Composer attachments that are not posted yet (web `DraftViewerMedia`).
    var draft: DraftViewerMedia? = nil
    var openingAttachment = 0
    /// Past the last post the viewer closes (eased) and the list shows what follows (web `onEnd`).
    var closesPastEnd = false
    /// Closing (not by the author or "View post"): the post last viewed, and whether it closed
    /// past the last post, so the list can land there (web PostsOverview `closeMedia`).
    var onExit: ((PostViewerExit) -> Void)? = nil

    @State private var index: Int?
    @State private var attachmentIndex = 0
    /// The live video file handed to the player (it may arrive after the viewer opened).
    @State private var loadedVideo: String?
    @State private var shown = false
    /// Controls hidden by a tap. Viewer-level on purpose: moving to another item keeps it until the next tap.
    @State private var immersive = false
    @State private var captionOpen = false
    @State private var commentsOpen = false
    @State private var sharing = false
    /// The shared share sheet (Features/Common/ShareSheet.swift) is open for the shown post.
    @State private var shareOpen = false
    /// The drawer is sliding out: the caption's expand button stays away until it is gone.
    @State private var commentsClosing = false
    /// The overlays (caption, buttons, labels, arrows) fade out with a slide and back in on the
    /// next item, so nothing pops when the item changes (web `data-sliding` / `data-entering`).
    @State private var overlaysFaded = false
    /// Measured per post: its two-line caption preview is really cut.
    @State private var captionCut: [String: Bool] = [:]
    /// The viewer starts with sound; the feed's muted autoplay never carries over.
    @State private var muted = false
    @State private var playback = PostVideoPlayback()
    @State private var scrubTime: Double?
    @State private var scale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var posterRatio: CGFloat = 1.5
    @State private var slide: CGSize?
    @State private var closingPull: CGSize?
    @State private var wheelTime: TimeInterval = 0
    @State private var wheelDistance: CGFloat = 0
    @State private var wheelUsed = false
    @GestureState private var pinch: CGFloat = 1
    @State private var touchPinch: CGFloat = 1
    @GestureState private var drag: CGSize = .zero
    @FocusState private var keyboardFocused: Bool

    /// Refined design: the colour of the picture on screen.
    @State private var tint: UInt32?

    static let stageColor = Color.hex(0x151515)
    private var pinchFactor: CGFloat { pinch * touchPinch }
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
        attachmentIndex + 1 < attachmentCount(post) || currentIndex + 1 < posts.count
    }
    /// The last item, where going down closes the viewer instead (web: Next shows for `onEnd` too).
    private var endsHere: Bool { closesPastEnd && draft == nil && !canGoForward }
    private func step(_ direction: Int) -> PostViewerStep {
        PostViewerFlow.step(direction, post: currentIndex, attachment: attachmentIndex, posts: posts.count,
                            count: { attachmentCount(model.postById(posts[$0].id) ?? posts[$0]) },
                            closesPastEnd: closesPastEnd && draft == nil)
    }
    /// A post's attachments in this viewer (draft mode: the composer's).
    private func attachmentCount(_ item: Post) -> Int { draft?.items.count ?? item.attachments?.count ?? item.mediaCount ?? 0 }
    /// Draft mode: the composer attachment shown.
    private var draftItem: PreparedPostMedia? {
        guard let items = draft?.items, items.indices.contains(attachmentIndex) else { return nil }
        return items[attachmentIndex]
    }

    var body: some View {
        GeometryReader { proxy in
            let item = post
            let pull = pullProgress(in: proxy.size)
            ZStack(alignment: .topLeading) {
                if RefinedDesign.isOn {
                    RefinedViewerBackdrop(tint: tint).opacity(1 - pull * 0.85).ignoresSafeArea()
                } else {
                    Self.stageColor.opacity(1 - pull * 0.85).ignoresSafeArea()
                }
                let room = mediaRoom(proxy)
                stage(item, size: room.size)
                    .offset(y: room.minY)
                    .focusable()
                    .focused($keyboardFocused)
                    .focusEffectDisabled()
                if GuestPreviewLabel.enabled, model.fixtures.posts.contains(where: { $0.id == item.id }) {
                    GuestPreviewLabel(overlay: true)
                        .padding(.top, 68)
                        .padding(.leading, 16)
                        .allowsHitTesting(false)
                }
                anyChrome(item, proxy: proxy)
                    .opacity(immersive ? 0 : 1 - pull)
                    .allowsHitTesting(!immersive)
                    .accessibilityHidden(immersive)
            }
            #if os(iOS)
            .onTrackedPinch(changed: { value in
                if !captionOpen && !commentsOpen { touchPinch = value }
            }) { value in
                touchPinch = 1
                if !captionOpen && !commentsOpen {
                    commitPinch(value, size: proxy.size, fitted: mediaFit(in: proxy.size))
                }
            }
            #endif
            .opacity(shown ? 1 : 0)
            .scaleEffect(shown || reduced ? 1 : 0.98)
            .onKeyPress(.leftArrow) { arrow(-1) }
            .onKeyPress(.rightArrow) { arrow(1) }
            .onKeyPress(.upArrow) { move(-1, size: proxy.size) ? .handled : .ignored }
            .onKeyPress(.downArrow) { move(1, size: proxy.size) ? .handled : .ignored }
        }
        // The comments drawer's options menu, report sheet and delete dialog show over the viewer
        // (the shell's layers sit under the cover; web ActionsMenu/ReportSheet inside the viewer).
        .modifier(PostActionsHost(onPostHidden: { if $0 == post.id { leave() } }, details: RefinedDesign.isOn))
        .showsLockdownNotice()
        .environment(\.colorScheme, .dark)
        .presentationBackground(.clear)
        .interactiveDismissDisabled()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(draft == nil ? L10n.Posts.a11yFullscreenMedia : L10n.Posts.a11yAttachmentPreview)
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
        .onAppear {
            attachmentIndex = min(max(0, draft?.index ?? openingAttachment), max(0, attachmentCount(post) - 1))
            loadMedia()
            DispatchQueue.main.async {
                keyboardFocused = true
                animate(reduced, Motion.page(reduced:)) { shown = true }
            }
        }
        // Closed: the feed gets its ambient, muted autoplay back (the session switch runs off the main thread).
        .onDisappear { playback.finish() }
        .onChange(of: muted) { _, value in playback.mute(value) }
        .onChange(of: model.liveMediaRevision) { _, _ in
            if draft == nil { model.loadFullLiveMedia(post.id) }
            loadVideoIfReady()
        }
        // Draft mode: an edit replaced an attachment (new id and size) or one was removed.
        .onChange(of: draft?.items.map(\.id) ?? []) { _, ids in
            if attachmentIndex >= ids.count { attachmentIndex = max(0, ids.count - 1) }
            if ids.isEmpty { leave() } else { posterRatio = imageRatio(post) }
        }
    }

    // MARK: Media and gestures

    private func stage(_ item: Post, size: CGSize) -> some View {
        let zoom = clampScale(scale * pinchFactor)
        let fit = mediaFit(in: size)
        let translation = boundedOffset(CGSize(width: offset.width + drag.width, height: offset.height + drag.height),
                                        scale: zoom, viewport: size, fitted: fit)
        let pulling = closingPull ?? dismissalOffset(drag)
        let movement = slide ?? pulling ?? (zoom == 1 && pinchFactor == 1 ? browseOffset(drag) : .zero)
        let pull = pullProgress(in: size)
        return ZStack {
            Color.clear.contentShape(Rectangle())
            // The current item and its neighbours, always rendered (so the next one's image is
            // loaded and decoded before it slides in) and keyed by what they show, so the next
            // item's view becomes the current one without being rebuilt (no blank frame).
            ForEach(strip(item)) { entry in
                let current = entry.position == 0
                slot(entry, current: current)
                    .frame(width: size.width, height: size.height)
                    .opacity(pulling == nil || current ? 1 : 0)
                    .scaleEffect(current ? zoom * (1 - pull * 0.2) : 1)
                    .offset(current ? translation : .zero)
                    .offset(y: CGFloat(entry.position) * size.height)
                    .accessibilityHidden(!current)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: size.width, height: size.height)
        .offset(movement)
        .frame(width: size.width, height: size.height)
        .clipped()
        .contentShape(Rectangle())
        .gesture(taps)
        #if os(macOS)
        .simultaneousGesture(magnification(size, fitted: fit))
        #endif
        .simultaneousGesture(pan(size, fitted: fit))
        #if os(macOS)
        .background {
            PostMediaWheelView { event in receiveWheel(event, size: size, fitted: fit) }
            .allowsHitTesting(false)
        }
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("media-stage")
        .accessibilityValue(zoom > 1 ? L10n.Posts.a11yZoomedIn : L10n.Posts.a11yActualSize)
        .accessibilityAction(named: Text(immersive ? "Show controls" : "Hide controls")) { toggleImmersive() }
        .accessibilityAction(named: Text(scale > 1 ? "Reset zoom" : "Zoom in")) { toggleZoom() }
        .accessibilityAction(named: Text(L10n.Posts.a11yCloseFullscreen)) { leave() }
    }

    /// One item of the strip: -1 above, 0 current, 1 below.
    private struct StripItem: Identifiable {
        let id: String
        let post: Post
        let attachment: PostAttachment?
        let draftItem: PreparedPostMedia?
        let position: Int
    }

    private func stripKey(_ item: Post, _ attachment: PostAttachment?, _ draftItem: PreparedPostMedia?) -> String {
        if let draftItem { return "draft-\(draftItem.id)" } // i18n-ignore: id
        if let attachment { return "attachment-\(attachment.id.uuidString)" } // i18n-ignore: id
        return "post-\(item.id)" // i18n-ignore: id
    }

    private func strip(_ item: Post) -> [StripItem] {
        var entries: [StripItem] = []
        for position in [-1, 0, 1] {
            let entry: StripItem
            if position == 0 {
                entry = StripItem(id: stripKey(item, local, draftItem), post: item, attachment: local, draftItem: draftItem, position: 0)
            } else if let next = neighbor(position) {
                entry = StripItem(id: stripKey(next.0, next.1, next.2), post: next.0, attachment: next.1, draftItem: next.2, position: position)
            } else {
                continue
            }
            if !entries.contains(where: { $0.id == entry.id }) { entries.append(entry) }
        }
        return entries
    }

    /// The poster stays underneath until the video's first frame is on screen, then the video
    /// fades in over it (web: poster until `loadeddata`, then a 120 ms fade; no size jump).
    private func slot(_ entry: StripItem, current: Bool) -> some View {
        let videoShown = current && playback.active && playback.ready && !playback.inPiP
        return ZStack {
            poster(entry.post, attachment: entry.attachment, draftItem: entry.draftItem)
                .opacity(videoShown ? 0 : 1)
                .accessibilityHidden(videoShown)
            if current && playback.active {
                PostVideoSurface(playerLayer: playback.layer)
                    .opacity(videoShown ? 1 : 0)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(entry.post.imageAlt ?? L10n.Posts.altPostVideo)
                    .accessibilityIdentifier("post-video")
                    .accessibilityHidden(!videoShown)
            }
        }
        .animation(reduced ? nil : Self.overlayFade, value: videoShown)
        // Tests check the media, caption and buttons always belong to the same post.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(current ? "media-item-\(entry.post.id)" : "media-neighbour")
    }

    /// 120 ms out (with a slide, and the video's fade-in), 160 ms back in (web `--viewer-easing`).
    static let overlayFade = Animation.timingCurve(0.65, 0, 0.35, 1, duration: 0.12)
    static let overlayReturn = Animation.timingCurve(0.65, 0, 0.35, 1, duration: 0.16)

    private func mediaFit(in size: CGSize) -> CGSize {
        let ratio = playback.aspectRatio ?? posterRatio
        return CGSize(width: min(size.width, size.height * ratio), height: min(size.height, size.width / ratio))
    }

    private func poster(_ item: Post, attachment local: PostAttachment?, draftItem: PreparedPostMedia? = nil) -> some View {
        let placeholder = draftItem == nil && local == nil && item.video != nil && DemoMediaMode.replaces(item.video)
        return Group {
            if let draftItem, let files = draft?.files {
                // The prepared full photo (or the video's poster) from the draft folder.
                DraftViewerImage(url: files.url(draftItem, draftItem.isVideo ? .poster : .full))
            } else if let local {
                // The full photo (or the video's full poster) over the feed size (web PostMediaViewer).
                LocalPostImage(attachment: local, part: local.isVideo ? .poster : .full, contentMode: .fit)
                    .checkingSensitive(from: item.authorId)
            } else if PostsMediaGrid.hasMedia(item) {
                WebPhoto(path: item.image ?? "media:post/\(item.id)", contentMode: .fit, placeholderKey: "post/\(item.id)", // i18n-ignore: id
                         shape: item.mediaLayout == "portrait" ? .portrait : .landscape)
            }
        }
            .overlay {
                if placeholder { PostPlaySymbol(size: 60) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(draftItem.map { $0.isVideo ? L10n.Posts.a11yVideoPreview : L10n.Posts.a11yPhotoPreview }
                ?? item.imageAlt ?? (local?.isVideo == true || item.video != nil ? L10n.Posts.altPostVideo : L10n.Posts.altPhoto))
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
        if let draftItem { return CGFloat(draftItem.width) / max(1, CGFloat(draftItem.height)) }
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
            .onEnded { value in commitPinch(value.magnification, size: size, fitted: fitted) }
    }

    private func commitPinch(_ magnification: CGFloat, size: CGSize, fitted: CGSize) {
        guard case .zoom(let next) = ViewerZoom.afterPinch(current: Double(scale), magnification: Double(magnification)) else {
            leave(); return
        }
        scale = CGFloat(next)
        offset = boundedOffset(offset, scale: scale, viewport: size, fitted: fitted)
    }

    private func pan(_ size: CGSize, fitted: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 14)
            .updating($drag) { value, live, _ in
                if slide == nil { live = value.translation }
            }
            .onEnded { value in
                guard pinchFactor == 1, slide == nil else { return }
                if scale > 1 {
                    offset = boundedOffset(CGSize(width: offset.width + value.translation.width,
                                                  height: offset.height + value.translation.height),
                                           scale: scale, viewport: size, fitted: fitted)
                    return
                }
                guard !commentsOpen, !captionOpen || immersive else { return }
                if let pull = dismissalOffset(value.translation) {
                    let sideways = abs(value.translation.width) > abs(value.translation.height)
                    let direction: CGFloat = pull.height < 0 ? -1 : 1
                    let distance = sideways ? pull.width : abs(pull.height)
                    let extent = sideways ? size.width : size.height
                    let velocity = (sideways ? value.velocity.width : direction * value.velocity.height) / 1000
                    if PostViewerFlow.shouldDismiss(distance: distance, extent: extent, velocity: velocity) {
                        if !reduced {
                            closingPull = pull
                            withAnimation(Motion.small(reduced: false)) {
                                closingPull = CGSize(width: sideways ? pull.width + extent * 0.35 : pull.width,
                                                     height: sideways ? pull.height : pull.height + direction * extent * 0.35)
                            }
                        }
                        leave(pastEnd: !sideways && direction < 0 && endsHere)
                    }
                    return
                }
                let y = value.translation.height
                guard abs(y) >= abs(value.translation.width) else { return }
                if abs(y) > 65 { move(y < 0 ? 1 : -1, size: size, from: browseOffset(value.translation)) }
            }
    }

    private func dismissalOffset(_ translation: CGSize) -> CGSize? {
        guard draft == nil, scale == 1, pinchFactor == 1, slide == nil, !commentsOpen, !captionOpen else { return nil }
        let (x, y) = (translation.width, translation.height)
        if abs(x) > abs(y) { return x > 0 ? CGSize(width: x, height: y * 0.5) : nil }
        if (y > 0 && !canGoBack) || (y < 0 && !canGoForward) { return CGSize(width: x * 0.5, height: y) }
        return nil
    }

    private func pullProgress(in size: CGSize) -> CGFloat {
        guard let pull = closingPull ?? dismissalOffset(drag) else { return 0 }
        return min(1, max(abs(pull.width) / max(1, size.width), abs(pull.height) / max(1, size.height)))
    }

    private func browseOffset(_ translation: CGSize) -> CGSize {
        // Only vertical drags follow the finger; sideways drags leave the item in place.
        guard !captionOpen, !commentsOpen, abs(translation.height) >= abs(translation.width) else { return .zero }
        let distance = translation.height
        // Like web: the item follows the finger only when there is a neighbour that way.
        // Pulling down with no previous item is the close gesture (handled on release).
        let allowed = distance < 0 ? canGoForward : canGoBack
        // On the last item a pull up follows at 0.72 (and shrinks): letting go closes onto what follows.
        if distance < 0 && endsHere { return CGSize(width: 0, height: distance * 0.72) }
        return CGSize(width: 0, height: allowed ? distance : distance * 0.18)
    }

    private func neighbor(_ direction: Int) -> (Post, PostAttachment?, PreparedPostMedia?)? {
        let attachment = attachmentIndex + direction
        if let items = draft?.items {
            return items.indices.contains(attachment) ? (post, nil, items[attachment]) : nil
        }
        if let attachments = post.attachments, attachments.indices.contains(attachment) {
            return (post, attachments[attachment], nil)
        }
        let adjacent = currentIndex + direction
        guard posts.indices.contains(adjacent) else { return nil }
        let fallback = posts[adjacent]
        let item = model.postById(fallback.id) ?? fallback
        return (item, direction < 0 ? item.attachments?.last : item.attachments?.first, nil)
    }

    // The zoom rules are shared with the chat viewer (SocialHubKit ViewerZoom).
    private func clampScale(_ zoom: CGFloat) -> CGFloat { CGFloat(ViewerZoom.clamp(Double(zoom))) }

    private func boundedOffset(_ position: CGSize, scale: CGFloat, viewport: CGSize, fitted: CGSize) -> CGSize {
        let b = ViewerZoom.bounded(x: Double(position.width), y: Double(position.height), scale: Double(scale),
                                   viewport: (Double(viewport.width), Double(viewport.height)),
                                   fitted: (Double(fitted.width), Double(fitted.height)))
        return CGSize(width: CGFloat(b.x), height: CGFloat(b.y))
    }

    private func toggleZoom() {
        animate(reduced, Motion.small(reduced:)) {
            scale = CGFloat(ViewerZoom.toggled(Double(scale)))
            offset = .zero
        }
    }

    private func toggleImmersive() {
        keyboardFocused = true
        animate(reduced, Motion.small(reduced:)) { immersive.toggle() }
    }

    /// Left and Right only seek a video; moving between items is Up and Down only.
    private func arrow(_ direction: Int) -> KeyPress.Result {
        guard !commentsOpen, playback.active else { return .ignored }
        playback.seek(playback.time + Double(direction * 5))
        return .handled
    }

    @discardableResult
    private func move(_ direction: Int, size: CGSize, from: CGSize = .zero) -> Bool {
        guard slide == nil, shown, !commentsOpen, !captionOpen else { return false }
        let target = step(direction)
        switch target {
        case .none: return false
        case .end:
            // Past the last post: close (eased) and let the list show what follows.
            leave(pastEnd: true)
            return true
        case .attachment, .post: break
        }
        func select() {
            switch target {
            case .attachment(let next): attachmentIndex = next
            case .post(let next, let attachment):
                index = next
                attachmentIndex = attachment
            case .end, .none: break
            }
            // `immersive` is deliberately left alone: hidden controls stay hidden on the next item.
            scale = 1
            offset = .zero
            captionOpen = false
            commentsOpen = false
            scrubTime = nil
            slide = nil
            loadMedia()
        }
        if reduced {
            select()
        } else {
            slide = from
            let sign = -CGFloat(direction)
            // The overlays fade out with the slide and the next item's fade in (no pop).
            withAnimation(Self.overlayFade) { overlaysFaded = true }
            withAnimation(Motion.page(reduced: false), completionCriteria: .logicallyComplete) {
                slide = CGSize(width: 0, height: size.height * sign)
            } completion: {
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { select() }
                withAnimation(Self.overlayReturn) { overlaysFaded = false }
            }
        }
        return true
    }

    #if os(macOS)
    private func receiveWheel(_ event: NSEvent, size: CGSize, fitted: CGSize) -> Bool {
        guard !captionOpen, !commentsOpen else { return false }
        let delta = event.scrollingDeltaY
        if event.modifierFlags.contains(.command) || event.modifierFlags.contains(.control) {
            let next = scale * exp(delta * 0.02)
            if next <= 0.85 { leave(); return true }
            scale = clampScale(next)
            offset = boundedOffset(offset, scale: scale, viewport: size, fitted: fitted)
            return true
        }
        // Trackpad scrolling follows the one swipe axis too: sideways scrolling never changes the item.
        guard scale == 1, delta != 0, abs(delta) >= abs(event.scrollingDeltaX) else { return false }
        if event.phase.contains(.began) || event.timestamp - wheelTime > 0.18 {
            wheelDistance = 0
            wheelUsed = false
        }
        wheelTime = event.timestamp
        if !wheelUsed {
            wheelDistance += delta
            if abs(wheelDistance) >= 28 { wheelUsed = move(wheelDistance < 0 ? 1 : -1, size: size) }
        }
        return true
    }
    #endif

    private func loadMedia() {
        posterRatio = imageRatio(post)
        // A live post's full photo or video loads only now (web `loadFullMedia`).
        if draft == nil { model.loadFullLiveMedia(post.id) }
        // The neighbours' images are read ahead too (web: the next item is decoded before it slides in).
        for direction in [-1, 1] {
            if let attachment = neighbor(direction)?.1 {
                LocalPostImage.prefetch(model.postMedia, attachment, attachment.isVideo ? .poster : .full)
            }
        }
        loadedVideo = nil
        loadVideoIfReady()
        loadTint()
    }

    /// Plays a local or live video once its file is on this device (a live one arrives after
    /// `loadFullLiveMedia`; the poster shows until then).
    private func loadVideoIfReady() {
        if let draft {
            // Draft mode: the prepared video from the draft folder; a photo needs no player.
            let key = draftItem.map { "draft-\($0.id)" } ?? "draft-\(attachmentIndex)" // i18n-ignore: id
            guard loadedVideo != key else { return }
            loadedVideo = key
            if let item = draftItem, item.isVideo {
                playback.load(nil, localURL: draft.files.url(item, .full), muted: muted)
            } else {
                playback.load(nil, localURL: nil, muted: muted)
            }
            return
        }
        if let url = model.publicVideoURL(post: post.id, position: attachmentIndex) {
            let key = url.absoluteString
            guard loadedVideo != key else { return }
            loadedVideo = key
            playback.load(nil, localURL: url, muted: muted)
        } else if let local, local.isVideo {
            guard model.postMedia.exists(local, .full), loadedVideo != local.id.uuidString else { return }
            loadedVideo = local.id.uuidString
            playback.load(post.video, localURL: model.postMedia.url(local, .full), muted: muted)
        } else {
            let key = "post-\(post.id)-\(attachmentIndex)" // i18n-ignore: id
            guard loadedVideo != key else { return }
            loadedVideo = key
            playback.load(post.video, localURL: nil, muted: muted)
        }
    }

    private func leave(postId: String? = nil, pastEnd: Bool = false) {
        let opened = posts.indices.contains(initialIndex) ? posts[initialIndex].id : post.id
        let last = post.id
        dismiss {
            if let postId, let onPost { onPost(postId) }
            else {
                // The list lands on the post last viewed, or past the end on what follows it.
                if draft == nil { onExit?(PostViewerExit(opened: opened, last: last, ended: pastEnd)) }
                close()
            }
        }
    }

    private func dismiss(_ complete: @escaping () -> Void) {
        guard shown else { return }
        withAnimation(Motion.page(reduced: reduced), completionCriteria: .logicallyComplete) {
            shown = false
        } completion: { complete() }
    }

    // MARK: Refined design

    private func layout(_ proxy: GeometryProxy) -> RefinedViewerLayout {
        RefinedViewerLayout(size: proxy.size, safe: proxy.safeAreaInsets, comments: commentsOpen)
    }

    /// The picture's room: all of it, or what the comments leave (refined).
    private func mediaRoom(_ proxy: GeometryProxy) -> CGRect {
        RefinedDesign.isOn ? layout(proxy).media : CGRect(origin: .zero, size: proxy.size)
    }

    @ViewBuilder private func anyChrome(_ item: Post, proxy: GeometryProxy) -> some View {
        if RefinedDesign.isOn {
            refinedChrome(item, layout: layout(proxy))
        } else {
            chrome(item, size: proxy.size)
        }
    }

    private func loadTint() {
        guard RefinedDesign.isOn, draft == nil else { return }
        let item = post, attachment = local, store = model.postMedia
        Task { @MainActor in
            let found = await PictureLook.tint(of: item, attachment: attachment, store: store)
            if post.id == item.id, local?.id == attachment?.id { tint = found }
        }
    }

    private func refinedChrome(_ item: Post, layout: RefinedViewerLayout) -> some View {
        let faded = overlaysFaded ? 0.0 : 1.0
        return ZStack(alignment: .topLeading) {
            VStack(spacing: 0) {
                Spacer(minLength: 0)
                footer(item, height: layout.size.height, layout: layout)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("media-footer-\(item.id)")
            }
            .modifier(GivesWay(hidden: layout.covered, opacity: faded))
            if draft == nil {
                refinedActions(item)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("media-actions-\(item.id)")
                    .padding(.bottom, layout.wide ? 40 : layout.bottom)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: layout.wide ? .trailing : .bottomTrailing)
                    .padding(.trailing, RefinedViewerLayout.side + layout.panelRoom)
                    .modifier(GivesWay(hidden: layout.covered, opacity: faded))
            }
            if layout.wide { refinedArrows(item, layout: layout).opacity(faded) }
            refinedTop(item, layout: layout, faded: faded)
            if commentsOpen {
                RefinedViewerComments(post: item, layout: layout, close: closeComments)
                    .environment(\.colorScheme, theme.isDark ? .dark : .light)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .transition(reduced ? .opacity : .move(edge: layout.wide ? .trailing : .bottom))
                    .zIndex(3)
            }
        }
    }

    private func refinedTop(_ item: Post, layout: RefinedViewerLayout, faded: Double) -> some View {
        HStack(spacing: 10) {
            RefinedViewerButton(icon: .x, label: L10n.Posts.a11yCloseFullscreen, size: 52, iconSize: 24, identifier: "close-media") { leave() }
            Spacer(minLength: 0)
            if draft == nil, !layout.covered, PostAI.mediaIsAi(item, position: attachmentIndex) { AiLabel().opacity(faded) }
            if showsPostOptions(item) { PostOptionsButton(post: item, viewer: true).opacity(faded) }
        }
        .padding(.top, layout.top)
        .padding(.leading, RefinedViewerLayout.side)
        .padding(.trailing, RefinedViewerLayout.side + layout.panelRoom)
    }

    private func refinedActions(_ item: Post) -> some View {
        VStack(spacing: 12) {
            PostLikeButton(liked: item.liked, likes: item.likes, fullscreen: true) {
                if !item.liked { Haptics.like() }
                model.togglePostLike(item.id)
            }
            .id(item.id)
            .disabled(model.guest.active)
            .accessibilityIdentifier("media-like")
            RefinedViewerButton(icon: .messageCircle, label: L10n.Posts.a11yShowComments, count: item.comments.count,
                                identifier: "media-comments") {
                if commentsOpen { closeComments() } else { openComments() }
            }
            .accessibilityValue(L10n.Posts.a11yCommentCount(count: item.comments.count))
            if model.showsShareAction(item) {
                RefinedViewerButton(icon: .share2, label: L10n.Posts.share, identifier: "media-share") { shareOpen = true }
                    .background { if shareOpen { PostShare(post: item, close: { shareOpen = false }) } }
            }
        }
    }

    /// Wide windows only: on phone and iPad a swipe changes the post.
    private func refinedArrows(_ item: Post, layout: RefinedViewerLayout) -> some View {
        let forward = canGoForward || endsHere
        let away = layout.arrow(buttons: draft != nil ? 0 : model.showsShareAction(item) ? 3 : 2)
        return ZStack {
            if canGoBack {
                RefinedViewerButton(icon: .chevronUp, label: L10n.Posts.a11yPreviousMedia, size: 48, iconSize: 22,
                                    identifier: "media-previous") { move(-1, size: layout.media.size) }
                    .offset(y: -away)
            }
            if forward {
                RefinedViewerButton(icon: .chevronDown, label: L10n.Posts.a11yNextMedia, size: 48, iconSize: 22,
                                    identifier: "media-next") { move(1, size: layout.media.size) }
                    .offset(y: away)
            }
        }
        .padding(.bottom, 40)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .padding(.trailing, RefinedViewerLayout.side + 4 + layout.panelRoom)
    }

    /// Hidden for the eye, the finger and VoiceOver while the comments cover it.
    private struct GivesWay: ViewModifier {
        let hidden: Bool
        let opacity: Double

        func body(content: Content) -> some View {
            content.opacity(hidden ? 0 : opacity).allowsHitTesting(!hidden).accessibilityHidden(hidden)
        }
    }

    // MARK: Chrome

    private func chrome(_ item: Post, size: CGSize) -> some View {
        let wide = size.width >= AppShell.wideBreakpoint
        let extra = model.showsShareAction(item) ? 1 : 0
        let arrowOffset = CGFloat(PostViewerLayout.arrowCentreOffset(draft: draft != nil))
            + (draft == nil ? CGFloat(extra) * CGFloat(PostViewerLayout.actionHeight + PostViewerLayout.actionGap) / 2 : 0)
        let faded = overlaysFaded ? 0.0 : 1.0
        return ZStack(alignment: .topLeading) {
            if captionOpen || commentsOpen {
                Color.black.opacity(0.48)
                    .ignoresSafeArea()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            VStack(spacing: 0) {
                HStack {
                    circleButton("xmark", label: L10n.Posts.a11yCloseFullscreen, identifier: "close-media") { leave() }
                    Spacer()
                    // "AI generated" for this item only, level with the close button (web `.viewer-ai`).
                    if draft == nil, PostAI.mediaIsAi(item, position: attachmentIndex) { AiLabel().opacity(faded) }
                    // Secondary actions (report, hide) in "…" at the top right, like the close
                    // button (web `.viewer-options`; AGENTS.md "Design rules").
                    if showsPostOptions(item) {
                        PostOptionsButton(post: item, viewer: true).opacity(faded)
                    }
                }
                .padding(18)
                Spacer(minLength: 0)
                footer(item, height: size.height)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("media-footer-\(item.id)")
                    .opacity(faded)
            }
            // Like and comment on the right, stacked and vertically centred (web `.media-actions`).
            // Under an open caption they give way (web: the caption shade covers them), so they
            // never sit on the expanded caption's collapse button.
            if draft == nil {
                actions(item)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("media-actions-\(item.id)")
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    .padding(.trailing, 18)
                    .opacity(captionOpen ? 0 : faded)
                    .allowsHitTesting(!captionOpen)
                    .accessibilityHidden(captionOpen)
            }
            // Up and down keep a 28pt gap above and below that stack (web `--viewer-actions-half` + 28px).
            if (canGoBack || canGoForward || endsHere) && !commentsOpen && !captionOpen {
                let forward = canGoForward || endsHere
                ZStack {
                    chevronButton("chevron.up", label: L10n.Posts.a11yPreviousMedia, identifier: "media-previous") { move(-1, size: size) }
                        .opacity(canGoBack ? 1 : 0).disabled(!canGoBack).accessibilityHidden(!canGoBack)
                        .offset(y: -arrowOffset)
                    chevronButton("chevron.down", label: L10n.Posts.a11yNextMedia, identifier: "media-next") { move(1, size: size) }
                        .opacity(forward ? 1 : 0).disabled(!forward).accessibilityHidden(!forward)
                        .offset(y: arrowOffset)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                .padding(.trailing, 18 + CGFloat(PostViewerLayout.actionWidth - PostViewerLayout.arrowSize) / 2)
                .opacity(faded)
            }
            // Above the like and comment buttons (web z-index 3); it eases in and out (220 ms
            // ease-in-out; a side drawer on wide windows), a fade with Reduce Motion.
            if commentsOpen {
                drawer(item, wide: wide, height: size.height)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .transition(reduced ? .opacity : .move(edge: wide ? .trailing : .bottom))
                    .zIndex(3)
            }
        }
    }

    private func openComments(sharing: Bool = false) {
        self.sharing = sharing
        commentsClosing = false
        animate(reduced, Motion.small(reduced:)) {
            captionOpen = false
            commentsOpen = true
        }
    }

    private func closeComments() {
        commentsClosing = true
        withAnimation(Motion.small(reduced: reduced), completionCriteria: .removed) {
            commentsOpen = false
        } completion: {
            if !commentsOpen { commentsClosing = false }
        }
    }

    private func circleButton(_ symbol: String, label: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(RefinedDesign.isOn ? Color.white : theme.accent)
                .frame(width: 44, height: 44)
                .background(RefinedDesign.isOn ? RefinedViewerColors.round : theme.surface, in: Circle())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

    /// Up and down are hints, not buttons: a plain chevron on a small blurred, translucent disc
    /// (no border, no solid fill) inside the 44pt target. Web: `.viewer-previous/.viewer-next` with `::before` at inset 6px.
    private func chevronButton(_ symbol: String, label: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: 32, height: 32)
                .background {
                    ZStack {
                        Circle().fill(.ultraThinMaterial)
                        Circle().fill(Color.hex(0x141414).opacity(0.28))
                    }
                }
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

    private func actions(_ item: Post) -> some View {
        VStack(spacing: CGFloat(PostViewerLayout.actionGap)) {
            PostLikeButton(liked: item.liked, likes: item.likes, fullscreen: true) {
                if !item.liked { Haptics.like() }
                model.togglePostLike(item.id)
            }
            .id(item.id)
            .disabled(model.guest.active)
            .accessibilityIdentifier("media-like")
            Button {
                if commentsOpen && !sharing { closeComments() } else { openComments() }
            } label: {
                actionTile(icon: .comment, count: item.comments.count)
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(L10n.Posts.a11yShowComments)
            .accessibilityValue(L10n.Posts.a11yCommentCount(count: item.comments.count))
            .accessibilityIdentifier("media-comments")
            if model.showsShareAction(item) {
                Button {
                    shareOpen = true
                } label: {
                    IconView(.share, size: 20)
                        .foregroundStyle(theme.accent)
                        .frame(width: CGFloat(PostViewerLayout.actionWidth), height: CGFloat(PostViewerLayout.actionHeight))
                        .background(theme.surface, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(L10n.Posts.share)
                .accessibilityIdentifier("media-share")
                .background { if shareOpen { PostShare(post: item, close: { shareOpen = false }) } }
            }
        }
    }

    private func showsPostOptions(_ item: Post) -> Bool {
        // Refined: always, it also has the post's details.
        if RefinedDesign.isOn { return draft == nil }
        return draft == nil && !model.guest.active && !model.isOwnPost(item) && model.canManagePost(item)
    }

    private func actionTile(icon: ShIcon, count: Int) -> some View {
        HStack(spacing: 5) {
            IconView(icon, size: 20)
            Text("\(count)").font(.lexend(11.2))
        }
        .foregroundStyle(theme.accent)
        .frame(width: CGFloat(PostViewerLayout.actionWidth), height: CGFloat(PostViewerLayout.actionHeight))
        .background(theme.surface, in: RoundedRectangle(cornerRadius: 14))
    }

    @ViewBuilder private func footer(_ item: Post, height: CGFloat, layout: RefinedViewerLayout? = nil) -> some View {
        if let layout {
            footerContent(item, height: height, layout: layout)
                .modifier(RefinedViewerFooterSurface(insets: layout.text(draft: draft != nil)))
        } else {
            currentFooter(item, height: height)
        }
    }

    private func footerContent(_ item: Post, height: CGFloat, layout: RefinedViewerLayout?) -> some View {
        VStack(alignment: .leading, spacing: layout == nil ? 8 : 14) {
            if playback.active {
                if draft == nil, !captionOpen { audioSubtitles }
                playbackControls
            }
            if playback.failed {
                Text(L10n.Posts.videoError).font(.lexend(13))
            }
            if let draft {
                draftRow(draft)
            } else {
                if let clip = item.audioClip {
                    PostAudioPlayer(clip: clip, postID: item.id, autoplay: false) { playback.duck($0) }
                        .padding(.horizontal, -14)
                }
                if !SharedPostLink.gatheringReferences(in: item.text).text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    if let layout {
                        RefinedViewerText(text: captionText(item), size: layout.middle ? 18 : 16, maximum: height * 0.38)
                            .id(item.id)
                    } else {
                        caption(item, height: height)
                    }
                }
                if let document = local?.document {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(document.filename).font(.lexend(14, .semibold)).lineLimit(1).truncationMode(.middle)
                            Text([ChatFilesLogic.format(document.size), document.pages.map { "\($0) \($0 == 1 ? "page" : "pages")" }]
                                 .compactMap { $0 }.joined(separator: " · ")).font(.lexend(12))
                        }
                        Spacer(minLength: 0)
                        Button(L10n.Posts.downloadDocument) {
                            let position = attachmentIndex
                            Task { await model.downloadPostDocument(item, position: position, document: document) }
                        }
                        .buttonStyle(.pressable)
                        .accessibilityIdentifier("post-download-document")
                    }
                }
                authorRow(item)
            }
        }
    }

    private func currentFooter(_ item: Post, height: CGFloat) -> some View {
        footerContent(item, height: height, layout: nil)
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

    private var audioSubtitles: some View {
        VStack(alignment: .leading, spacing: 4) {
            if playback.subtitlesShown {
                TimelineView(.animation(paused: !playback.playing)) { _ in
                    let current = playback.currentTime
                    if let index = playback.subtitleWords.firstIndex(where: { $0.end > current }) {
                        let start = (index / 6) * 6
                        let line = playback.subtitleWords.dropFirst(start).prefix(6)
                        let caption = line.enumerated().reduce(into: AttributedString()) { caption, entry in
                            if entry.offset > 0 { caption += AttributedString(" ") }
                            var word = AttributedString(entry.element.text.trimmingCharacters(in: .whitespacesAndNewlines))
                            if playback.playing, start + entry.offset == index, entry.element.start <= current {
                                word.backgroundColor = Color.white.opacity(0.3)
                            }
                            caption += word
                        }
                        Text(caption)
                            .font(.lexend(13))
                            .accessibilityIdentifier("post-spoken-subtitles")
                    }
                }
            }
            HStack(spacing: 6) {
                if let status = playback.subtitleStatus {
                    Text(status).font(.lexend(13))
                }
                Spacer(minLength: 0)
                Button {
                    playback.toggleSubtitles()
                } label: {
                    Text(playback.preparingSubtitles ? L10n.Posts.transcribingAudio : playback.subtitlesShown ? L10n.Posts.hideSubtitles : L10n.Posts.showSubtitles)
                        .font(.lexend(13, .semibold)).foregroundStyle(theme.ink)
                        .padding(.horizontal, 13).frame(minHeight: 42)
                        .background(theme.surface, in: Capsule())
                }
                .buttonStyle(.pressable)
                .disabled(playback.preparingSubtitles)
                .accessibilityIdentifier("post-subtitle-toggle")
            }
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
        .accessibilityLabel(L10n.Posts.a11ySeekVideo)
        .accessibilityValue(L10n.Posts.videoTimeOf(time: timestamp(scrubTime ?? playback.time), duration: timestamp(playback.duration)))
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
    private func caption(_ item: Post, height: CGFloat) -> some View {
        let text = SearchHighlight.text(SharedPostLink.gatheringReferences(in: item.text).text, query: query, theme: theme)
        let toggle = PostViewerCaption.showsToggle(truncated: captionCut[item.id] ?? false, captionOpen: captionOpen,
                                                   commentsOpen: commentsOpen, commentsClosing: commentsClosing)
        if captionOpen {
            HStack(alignment: .top, spacing: 8) {
                ScrollView {
                    Text(text)
                        .font(.lexend(15))
                        .lineSpacing(4)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.visible)
                .frame(height: min(height * 0.48, 350))
                .accessibilityIdentifier("media-caption-expanded")
                if toggle { captionButton }
            }
        } else {
            // "Show full text" only when the two lines really cut the caption (measured, and again
            // whenever the width changes), and never while the comments are open or closing.
            ViewerCaptionPreview(text: text, report: { cut in captionCut[item.id] = cut }) {
                if toggle { captionButton }
            }
            .id(item.id)
        }
    }

    private var captionButton: some View {
        circleButton(captionOpen ? "chevron.up" : "chevron.down",
                     label: captionOpen ? "Collapse caption" : "Expand caption", identifier: "media-caption-toggle") {
            animate(reduced, Motion.page(reduced:)) { captionOpen.toggle() }
        }
    }

    /// Draft mode (web `.viewer-draft`): "Applying your edits…" while an edit is applied and Edit
    /// for photos, at the bottom right.
    private func draftRow(_ draft: DraftViewerMedia) -> some View {
        let item = draftItem
        let busy = item.map { draft.busy.contains($0.id) } ?? false
        return HStack(spacing: 12) {
            if busy {
                Text(L10n.Posts.applyingEdits)
                    .font(.lexend(14))
                    .accessibilityIdentifier("media-draft-status")
            }
            Spacer(minLength: 0)
            if let item, item.kind == .image, item.document == nil, let onEdit = draft.onEdit {
                Button { onEdit(item.id) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "pencil").font(.system(size: 15, weight: .semibold))
                        Text(L10n.Posts.edit)
                    }
                    .font(.lexend(14, .bold))
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background(.white.opacity(0.15), in: Capsule())
                }
                .buttonStyle(.pressable)
                .disabled(busy)
                .accessibilityLabel(L10n.Posts.edit)
                .accessibilityIdentifier("media-edit")
            }
        }
        .frame(minHeight: 44)
    }

    private func authorRow(_ item: Post) -> some View {
        TimelineView(.periodic(from: .now, by: 60)) { _ in
            if RefinedDesign.isOn {
                refinedAuthorRow(item, time: PostTime.label(item, now: Date()))
            } else {
                authorRow(item, time: PostTime.label(item, now: Date()))
            }
        }
    }

    private func openAuthor(_ item: Post) {
        dismiss {
            close()
            closeContainer?()
            animate(reduced, Motion.page(reduced:)) { model.openPostAuthor(item.authorId) }
        }
    }

    private func refinedAuthorRow(_ item: Post, time: String) -> some View {
        let author = model.person(item.authorId)
        let name = author.map { DisplayName.postAuthor($0, post: item, own: model.isOwnPost(item)) } ?? ""
        return HStack(spacing: 12) {
            RefinedViewerAuthor(post: item, author: author, name: name, time: time) { openAuthor(item) }
            if onPost != nil {
                Button { leave(postId: item.id) } label: {
                    Text(L10n.Posts.viewPost).font(RefinedText.smallStrong)
                        .padding(.horizontal, 14).frame(minHeight: 44)
                        .background(RefinedViewerColors.round, in: Capsule())
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("media-view-post")
            }
        }
    }

    private func captionText(_ item: Post) -> AttributedString {
        SearchHighlight.text(SharedPostLink.gatheringReferences(in: item.text).text, query: query, theme: theme)
    }

    private func authorRow(_ item: Post, time: String) -> some View {
        let author = model.person(item.authorId)
        // The name the post's audience sees (web `postAuthorName`): public posts the username.
        let name = author.map { DisplayName.postAuthor($0, post: item, own: model.isOwnPost(item)) } ?? ""
        return HStack(spacing: 8) {
            Button {
                dismiss {
                    close()
                    closeContainer?()
                    animate(reduced, Motion.page(reduced:)) { model.openPostAuthor(item.authorId) }
                }
            } label: {
                HStack(spacing: 10) {
                    Avatar(path: author?.avatar, size: 40, id: author?.id, name: author?.name)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(SearchHighlight.text(name, query: query, theme: theme)).font(.lexend(15, .bold)).lineLimit(1)
                        Text(time).font(.lexend(11)).foregroundStyle(.white.opacity(0.78)).lineLimit(1)
                    }
                }
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel([name, time].joined(separator: ", "))
            .accessibilityIdentifier("media-author")
            .accessibilityHint(L10n.Posts.a11yOpensProfile)
            Spacer(minLength: 0)
            PostAudienceDetailsButton(post: item)
            if onPost != nil {
                Button { leave(postId: item.id) } label: {
                    Text(L10n.Posts.viewPost)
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
        ScrollView {
            PostComments(post: item)
        }
            .scrollIndicators(.hidden)
            .padding(.top, 52)
            .frame(maxWidth: 420)
            .frame(height: wide ? height : min(height * 0.7, sharing ? 440 : 420), alignment: .top)
            .background(theme.surface.ignoresSafeArea(edges: .bottom))
            .clipShape(UnevenRoundedRectangle(topLeadingRadius: wide ? 0 : 23, topTrailingRadius: wide ? 0 : 23))
            .overlay(alignment: .topTrailing) {
                circleButton("xmark", label: sharing ? "Close sharing" : "Close comments", identifier: sharing ? "media-close-share" : "media-close-comments") { closeComments() }
                .padding(.trailing, 12)
                .padding(.top, 8)
            }
            .environment(\.colorScheme, theme.isDark ? .dark : .light)
    }
}

/// The caption's two-line preview, measured against its full height (web `truncated`: the
/// paragraph's scroll height against its client height, on every resize). Keyed by the post, so a
/// new post never shows the previous one's button.
private struct ViewerCaptionPreview<Toggle: View>: View {
    let text: AttributedString
    let report: (Bool) -> Void
    @ViewBuilder let toggle: () -> Toggle
    @State private var full: CGFloat = 0
    @State private var shown: CGFloat = 0

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(text)
                .font(.lexend(15))
                .lineSpacing(4)
                .lineLimit(2)
                .accessibilityIdentifier("media-caption")
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(alignment: .topLeading) {
                    // The whole caption at the same width, unseen: its height says whether two lines cut it.
                    Text(text)
                        .font(.lexend(15))
                        .lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                        .hidden()
                        .accessibilityHidden(true)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { full = $0 }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { shown = $0 }
            toggle()
        }
        .onChange(of: PostViewerCaption.isCut(full: Double(full), shown: Double(shown)), initial: true) { _, cut in
            report(cut)
        }
    }
}

/// Composer attachments in the viewer before posting (web PostMediaViewer `DraftViewerMedia`).
struct DraftViewerMedia {
    var items: [PreparedPostMedia]
    var files: PostDraftFiles
    /// The attachment shown first.
    var index: Int
    /// Ids whose edits are still being applied.
    var busy: Set<String> = []
    /// Photos only: open the editor for this attachment (nil while posting: no editing).
    var onEdit: ((String) -> Void)?
}

/// A prepared photo (or a video's poster) from the draft folder, fitted (the viewer's draft mode).
struct DraftViewerImage: View {
    let url: URL
    @State private var data: Data?

    var body: some View {
        Group {
            if let image = PlatformImage.image(data) {
                image.resizable().scaledToFit()
            } else {
                Color.clear
            }
        }
        .task(id: url) {
            let bytes = await Task.detached { try? Data(contentsOf: url) }.value
            if !Task.isCancelled { data = bytes }
        }
    }
}

#if os(macOS)
/// Trackpad pinch is handled by MagnifyGesture. Modifier-wheel uses the same bounded zoom.
private struct PostMediaWheelView: NSViewRepresentable {
    var onScroll: (NSEvent) -> Bool

    func makeNSView(context: Context) -> WheelSurface {
        let view = WheelSurface()
        view.onScroll = onScroll
        return view
    }

    func updateNSView(_ view: WheelSurface, context: Context) {
        view.onScroll = onScroll
    }

    static func dismantleNSView(_ view: WheelSurface, coordinator: ()) {
        view.removeMonitor()
    }

    final class WheelSurface: NSView {
        var onScroll: ((NSEvent) -> Bool)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            removeMonitor()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, event.window === self.window,
                      self.bounds.contains(self.convert(event.locationInWindow, from: nil)),
                      self.onScroll?(event) == true else { return event }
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
