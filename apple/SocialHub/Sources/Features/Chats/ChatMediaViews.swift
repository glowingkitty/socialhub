// Photos and videos in chats (docs/specs/chat-media.md): the bubble grid (final shape at once,
// the blurred preview until the decrypted thumb arrives, play icon and duration on videos, "+N",
// upload progress and "Not sent · Retry"; media sync, docs/specs/media-sync.md: "Not available on
// this device" with "Request from your other device", then "Requested · waiting for your other
// device"; an unknown sender's photo or video blurred with "Tap to download"; view-once and timed
// media keep "Expired") and the full-screen viewer (pinch and double-tap zoom, swipe up and down through every photo and video of the chat;
// past either end or a swipe to the right closes it, like the post viewer; videos autoplay muted and loop,
// and the share sheet with Save Image/Video to Photos and Save to Files).
//
// Web counterparts: frontend/src/lib/components/ChatMediaGrid.tsx (+ .css),
// frontend/src/lib/components/ChatMediaViewer.tsx (+ .css, PostMediaViewer.css),
// frontend/src/lib/media-sync.ts (copy)
import AVFoundation
import SwiftUI
import SocialHubKit

// MARK: - Bubble grid

struct ChatMediaGridView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    let chat: Conversation
    let message: Message
    let width: CGFloat
    var playInlineVideo = true
    let open: (Int) -> Void

    /// Photos and videos only (voice messages and files: ChatFilesView), by their index in the message.
    private var indices: [Int] { (message.media ?? []).indices.filter { ChatMediaLogic.isVisual(message.media![$0]) } }
    private var media: [ChatMedia] { indices.map { message.media![$0] } }

    var body: some View {
        let shown = Array(indices.prefix(ChatMediaLogic.shown).enumerated())
        VStack(alignment: .leading, spacing: 5) {
            ZStack(alignment: .bottom) {
                Group {
                    if media.count == 1 {
                        tile(indices[0], position: 0).aspectRatio(ChatMediaLogic.ratio(media), contentMode: .fit)
                    } else {
                        let columns = [GridItem(.flexible(), spacing: 3), GridItem(.flexible(), spacing: 3)]
                        LazyVGrid(columns: columns, spacing: 3) {
                            ForEach(shown, id: \.offset) { position, index in
                                tile(index, position: position).aspectRatio(1, contentMode: .fit)
                            }
                        }
                    }
                }
                if let upload = message.upload { uploadBar(upload) }
            }
            .frame(width: width)
            .clipShape(RoundedRectangle(cornerRadius: 12.8, style: .continuous))
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat-media-grid")
    }

    private func tile(_ index: Int, position: Int) -> some View {
        ChatMediaTile(chat: chat, message: message, index: index, more: ChatMediaLogic.more(media, at: position),
                      playInlineVideo: playInlineVideo) { open(index) }
    }

    private func uploadBar(_ upload: MessageUpload) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if upload.phase == .failed {
                Button {
                    Task { await model.uploadChatMedia(message.id) }
                } label: {
                    Text(L10n.Chats.notSentRetry).font(.lexend(12, .bold)).foregroundStyle(Color.hex(0xa52a2a))
                        .padding(.horizontal, 12.8).frame(minHeight: 30).background(Capsule().fill(.white))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("chat-media-retry")
            } else {
                Text(upload.phase == .preparing ? L10n.Chats.preparing : upload.phase == .sending ? L10n.Chats.sending
                     : L10n.Chats.uploading(percent: L10nFormat.number(upload.total > 0 ? 100 * upload.done / upload.total : 0)))
                    .font(.lexend(12)).foregroundStyle(.white)
                if upload.phase == .uploading {
                    ProgressView(value: Double(upload.done), total: Double(max(upload.total, 1))).tint(.white)
                        .accessibilityLabel(L10n.Chats.a11yUploadProgress)
                }
            }
        }
        .padding(.horizontal, 9.6).padding(.vertical, 7.2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat-media-upload")
    }
}

/// One tile: the blurred preview, then the decrypted thumb fading in.
private struct DecodedChatThumbnail: @unchecked Sendable {
    let image: CGImage?
}

/// Bounded, decoded display sizes. Expiring files skip the cache. Revocation and account
/// changes invalidate in-flight decodes along with the already displayed sizes.
@MainActor
final class ChatThumbnails {
    static let shared = ChatThumbnails()
    private let images = NSCache<NSString, CGImage>()
    private var revision: UInt64 = 0

    private init() {
        images.countLimit = 96
        images.totalCostLimit = 32 * 1024 * 1024
    }

    func clear() {
        revision &+= 1
        images.removeAllObjects()
    }

    func image(key: String?, pixels: Int, bytes: @escaping @Sendable () -> Data?) async -> CGImage? {
        let cacheKey = key.map { "\(pixels)/\($0)" as NSString }
        if let cacheKey, let image = images.object(forKey: cacheKey) { return image }
        let current = revision
        let decoded = await Task.detached(priority: .userInitiated) {
            DecodedChatThumbnail(image: ContactPhotoImaging.thumbnail(bytes(), maxPixels: pixels))
        }.value
        guard current == revision, !Task.isCancelled, let image = decoded.image else { return nil }
        if let cacheKey { images.setObject(image, forKey: cacheKey, cost: image.height * image.bytesPerRow) }
        return image
    }
}

struct ChatMediaTile: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.scenePhase) private var scenePhase
    @Environment(AppModel.self) private var model
    @AppStorage("blockStrangerNudes") private var protectStrangers = true
    let chat: Conversation
    let message: Message
    let index: Int
    let more: Int
    /// Chat info's grid (ChatInfoView.swift): its own label and id, and "▶ 0:14" on videos.
    var accessibility: String? = nil
    var identifier: String? = nil
    var compactVideo = false
    var playInlineVideo = false
    let open: () -> Void
    @Environment(\.displayScale) private var displayScale
    @State private var tileSize: CGSize = .zero
    @State private var thumb: CGImage?
    @State private var state = "loading"
    @State private var visible = false
    @State private var inlinePlayback = MutedInlinePlayback()
    @State private var temporaryVideo: URL?

    private var startInlineVideo: Bool {
        visible && !communityCheck && playInlineVideo && scenePhase == .active && state == "ready" &&
        item?.kind == .video && message.details?.expiry == nil && message.upload == nil
    }
    private var inlinePlaying: Bool { startInlineVideo && inlinePlayback.ready }

    private var item: ChatMedia? { message.media?[safe: index] }

    private var communityCheck: Bool { CommunityReviewPolicy.protects(chat, message) }
    private var blocksNudity: Bool { communityCheck || (protectStrangers && model.isStrangerPhoto(message, index: index)) }

    private var itemKey: String { MediaSyncLogic.itemKey(chat: chat.id, message: message.id, index: index) }
    private var cache: ChatMediaCache { ChatMediaCache.shared }

    var body: some View {
        Group {
            if state == "expired" {
                Text(L10n.Groups.expired).font(.lexend(12.8)).foregroundStyle(theme.muted)
                    .frame(maxWidth: .infinity, minHeight: 96, maxHeight: .infinity)
                    .background(theme.surfaceStrong)
                    .accessibilityLabel(L10n.Chats.tileExpired(label: label))
            } else if state == "unavailable" || state == "requested" {
                ChatMediaUnavailable(blur: item?.blur, requested: state == "requested", compact: tileSize.width < 150) {
                    model.requestMedia(chat.id, message.id, index)
                }
                .accessibilityIdentifier(identifier.map { "\($0)-unavailable" } ?? "chat-media-unavailable-\(index)") // i18n-ignore: automation identifier
            } else if state == "tap" {
                Button { model.allowMediaDownload(chat.id, message.id, index) } label: { tapContent }
                    .buttonStyle(.pressableFlat)
                    .accessibilityLabel("\(label). \(MediaSyncLogic.Copy.tapToDownload)")
                    .accessibilityIdentifier("chat-media-tap-\(index)")
            } else {
                Button(action: open) { content }
                    .buttonStyle(.pressableFlat)
                    // Like post media: a pinch opens the viewer with the zoom carrying on.
                    .onPinchOpen(open)
                    .accessibilityLabel(accessibility ?? label)
                    .accessibilityValue(inlinePlaying ? L10n.Chats.playingMuted : "")
                    .accessibilityIdentifier(identifier ?? "chat-media-tile-\(index)") // i18n-ignore: automation identifier
                    // Sensitive Content Warning (system setting): received photos from people who
                    // aren't close friends are checked on this device and blurred with "Show anyway".
                    .sensitiveImageGuard(key: "\(chat.id)/\(message.id)/\(index)",
                                         check: item?.kind == .image && !blocksNudity && model.checksImages(from: message.authorId),
                                         image: thumb, compact: true)
                    .strangerPhotoGuard(key: itemKey, enabled: blocksNudity,
                                        image: communityCheck && !visible ? nil : thumb,
                                        communitySender: communityCheck ? message.authorId : nil)
            }
        }
        .onScrollVisibilityChange(threshold: 0.5) { visible = $0 }
        .task(id: startInlineVideo) {
            if startInlineVideo { await loadInlineVideo() }
            else { stopInlineVideo() }
        }
        .onDisappear { stopInlineVideo() }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { tileSize = $0 }
        .task(id: "\(message.id)/\(index)/\(requestedPixels)/\(preferredPart.rawValue)/\(item?.local?["thumb"] ?? "")/\(cache.revisions[itemKey] ?? 0)") {
            await load()
        }
    }

    private func loadInlineVideo() async {
        do {
            let bytes = try await model.chatMediaData(chat, message, index: index, part: .full)
            guard !Task.isCancelled else { return }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("chat-inline-\(UUID().uuidString).mp4")
            try await Task.detached { try PrivateTemporaryFiles.write(bytes, to: url) }.value
            guard !Task.isCancelled else {
                try? FileManager.default.removeItem(at: url)
                return
            }
            temporaryVideo = url
            inlinePlayback.prepare(url, gravity: .resizeAspectFill)
            inlinePlayback.play(exclusive: false)
        } catch {
            // Keep the poster when inline playback cannot load the clip.
        }
    }

    private func stopInlineVideo() {
        inlinePlayback.stop()
        if let temporaryVideo {
            try? FileManager.default.removeItem(at: temporaryVideo)
            self.temporaryVideo = nil
        }
    }

    /// An unknown sender's photo or video: only the blurred preview inside the message, the size
    /// and "Tap to download" (docs/specs/media-sync.md §1).
    private var tapContent: some View {
        ZStack {
            theme.surfaceStrong
            if !blocksNudity, let blur = PlatformImage.image(ChatMediaImaging.data(item?.blur)) {
                blur.resizable().aspectRatio(contentMode: .fill).blur(radius: 14)
            }
            VStack(spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.down").font(.system(size: 13, weight: .semibold))
                    Text(MediaSyncLogic.Copy.tapToDownload).font(.lexend(12.8, .semibold))
                }
                if let size = item?.size, size > 0 {
                    Text(MediaSyncLogic.format(size)).font(.lexend(11)).opacity(0.85)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(Capsule().fill(.black.opacity(0.5)))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .contentShape(Rectangle())
    }

    private var label: String {
        guard let item else { return "Photo" }
        return ChatMediaLogic.label(item, index: index, count: message.media?.count ?? 1)
    }

    private var content: some View {
        ZStack {
            theme.surfaceStrong
            if !blocksNudity, let blur = PlatformImage.image(ChatMediaImaging.data(item?.blur)) {
                blur.resizable().aspectRatio(contentMode: .fill).blur(radius: 10)
            }
            if let thumb {
                Image(decorative: thumb, scale: 1).resizable().aspectRatio(contentMode: .fill)
                    .transition(.opacity)
            }
            if state == "failed" {
                Text(L10n.Chats.mediaRetryDevice).font(.lexend(11)).foregroundStyle(.white)
                    .padding(6).background(Capsule().fill(.black.opacity(0.5)))
            }
            if item?.kind == .video, compactVideo {
                // Chat info (web `.ci-duration`): "▶ 0:14" bottom right.
                Text("▶ \(ChatMediaLogic.clock(item?.duration))").font(.lexend(11.2).monospacedDigit()).foregroundStyle(.white)
                    .padding(.horizontal, 6.4).padding(.vertical, 1.6)
                    .background(Capsule().fill(.black.opacity(0.6)))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(5.6)
                    .accessibilityIdentifier("chat-info-duration")
            } else if item?.kind == .video {
                if playInlineVideo {
                    PostVideoSurface(playerLayer: inlinePlayback.layer)
                        .opacity(inlinePlaying ? 1 : 0)
                        .accessibilityHidden(true).allowsHitTesting(false)
                }
                if !inlinePlaying {
                    Image(systemName: "play.fill").font(.system(size: 18)).foregroundStyle(.white)
                        .frame(width: 44, height: 44).background(Circle().fill(.black.opacity(0.45)))
                }
                if let duration = item?.duration {
                    Text(ChatMediaLogic.clock(duration)).font(.lexend(11).monospacedDigit()).foregroundStyle(.white)
                        .padding(.horizontal, 6.4).padding(.vertical, 1.6)
                        .background(Capsule().fill(.black.opacity(0.55)))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .padding(6.4)
                        .accessibilityIdentifier("chat-media-duration")
                }
            }
            if more > 0 {
                Color.black.opacity(0.45)
                Text("+\(more)").font(.lexend(22, .bold)).foregroundStyle(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .contentShape(Rectangle())
    }

    private var requestedPixels: Int {
        let longest = max(tileSize.width, tileSize.height)
        return ContactPhotoThumbnails.pixels(points: longest, scale: displayScale)
    }

    private var preferredPart: ChatMediaLogic.Part {
        let full = ChatMediaCache.key(chat.id, message.id, index, .full)
        if item?.kind == .image, item?.local?["full"] != nil || item?.stored?["full"] != nil || ChatMediaCache.shared.data[full] != nil {
            return .full
        }
        // Kept on this device: the stored feed (or full) at once, no network.
        if item?.kind == .image, message.upload == nil, model.mediaStore.has(chat.id, message.id, index, .feed) { return .feed }
        let rasterRatio = item.map { Double(max($0.width, $0.height)) / Double(max(1, min($0.width, $0.height))) } ?? 1
        let extra = (message.media?.count ?? 1) > 1 ? rasterRatio : 1
        return Double(requestedPixels) * extra > Double(PostImageVariant.thumb.maxEdge) ? .feed : .thumb
    }

    private func load() async {
        guard tileSize.width > 0, let item, item.width > 1 || item.local != nil || item.stored != nil else { return }
        let preferred = preferredPart
        let size = requestedPixels
        do {
            let data: Data
            do {
                data = try await model.chatMediaData(chat, message, index: index, part: preferred)
            } catch {
                guard preferred != .thumb, !ChatMediaLogic.isExpired(error) else { throw error }
                data = try await model.chatMediaData(chat, message, index: index, part: .thumb)
            }
            guard !Task.isCancelled else { return }
            // The rendition stays at full resolution for a square crop of a very tall image.
            let cropped = (message.media?.count ?? 1) > 1
            let rasterRatio = Double(max(item.width, item.height)) / Double(max(1, min(item.width, item.height)))
            let pixels = min(2048, Int(Double(size) * (cropped ? rasterRatio : 1)))
            let key = message.details?.expiry == nil ? "\(itemKey)/\(preferred.rawValue)/\(cache.revisions[itemKey] ?? 0)" : nil
            let image = await ChatThumbnails.shared.image(key: key, pixels: pixels) { data }
            guard !Task.isCancelled else { return }
            withAnimation(reduced ? nil : .easeOut(duration: 0.25)) { thumb = image; state = "ready" }
        } catch {
            guard !Task.isCancelled else { return }
            state = await Self.state(for: error, chat: chat, message: message, index: index, model: model)
        }
    }

    /// The tile's state after a failed load: view-once/timed media "expired"; kept media gone from
    /// the server "unavailable" (or "requested"); an unknown sender's "tap"; else "failed" (retry).
    static func state(for error: Error, chat: Conversation, message: Message, index: Int, model: AppModel) async -> String {
        if CoreErrors.code(error) == "tap_to_download" { return "tap" }
        if message.details?.expiry != nil { return ChatMediaLogic.isExpired(error) ? "expired" : "failed" }
        guard MediaSyncLogic.isGone(error) else { return "failed" }
        return await model.mediaRequested(chat.id, message.id, index) ? "requested" : "unavailable"
    }
}

/// Not on this device and gone from the server (docs/specs/media-sync.md §4): never "Expired".
/// "Not available on this device" with "Request from your other device", then "Requested ·
/// waiting for your other device". Over the blurred preview when the message has one.
struct ChatMediaUnavailable: View {
    @Environment(\.theme) private var theme
    let blur: String?
    let requested: Bool
    var compact = false
    /// The viewer: white text on black.
    var dark = false
    let request: () -> Void

    var body: some View {
        ZStack {
            if !dark {
                theme.surfaceStrong
                if let image = PlatformImage.image(ChatMediaImaging.data(blur)) {
                    image.resizable().aspectRatio(contentMode: .fill).blur(radius: 14).opacity(0.55)
                }
            }
            VStack(spacing: compact ? 6 : 9) {
                Text(MediaSyncLogic.Copy.notAvailable)
                    .font(.lexend(compact ? 11.5 : 12.8, .semibold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(dark ? .white : theme.ink)
                    .accessibilityIdentifier("chat-media-not-available")
                if requested {
                    Text(MediaSyncLogic.Copy.requested)
                        .font(.lexend(compact ? 10.5 : 11.5))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(dark ? .white.opacity(0.8) : theme.muted)
                        .accessibilityIdentifier("chat-media-requested")
                } else {
                    Button(action: request) {
                        Text(MediaSyncLogic.Copy.request)
                            .font(.lexend(compact ? 10.5 : 12, .semibold))
                            .multilineTextAlignment(.center)
                            .foregroundStyle(dark ? .black : theme.inverse)
                            .padding(.horizontal, compact ? 8 : 12).padding(.vertical, compact ? 5 : 7)
                            .background(Capsule().fill(dark ? Color.white : theme.accent))
                    }
                    .buttonStyle(.pressable)
                    .accessibilityIdentifier("chat-media-request")
                }
            }
            .minimumScaleFactor(0.8)
            .padding(compact ? 6 : 12)
        }
        .frame(maxWidth: .infinity, minHeight: 96, maxHeight: .infinity)
        .clipped()
        .accessibilityElement(children: .contain)
    }
}

// MARK: - Viewer

struct ChatMediaViewerTarget: Identifiable, Hashable {
    let messageId: String
    let index: Int
    var id: String { "\(messageId)/\(index)" }
}

/// Full-screen photos and videos of a chat (web `ChatMediaViewer`). Like the post viewer
/// (owner, 5 Dec 2026): swipe up and down through every photo and video of this chat, yours and
/// theirs, in chat order from the tapped one; past the first or the last item, or a swipe from
/// left to right, pulls the viewer closed (SocialHubKit `PostViewerFlow.shouldDismiss`, the same
/// release rule as PostMediaViewer.swift). Videos autoplay muted and loop.
struct ChatMediaViewer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.theme) private var theme
    @AppStorage("blockStrangerNudes") private var protectStrangers = true
    let chatId: String
    let start: ChatMediaViewerTarget
    let close: () -> Void
    /// The item in view (nil: the one it was opened on).
    @State private var chosen: Int?
    @State private var chromeHidden = false
    @State private var muted = true
    @State private var activePlayer: AVQueuePlayer?
    @State private var exportURL: URL?
    @State private var busy = false
    /// The live swipe: the strip follows the finger vertically; past the ends (or to the right)
    /// it is the closing pull.
    @State private var swipe: CGSize = .zero
    @State private var closingPull: CGSize?
    /// The page in view is zoomed in: drags pan the photo instead of moving or closing.
    @State private var zoomed = false
    /// Opened by a pinch: its zoom carries on in the first page (ViewerZoom, like posts).
    @State private var openingScale: CGFloat = CGFloat(ViewerZoom.takeOpening() ?? 1)
    private var startPosition: Int { all.firstIndex { $0.message.id == start.messageId && $0.index == start.index } ?? 0 }
    private var position: Int { min(chosen ?? startPosition, max(0, all.count - 1)) }

    private var chat: Conversation? { model.conversation(chatId) }
    private var privateMessage: Message? {
        chat?.messages.first { $0.id == start.messageId && $0.details?.expiry != nil }
    }
    private var all: [(message: Message, index: Int)] {
        let entries = chat.map(ChatMediaLogic.list) ?? []
        if privateMessage != nil {
            return entries.filter { $0.message.id == start.messageId && $0.message.details?.expiry?.status == .opened }
        }
        return entries.filter { $0.message.details?.expiry == nil }
    }

    var body: some View {
        GeometryReader { proxy in
            let pull = pullProgress(in: proxy.size)
            ZStack {
                Color.black.opacity(1 - pull * 0.85).ignoresSafeArea()
                if let chat, !all.isEmpty {
                    mediaPages(chat, size: proxy.size)
                    if !chromeHidden { chrome(chat).opacity(1 - pull) }
                    if let message = privateMessage, message.details?.expiry?.policy.kind == .timed {
                        VStack {
                            ChatExpiryIndicator(message: message, expire: close)
                                .foregroundStyle(.white).padding(10).background(Capsule().fill(.black.opacity(0.65)))
                            Spacer()
                        }.padding(.top, 14)
                    }
                }
            }
        }
        // Closed after a video: give the audio back to other apps (off the main thread).
        .onDisappear {
            if all.contains(where: { $0.message.media?[safe: $0.index]?.kind == .video }) { AudioSessionGate.release(.chatVideo) }
        }
        .onChange(of: privateMessage?.details?.expiry?.status) { _, value in
            if value == .expired { close() }
        }
        .onKeyPress(.escape) { close(); return .handled }
        .onKeyPress(.upArrow) { move(-1); return .handled }
        .onKeyPress(.downArrow) { move(1); return .handled }
        .onKeyPress(.leftArrow) { move(-1); return .handled }
        .onKeyPress(.rightArrow) { move(1); return .handled }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat-media-viewer")
        .accessibilityAction(named: Text(L10n.Chats.a11yCloseViewer)) { close() }
    }

    /// The item in view and its neighbours above and below, so the next one is loaded before it
    /// slides in (keyed by their place in the list, so a move keeps their views).
    private func mediaPages(_ chat: Conversation, size: CGSize) -> some View {
        let window = Array(max(0, position - 1)...min(all.count - 1, position + 1))
        let pulling = closingPull ?? dismissal(swipe)
        let movement = pulling ?? browse(swipe)
        let pull = pullProgress(in: size)
        return ZStack {
            ForEach(window, id: \.self) { offset in
                mediaPage(chat, entry: all[offset], position: offset)
                    .frame(width: size.width, height: size.height)
                    .offset(y: CGFloat(offset - position) * size.height)
                    .opacity(pulling == nil || offset == position ? 1 : 0)
                    .allowsHitTesting(offset == position)
                    .accessibilityHidden(offset != position)
            }
        }
        .frame(width: size.width, height: size.height)
        .scaleEffect(1 - pull * 0.2)
        .offset(movement)
        .clipped()
        .contentShape(Rectangle())
        .simultaneousGesture(swipeGesture(size), including: zoomed ? .subviews : .all)
    }

    private func swipeGesture(_ size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 14)
            .onChanged { value in
                guard !zoomed, closingPull == nil else { return }
                swipe = value.translation
            }
            .onEnded { value in
                guard !zoomed, closingPull == nil else { return }
                let translation = value.translation
                if let pull = dismissal(translation) {
                    let sideways = abs(translation.width) > abs(translation.height)
                    let direction: CGFloat = pull.height < 0 ? -1 : 1
                    let distance = sideways ? pull.width : abs(pull.height)
                    let extent = sideways ? size.width : size.height
                    let velocity = (sideways ? value.velocity.width : direction * value.velocity.height) / 1000
                    if PostViewerFlow.shouldDismiss(distance: distance, extent: extent, velocity: velocity) {
                        if reduced {
                            close()
                        } else {
                            closingPull = pull
                            withAnimation(Motion.small(reduced: false)) {
                                closingPull = CGSize(width: sideways ? pull.width + extent * 0.35 : pull.width,
                                                     height: sideways ? pull.height : pull.height + direction * extent * 0.35)
                            } completion: { close() }
                        }
                        return
                    }
                    animate(reduced, Motion.small(reduced:)) { swipe = .zero }
                    return
                }
                let y = translation.height
                if abs(y) >= abs(translation.width), abs(y) > 65 || abs(value.velocity.height) > 600 {
                    move(y < 0 ? 1 : -1)
                } else {
                    animate(reduced, Motion.small(reduced:)) { swipe = .zero }
                }
            }
    }

    /// The closing pull (post viewer `dismissalOffset`): to the right, or up/down past the ends.
    private func dismissal(_ translation: CGSize) -> CGSize? {
        guard !zoomed else { return nil }
        let (x, y) = (translation.width, translation.height)
        if x == 0 && y == 0 { return nil }
        if abs(x) > abs(y) { return x > 0 ? CGSize(width: x, height: y * 0.5) : nil }
        if (y > 0 && position == 0) || (y < 0 && position == all.count - 1) { return CGSize(width: x * 0.5, height: y) }
        return nil
    }

    /// A vertical drag moves the strip with the finger (sideways drags leave it in place).
    private func browse(_ translation: CGSize) -> CGSize {
        guard !zoomed, abs(translation.height) >= abs(translation.width) else { return .zero }
        return CGSize(width: 0, height: translation.height)
    }

    private func pullProgress(in size: CGSize) -> CGFloat {
        guard let pull = closingPull ?? dismissal(swipe) else { return 0 }
        return min(1, max(abs(pull.width) / max(1, size.width), abs(pull.height) / max(1, size.height)))
    }

    private func mediaPage(_ chat: Conversation, entry: (message: Message, index: Int), position: Int) -> some View {
        ChatMediaPage(chat: chat, message: entry.message, index: entry.index,
                      toggleChrome: { withAnimation(.easeInOut(duration: 0.2)) { chromeHidden.toggle() } },
                      close: close, startScale: position == startPosition ? openingScale : 1,
                      current: position == self.position, muted: muted,
                      playerChanged: { player, isActive in
                          if isActive { activePlayer = player }
                          else if activePlayer === player { activePlayer = nil }
                      },
                      zoomChanged: { if position == self.position { zoomed = $0 } })
    }

    /// One step up (-1) or down (+1); nothing past the ends (there the swipe is the closing pull).
    private func move(_ step: Int) {
        let next = position + step
        guard all.indices.contains(next) else { return }
        zoomed = false
        muted = true
        animate(reduced, Motion.small(reduced:)) {
            chosen = next
            swipe = .zero
        }
    }

    @ViewBuilder private func chrome(_ chat: Conversation) -> some View {
        let entry = all[min(position, all.count - 1)]
        VStack {
            HStack {
                Button(action: close) {
                    // The app's floating-control style, like the post viewer's close (accent on surface).
                    Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.accent)
                        .frame(width: 44, height: 44).background(theme.surface, in: Circle())
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(L10n.Chats.a11yCloseViewer)
                .accessibilityIdentifier("chat-media-close")
                Spacer()
            }
            .padding(16)
            Spacer()
            if let activePlayer, entry.message.media?[safe: entry.index]?.kind == .video {
                playbackControls(activePlayer).padding(.horizontal, 16)
            }
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 2.4) {
                    Text(entry.message.authorId == "me" ? L10n.Chats.you : model.person(entry.message.authorId)?.name ?? L10n.Chats.someone)
                        .font(.lexend(15.2, .bold))
                    Text("\(ChatMessages.sentTime(entry.message))\(all.count > 1 ? " · \(position + 1) of \(all.count)" : "")").font(.lexend(12)).opacity(0.75)
                        .accessibilityIdentifier("chat-media-position")
                    if !entry.message.text.isEmpty { Text(entry.message.text).font(.lexend(14.4)).lineLimit(3) }
                    if entry.message.details?.expiry?.policy.kind == .once {
                        Text(L10n.Chats.deviceScreenshots).font(.lexend(12)).opacity(0.75)
                    }
                }
                .foregroundStyle(.white)
                Spacer(minLength: 0)
                if entry.message.upload == nil && entry.message.details?.expiry == nil {
                    if let exportURL {
                        // The system share sheet: Save Image / Save Video (Photos), Save to Files, AirDrop …
                        ShareLink(item: exportURL) {
                            Text(L10n.Chats.mediaSaveShare).font(.lexend(14.4, .medium)).foregroundStyle(theme.accent)
                                .padding(.horizontal, 16).frame(minHeight: 42).background(theme.surface, in: Capsule())
                        }
                        .accessibilityIdentifier("chat-media-share")
                    } else {
                        Button { prepareExport(chat, entry) } label: {
                            Text(busy ? L10n.Chats.preparing : L10n.Chats.mediaSaveShare).font(.lexend(14.4, .medium)).foregroundStyle(theme.accent)
                                .padding(.horizontal, 16).frame(minHeight: 42).background(theme.surface, in: Capsule())
                        }
                        .buttonStyle(.pressable)
                        .disabled(busy)
                        .accessibilityIdentifier("chat-media-save")
                    }
                }
            }
            .padding(16)
            .background(LinearGradient(colors: [.clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom))
        }
        #if os(macOS)
        .overlay(alignment: .trailing) {
            // Up and down on the right, like the post viewer's arrows.
            VStack(spacing: 72) {
                if position > 0 { mediaArrow(-1) } else { Color.clear.frame(width: 44, height: 44) }
                if position + 1 < all.count { mediaArrow(1) } else { Color.clear.frame(width: 44, height: 44) }
            }
            .padding(.trailing, 16)
        }
        #endif
        .onChange(of: position) { _, _ in
            AppModel.removeChatMediaExport(exportURL)
            exportURL = nil
        }
        .onDisappear { AppModel.removeChatMediaExport(exportURL) }
    }

    private func playbackControls(_ player: AVQueuePlayer) -> some View {
        TimelineView(.periodic(from: .now, by: 0.1)) { _ in
            let playing = player.timeControlStatus != .paused
            let time = player.currentTime().seconds
            let length = player.currentItem?.duration.seconds ?? 0
            let duration = length.isFinite && length > 0 ? length : 0
            let elapsed = time.isFinite ? min(max(0, time), duration) : 0
            HStack(spacing: 6) {
                Button {
                    if playing { player.pause() } else { player.play() }
                } label: {
                    Image(systemName: playing ? "pause.fill" : "play.fill")
                        .foregroundStyle(.white).frame(width: 42, height: 42)
                        .background(.white.opacity(0.18), in: Circle())
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(playing ? L10n.Chats.a11yPauseVideo : L10n.Chats.a11yPlayVideo)
                .accessibilityIdentifier("chat-media-play")
                Text(ChatMediaLogic.clock(elapsed.rounded(.down)))
                Slider(value: Binding(get: { elapsed }, set: { seconds in
                    player.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
                }), in: 0...max(duration, 0.01))
                .tint(.white).disabled(duration == 0)
                .accessibilityLabel(L10n.Chats.a11yVideoProgress)
                Text(ChatMediaLogic.clock(duration))
                Button { muted.toggle() } label: {
                    Text(muted ? L10n.Chats.soundOff : L10n.Chats.soundOn).font(.lexend(11, .semibold))
                        .foregroundStyle(theme.accent).padding(.horizontal, 11)
                        .frame(minHeight: 42).background(theme.surface, in: Capsule())
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(muted ? L10n.Chats.a11yUnmuteVideo : L10n.Chats.a11yMuteVideo)
                .accessibilityIdentifier("chat-media-mute")
            }
            .foregroundStyle(.white)
            .font(.lexend(12))
            .monospacedDigit()
        }
        .frame(maxWidth: 720)
        .frame(maxWidth: .infinity)
    }

    private func mediaArrow(_ step: Int) -> some View {
        Button { move(step) } label: {
            Image(systemName: step < 0 ? "chevron.up" : "chevron.down")
                .foregroundStyle(.white).frame(width: 44, height: 44)
                .background(.black.opacity(0.55), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(step < 0 ? L10n.Chats.a11yPreviousMedia : L10n.Chats.a11yNextMedia)
    }

    /// Decrypt (if needed) and name the full file, then the share sheet button appears.
    private func prepareExport(_ chat: Conversation, _ entry: (message: Message, index: Int)) {
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                let key = MediaSyncLogic.itemKey(chat: chat.id, message: entry.message.id, index: entry.index)
                if CommunityReviewPolicy.protects(chat, entry.message) || (protectStrangers && model.isStrangerPhoto(entry.message, index: entry.index)),
                   !SensitiveContent.shared.revealed.contains(key) {
                    let bytes = try await model.chatMediaData(chat, entry.message, index: entry.index, part: .full)
                    guard (try? await PrivatePhotoChecks.shared.isSensitive(bytes)) == false else {
                        model.notify(L10n.Chats.photoRevealBeforeSharing)
                        return
                    }
                }
                exportURL = try await model.chatMediaExport(chat, entry.message, index: entry.index)
            } catch {
                model.notify(entry.message.details?.expiry == nil && MediaSyncLogic.isGone(error) ? MediaSyncLogic.Copy.notAvailable
                             : ChatMediaLogic.isExpired(error) ? L10n.Chats.mediaHasExpired : L10n.Chats.tryAgainError)
            }
        }
    }
}

/// One page of the viewer: the feed size (or poster) at once, then the full photo or the video;
/// pinch and double-tap zoom, pan while zoomed, pinch below fit closes, with the post viewer's
/// rules (ViewerZoom).
private struct ChatMediaPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("blockStrangerNudes") private var protectStrangers = true
    let chat: Conversation
    let message: Message
    let index: Int
    let toggleChrome: () -> Void
    let close: () -> Void
    var startScale: CGFloat = 1
    /// The page in view (the pager keeps its neighbours alive): only it plays its video.
    var current = true
    var muted = true
    var playerChanged: (AVQueuePlayer, Bool) -> Void = { _, _ in }
    /// Zoomed in or back at fit: the viewer's swipes pause while zoomed.
    var zoomChanged: (Bool) -> Void = { _ in }
    @State private var preview: Data?
    @State private var full: Data?
    @State private var player: AVQueuePlayer?
    @State private var looper: AVPlayerLooper?
    @State private var videoLayer = AVPlayerLayer()
    @State private var videoControls = PlaybackSystemControls()
    @State private var reviewedVideo: Bool?
    @State private var reviewFinished = false
    @State private var acceptedVideo = false
    private var communityCheck: Bool { CommunityReviewPolicy.protects(chat, message) }
    @State private var videoFile: URL?
    @State private var expired = false
    /// Media sync: "unavailable", "requested" or "tap" (ChatMediaTile.state).
    @State private var syncState: String?
    @State private var scale: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1
    @State private var offset: CGSize = .zero
    @GestureState private var drag: CGSize = .zero

    private var item: ChatMedia? { message.media?[safe: index] }

    private func setVideoPlaying(_ player: AVQueuePlayer, _ playing: Bool) {
        if playing { player.play() } else { player.pause() }
        publishVideo(player)
    }

    private func publishVideo(_ player: AVQueuePlayer) {
        videoControls.publish(title: L10n.Chats.a11yChatVideo, rate: Double(player.rate),
                              elapsed: player.currentTime().seconds, duration: player.currentItem?.duration.seconds)
    }

    var body: some View {
        ZStack {
            if expired {
                // View-once and timed media only.
                Text(L10n.Chats.mediaExpired).font(.lexend(14.4)).foregroundStyle(.white).multilineTextAlignment(.center).padding(24)
            } else if syncState == "unavailable" || syncState == "requested" {
                ChatMediaUnavailable(blur: nil, requested: syncState == "requested", dark: true) {
                    model.requestMedia(chat.id, message.id, index)
                }
                .padding(24)
            } else if syncState == "tap" {
                Button { model.allowMediaDownload(chat.id, message.id, index) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.down").font(.system(size: 14, weight: .semibold))
                        Text(MediaSyncLogic.Copy.tapToDownload).font(.lexend(14.4, .semibold))
                    }
                    .foregroundStyle(.black).padding(.horizontal, 16).frame(minHeight: 42).background(Capsule().fill(.white))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("chat-media-viewer-tap")
            } else if item?.kind == .video && communityCheck && !acceptedVideo {
                VStack(spacing: 10) {
                    if reviewFinished {
                        if reviewedVideo != false {
                            Text(reviewedVideo == true ? L10n.Chats.photoProtectionSensitive : L10n.Groups.communityReviewUnchecked)
                        }
                        Button(reviewedVideo == false ? L10n.Chats.a11yPlayVideo : L10n.Groups.communityReviewContinue) {
                            acceptedVideo = true
                            if let videoFile {
                                let queue = AVQueuePlayer()
                                queue.isMuted = true
                                looper = AVPlayerLooper(player: queue, templateItem: AVPlayerItem(url: videoFile))
                                videoLayer.videoGravity = .resizeAspect
                                videoLayer.player = queue
                                player = queue
                            }
                        }
                        .buttonStyle(.pressable)
                    } else {
                        ProgressView()
                    }
                }
                .foregroundStyle(.white)
            } else if item?.kind == .video, let player {
                let playing = current && (!muted || scenePhase == .active)
                let sound = playing && !muted
                GeometryReader { proxy in
                    ZStack {
                        if let image = PlatformImage.image(preview) {
                            image.resizable().aspectRatio(contentMode: .fit)
                        }
                        PostVideoSurface(playerLayer: videoLayer)
                    }
                    .scaleEffect(scale * pinch)
                    .offset(x: offset.width + (scale > 1 ? drag.width : 0), y: offset.height + (scale > 1 ? drag.height : 0))
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .contentShape(Rectangle())
                    .through { zoomable($0, proxy.size) }
                }
                    .accessibilityValue(scale > 1 ? "Zoomed \(String(format: "%.1f", Double(scale)))×" : "")
                    .onDisappear {
                        player.pause()
                        playerChanged(player, false)
                        if videoControls.ownsTransport { AudioSessionGate.release(.chatVideo) }
                        videoControls.clear()
                    }
                    .task(id: playing) {
                        if playing {
                            await AudioSessionGate.prepareMutedPlayback()
                            guard !Task.isCancelled else { return }
                            player.play()
                        } else {
                            player.pause()
                        }
                        playerChanged(player, playing)
                    }
                    .task(id: sound) {
                        #if os(iOS)
                        player.audiovisualBackgroundPlaybackPolicy = sound ? .continuesIfPossible : .pauses
                        #endif
                        guard sound else {
                            videoControls.clear()
                            let wasAudible = !player.isMuted
                            player.isMuted = true
                            if wasAudible { AudioSessionGate.release(.chatVideo) }
                            return
                        }
                        await AudioSessionGate.prepare(.chatVideo)
                        guard !Task.isCancelled else { return }
                        player.isMuted = false
                        videoControls.claim(play: { setVideoPlaying(player, true) },
                                            pause: { setVideoPlaying(player, false) },
                                            toggle: { setVideoPlaying(player, player.rate == 0) },
                                            onReplaced: {
                                                player.pause()
                                                player.isMuted = true
                                                AudioSessionGate.release(.chatVideo)
                                            })
                        publishVideo(player)
                    }
                    .onReceive(player.publisher(for: \.rate)) { _ in publishVideo(player) }
                    .id(ObjectIdentifier(player))
            } else if let image = PlatformImage.image(full ?? preview) {
                GeometryReader { proxy in
                    let fitted = fittedSize(proxy.size)
                    image.resizable().aspectRatio(contentMode: .fit)
                        .scaleEffect(scale * pinch)
                        .offset(x: offset.width + (scale > 1 ? drag.width : 0), y: offset.height + (scale > 1 ? drag.height : 0))
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        // Sensitive Content Warning (system setting): blurred with "Show anyway".
                        .sensitiveImageGuard(key: "\(chat.id)/\(message.id)/\(index)",
                                             check: item?.kind == .image
                                                 && !communityCheck
                                                 && !(protectStrangers && model.isStrangerPhoto(message, index: index))
                                                 && model.checksImages(from: message.authorId),
                                             data: full ?? preview)
                        .strangerPhotoGuard(key: "\(chat.id)/\(message.id)/\(index)",
                                            enabled: communityCheck || (protectStrangers && model.isStrangerPhoto(message, index: index)),
                                            data: full ?? preview,
                                            communitySender: communityCheck ? message.authorId : nil)
                        .through { zoomable($0, proxy.size) }
                }
                .accessibilityLabel(item?.filename.map { L10n.Chats.photoNamed(file: $0) } ?? L10n.Chats.photo)
                .accessibilityValue(scale > 1 ? "Zoomed \(String(format: "%.1f", Double(scale)))×" : "")
            } else {
                ProgressView().tint(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: "\(message.id)/\(index)/\(ChatMediaCache.shared.revisions[MediaSyncLogic.itemKey(chat: chat.id, message: message.id, index: index)] ?? 0)") {
            if current || !communityCheck { await load() }
        }
        .onAppear { if startScale > 1 { scale = startScale } }
        .onChange(of: scale > 1) { _, value in zoomChanged(value) }
        .onChange(of: current) { _, now in
            // Moved away: back at fit for the next time it comes into view.
            if !now, scale != 1 { scale = 1; offset = .zero }
            if now {
                zoomChanged(scale > 1)
                if communityCheck && videoFile == nil && full == nil { Task { await load() } }
            }
        }
        .onDisappear {
            player?.pause()
            looper = nil
            player = nil
            videoLayer.player = nil
            if let videoFile { try? FileManager.default.removeItem(at: videoFile) }
            videoFile = nil
            full = nil
            preview = nil
        }
    }

    /// Pinch (below fit closes), pan while zoomed, double-tap to reset or zoom in, tap for the
    /// chrome: the same for photos and videos (ViewerZoom, like the post viewer).
    private func zoomable(_ view: some View, _ viewport: CGSize) -> some View {
        let fitted = fittedSize(viewport)
        return view
            .gesture(MagnifyGesture().updating($pinch) { value, state, _ in state = value.magnification }
                .onEnded { value in
                    switch ViewerZoom.afterPinch(current: Double(scale), magnification: Double(value.magnification)) {
                    case .close: close()
                    case .zoom(let next):
                        scale = CGFloat(next)
                        offset = bounded(offset, viewport, fitted)
                    }
                })
            // Pan only while zoomed (at fit the viewer swipes up and down, or closes).
            .simultaneousGesture(DragGesture(minimumDistance: 14).updating($drag) { value, state, _ in
                if scale > 1 { state = value.translation }
            }.onEnded { value in
                guard scale > 1 else { return }
                offset = bounded(CGSize(width: offset.width + value.translation.width,
                                        height: offset.height + value.translation.height), viewport, fitted)
            }, including: scale > 1 ? .all : .subviews)
            .onTapGesture(count: 2) {
                animate(reduced, Motion.small(reduced:)) { scale = CGFloat(ViewerZoom.toggled(Double(scale))); offset = .zero }
            }
            .onTapGesture(perform: toggleChrome)
    }

    private func fittedSize(_ viewport: CGSize) -> CGSize {
        guard let item, item.width > 0, item.height > 0 else { return viewport }
        let fit = min(viewport.width / CGFloat(item.width), viewport.height / CGFloat(item.height))
        return CGSize(width: CGFloat(item.width) * fit, height: CGFloat(item.height) * fit)
    }

    private func bounded(_ position: CGSize, _ viewport: CGSize, _ fitted: CGSize) -> CGSize {
        let b = ViewerZoom.bounded(x: Double(position.width), y: Double(position.height), scale: Double(scale),
                                   viewport: (Double(viewport.width), Double(viewport.height)),
                                   fitted: (Double(fitted.width), Double(fitted.height)))
        return CGSize(width: CGFloat(b.x), height: CGFloat(b.y))
    }

    private func load() async {
        guard let item else { return }
        syncState = nil
        do {
            preview = try await model.chatMediaData(chat, message, index: index, part: item.kind == .video ? .poster : .feed)
            let data = try await model.chatMediaData(chat, message, index: index, part: .full)
            guard !Task.isCancelled else { return }
            if item.kind == .video {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("chat-video-\(UUID().uuidString).mp4")
                try PrivateTemporaryFiles.write(data, to: url)
                player?.pause()
                if let videoFile { try? FileManager.default.removeItem(at: videoFile) }
                videoFile = url
                if communityCheck {
                    if data.count <= 25_000_000 {
                        reviewedVideo = await CommunityReviewBudget.shared.video(url, sender: message.authorId)
                    }
                    guard !Task.isCancelled else { return }
                    reviewFinished = true
                    return
                }
                let queue = AVQueuePlayer()
                queue.isMuted = true
                looper = AVPlayerLooper(player: queue, templateItem: AVPlayerItem(url: url))
                videoLayer.videoGravity = .resizeAspect
                videoLayer.player = queue
                player = queue
            } else {
                full = data
            }
        } catch {
            guard !Task.isCancelled else { return }
            let next = await ChatMediaTile.state(for: error, chat: chat, message: message, index: index, model: model)
            expired = next == "expired"
            syncState = ["unavailable", "requested", "tap"].contains(next) ? next : nil
        }
    }
}

private extension View {
    /// Feeds the view through a builder, to put a shared gesture block in the middle of a chain.
    func through<Result: View>(_ build: (Self) -> Result) -> Result { build(self) }
}
