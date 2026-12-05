// Photos and videos in chats (docs/specs/chat-media.md): the bubble grid (final shape at once,
// the blurred preview until the decrypted thumb arrives, play icon and duration on videos, "+N",
// upload progress and "Not sent · Retry", "Expired" with the 7-day note) and the full-screen
// viewer (pinch and double-tap zoom, swipe between every photo and video of the chat, swipe down
// to close, video playback, and the share sheet with Save Image/Video to Photos and Save to Files).
//
// Web counterparts: frontend/src/lib/components/ChatMediaGrid.tsx (+ .css),
// frontend/src/lib/components/ChatMediaViewer.tsx (+ .css, PostMediaViewer.css)
import AVKit
import SwiftUI
import SocialHubKit

// MARK: - Bubble grid

struct ChatMediaGridView: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    let chat: Conversation
    let message: Message
    let width: CGFloat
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
        ChatMediaTile(chat: chat, message: message, index: index, more: ChatMediaLogic.more(media, at: position)) { open(index) }
    }

    private func uploadBar(_ upload: MessageUpload) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if upload.phase == .failed {
                Button {
                    Task { await model.uploadChatMedia(message.id) }
                } label: {
                    Text("Not sent · Retry").font(.lexend(12, .bold)).foregroundStyle(Color.hex(0xa52a2a))
                        .padding(.horizontal, 12.8).frame(minHeight: 30).background(Capsule().fill(.white))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("chat-media-retry")
            } else {
                Text(upload.phase == .preparing ? "Preparing…" : upload.phase == .sending ? "Sending…"
                     : "Uploading \(upload.total > 0 ? 100 * upload.done / upload.total : 0)%")
                    .font(.lexend(12)).foregroundStyle(.white)
                if upload.phase == .uploading {
                    ProgressView(value: Double(upload.done), total: Double(max(upload.total, 1))).tint(.white)
                        .accessibilityLabel("Upload progress")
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

struct ChatMediaTile: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(AppModel.self) private var model
    let chat: Conversation
    let message: Message
    let index: Int
    let more: Int
    let open: () -> Void
    @Environment(\.displayScale) private var displayScale
    @State private var tileSize: CGSize = .zero
    @State private var thumb: CGImage?
    @State private var state = "loading"

    private var item: ChatMedia? { message.media?[safe: index] }

    var body: some View {
        Group {
            if state == "expired" {
                Text("Expired").font(.lexend(12.8)).foregroundStyle(theme.muted)
                    .frame(maxWidth: .infinity, minHeight: 96, maxHeight: .infinity)
                    .background(theme.surfaceStrong)
                    .accessibilityLabel("\(label), expired")
            } else {
                Button(action: open) { content }
                    .buttonStyle(.pressableFlat)
                    // Like post media: a pinch opens the viewer with the zoom carrying on.
                    .onPinchOpen(open)
                    .accessibilityLabel(label)
                    .accessibilityIdentifier("chat-media-tile-\(index)")
            }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { tileSize = $0 }
        .task(id: "\(message.id)/\(index)/\(requestedPixels)/\(preferredPart.rawValue)/\(item?.local?["thumb"] ?? "")") {
            await load()
        }
    }

    private var label: String {
        guard let item else { return "Photo" }
        return ChatMediaLogic.label(item, index: index, count: message.media?.count ?? 1)
    }

    private var content: some View {
        ZStack {
            theme.surfaceStrong
            if let blur = PlatformImage.image(ChatMediaImaging.data(item?.blur)) {
                blur.resizable().aspectRatio(contentMode: .fill).blur(radius: 10)
            }
            if let thumb {
                Image(decorative: thumb, scale: 1).resizable().aspectRatio(contentMode: .fill)
                    .transition(.opacity)
            }
            if state == "failed" {
                Text("Couldn’t load · Tap to retry").font(.lexend(11)).foregroundStyle(.white)
                    .padding(6).background(Capsule().fill(.black.opacity(0.5)))
            }
            if item?.kind == .video {
                Image(systemName: "play.fill").font(.system(size: 18)).foregroundStyle(.white)
                    .frame(width: 44, height: 44).background(Circle().fill(.black.opacity(0.45)))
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
            let decoded = await Task.detached(priority: .userInitiated) {
                DecodedChatThumbnail(image: ContactPhotoImaging.thumbnail(data, maxPixels: pixels))
            }.value
            guard !Task.isCancelled else { return }
            withAnimation(reduced ? nil : .easeOut(duration: 0.25)) { thumb = decoded.image; state = "ready" }
        } catch {
            if !Task.isCancelled { state = ChatMediaLogic.isExpired(error) ? "expired" : "failed" }
        }
    }
}

// MARK: - Viewer

struct ChatMediaViewerTarget: Identifiable, Hashable {
    let messageId: String
    let index: Int
    var id: String { "\(messageId)/\(index)" }
}

/// Full-screen photos and videos of a chat (web `ChatMediaViewer`).
struct ChatMediaViewer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced
    let chatId: String
    let start: ChatMediaViewerTarget
    let close: () -> Void
    @State private var position = 0
    @State private var chromeHidden = false
    @State private var exportURL: URL?
    @State private var busy = false
    @State private var dragDown: CGFloat = 0
    /// Opened by a pinch: its zoom carries on in the first page (ViewerZoom, like posts).
    @State private var openingScale: CGFloat = CGFloat(ViewerZoom.takeOpening() ?? 1)
    private var startPosition: Int { all.firstIndex { $0.message.id == start.messageId && $0.index == start.index } ?? 0 }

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
        ZStack {
            Color.black.ignoresSafeArea()
            if let chat, !all.isEmpty {
                mediaPages(chat)
                .offset(y: dragDown)
                .opacity(1 - Double(min(dragDown, 300) / 600))
                .simultaneousGesture(
                    DragGesture(minimumDistance: 24).onChanged { value in
                        if value.translation.height > abs(value.translation.width) { dragDown = max(0, value.translation.height) }
                    }.onEnded { value in
                        if value.translation.height > 140 { close() } else { withAnimation(.easeOut(duration: 0.2)) { dragDown = 0 } }
                    }
                )
                if !chromeHidden { chrome(chat) }
                if let message = privateMessage, message.details?.expiry?.policy.kind == .timed {
                    VStack {
                        ChatExpiryIndicator(message: message, expire: close)
                            .foregroundStyle(.white).padding(10).background(Capsule().fill(.black.opacity(0.65)))
                        Spacer()
                    }.padding(.top, 14)
                }
            }
        }
        .onAppear {
            position = all.firstIndex { $0.message.id == start.messageId && $0.index == start.index } ?? 0
        }
        // Closed after a video: give the audio back to other apps (off the main thread).
        .onDisappear {
            if all.contains(where: { $0.message.media?[safe: $0.index]?.kind == .video }) { AudioSessionGate.release() }
        }
        .onChange(of: privateMessage?.details?.expiry?.status) { _, value in
            if value == .expired { close() }
        }
        .onKeyPress(.escape) { close(); return .handled }
        .onKeyPress(.leftArrow) { if position > 0 { position -= 1 }; return .handled }
        .onKeyPress(.rightArrow) { if position < all.count - 1 { position += 1 }; return .handled }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("chat-media-viewer")
    }

    @ViewBuilder private func mediaPages(_ chat: Conversation) -> some View {
        #if os(iOS)
        TabView(selection: $position) {
            ForEach(Array(all.enumerated()), id: \.offset) { offset, entry in
                mediaPage(chat, entry: entry, position: offset).tag(offset)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        #else
        let index = min(position, all.count - 1)
        mediaPage(chat, entry: all[index], position: index)
            .id(index)
            .simultaneousGesture(DragGesture(minimumDistance: 28).onEnded { value in
                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                move(value.translation.width < 0 ? 1 : -1)
            })
        #endif
    }

    private func mediaPage(_ chat: Conversation, entry: (message: Message, index: Int), position: Int) -> some View {
        ChatMediaPage(chat: chat, message: entry.message, index: entry.index,
                      toggleChrome: { withAnimation(.easeInOut(duration: 0.2)) { chromeHidden.toggle() } },
                      close: close, startScale: position == startPosition ? openingScale : 1,
                      current: position == self.position)
    }

    private func move(_ step: Int) {
        let next = position + step
        if all.indices.contains(next) { position = next }
    }

    @ViewBuilder private func chrome(_ chat: Conversation) -> some View {
        let entry = all[min(position, all.count - 1)]
        VStack {
            HStack {
                Button(action: close) {
                    Text("×").font(.lexend(22)).foregroundStyle(.black).frame(width: 44, height: 44).background(Circle().fill(.white))
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("Close fullscreen media")
                .accessibilityIdentifier("chat-media-close")
                Spacer()
            }
            .padding(16)
            Spacer()
            HStack(alignment: .bottom, spacing: 12) {
                VStack(alignment: .leading, spacing: 2.4) {
                    Text(entry.message.authorId == "me" ? "You" : model.person(entry.message.authorId)?.name ?? "Someone")
                        .font(.lexend(15.2, .bold))
                    Text("\(entry.message.time)\(all.count > 1 ? " · \(position + 1) of \(all.count)" : "")").font(.lexend(12)).opacity(0.75)
                        .accessibilityIdentifier("chat-media-position")
                    if !entry.message.text.isEmpty { Text(entry.message.text).font(.lexend(14.4)).lineLimit(3) }
                    if entry.message.details?.expiry?.policy.kind == .once {
                        Text("People can still take screenshots or screen recordings.").font(.lexend(12)).opacity(0.75)
                    }
                }
                .foregroundStyle(.white)
                Spacer(minLength: 0)
                if entry.message.upload == nil && entry.message.details?.expiry == nil {
                    if let exportURL {
                        // The system share sheet: Save Image / Save Video (Photos), Save to Files, AirDrop …
                        ShareLink(item: exportURL) {
                            Text("Save or share").font(.lexend(14.4, .medium)).foregroundStyle(.black)
                                .padding(.horizontal, 16).frame(minHeight: 42).background(Capsule().fill(.white))
                        }
                        .accessibilityIdentifier("chat-media-share")
                    } else {
                        Button { prepareExport(chat, entry) } label: {
                            Text(busy ? "Preparing…" : "Save or share").font(.lexend(14.4, .medium)).foregroundStyle(.black)
                                .padding(.horizontal, 16).frame(minHeight: 42).background(Capsule().fill(.white))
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
        .overlay {
            HStack {
                if position > 0 { mediaArrow(-1) }
                Spacer().allowsHitTesting(false)
                if position + 1 < all.count { mediaArrow(1) }
            }
            .padding(.horizontal, 12)
        }
        #endif
        .onChange(of: position) { _, _ in exportURL = nil }
    }

    private func mediaArrow(_ step: Int) -> some View {
        Button { move(step) } label: {
            Image(systemName: step < 0 ? "chevron.left" : "chevron.right")
                .foregroundStyle(.white).frame(width: 44, height: 44)
                .background(.black.opacity(0.55), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(step < 0 ? "Previous media" : "Next media")
    }

    /// Decrypt (if needed) and name the full file, then the share sheet button appears.
    private func prepareExport(_ chat: Conversation, _ entry: (message: Message, index: Int)) {
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                exportURL = try await model.chatMediaExport(chat, entry.message, index: entry.index)
            } catch {
                model.notify(ChatMediaLogic.isExpired(error) ? "This has expired." : "That didn’t work. Try again.")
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
    let chat: Conversation
    let message: Message
    let index: Int
    let toggleChrome: () -> Void
    let close: () -> Void
    var startScale: CGFloat = 1
    /// The page in view (the pager keeps its neighbours alive): only it plays its video.
    var current = true
    @State private var preview: Data?
    @State private var full: Data?
    @State private var player: AVPlayer?
    @State private var videoFile: URL?
    @State private var expired = false
    @State private var scale: CGFloat = 1
    @GestureState private var pinch: CGFloat = 1
    @State private var offset: CGSize = .zero
    @GestureState private var drag: CGSize = .zero

    private var item: ChatMedia? { message.media?[safe: index] }

    var body: some View {
        ZStack {
            if expired {
                Text("This \(item?.kind == .video ? "video" : "photo") has expired. Photos and videos in chats are kept for \(ChatMediaLogic.retentionDays) days.")
                    .font(.lexend(14.4)).foregroundStyle(.white).multilineTextAlignment(.center).padding(24)
            } else if item?.kind == .video, let player {
                VideoPlayer(player: player)
                    .onDisappear { player.pause() }
                    // Only the page in view plays, with sound (playback session, like the post
                    // viewer); a neighbour page the pager keeps alive stays paused. The session
                    // switch runs off the main thread (AudioSessionGate), then play.
                    .task(id: "\(ObjectIdentifier(player).hashValue)-\(current)") {
                        guard current else { player.pause(); return }
                        await AudioSessionGate.prepare(.video)
                        guard !Task.isCancelled else { return }
                        player.isMuted = false
                        player.play()
                    }
            } else if let image = PlatformImage.image(full ?? preview) {
                GeometryReader { proxy in
                    let fitted = fittedSize(proxy.size)
                    image.resizable().aspectRatio(contentMode: .fit)
                        .scaleEffect(scale * pinch)
                        .offset(x: offset.width + (scale > 1 ? drag.width : 0), y: offset.height + (scale > 1 ? drag.height : 0))
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .gesture(MagnifyGesture().updating($pinch) { value, state, _ in state = value.magnification }
                            .onEnded { value in
                                switch ViewerZoom.afterPinch(current: Double(scale), magnification: Double(value.magnification)) {
                                case .close: close()
                                case .zoom(let next):
                                    scale = CGFloat(next)
                                    offset = bounded(offset, proxy.size, fitted)
                                }
                            })
                        // Pan only while zoomed (at fit the pages swipe sideways).
                        .simultaneousGesture(DragGesture(minimumDistance: 14).updating($drag) { value, state, _ in
                            if scale > 1 { state = value.translation }
                        }.onEnded { value in
                            guard scale > 1 else { return }
                            offset = bounded(CGSize(width: offset.width + value.translation.width,
                                                    height: offset.height + value.translation.height), proxy.size, fitted)
                        }, including: scale > 1 ? .all : .subviews)
                        .onTapGesture(count: 2) {
                            animate(reduced, Motion.small(reduced:)) { scale = CGFloat(ViewerZoom.toggled(Double(scale))); offset = .zero }
                        }
                        .onTapGesture(perform: toggleChrome)
                }
                .accessibilityLabel(item?.filename.map { "Photo \($0)" } ?? "Photo")
                .accessibilityValue(scale > 1 ? "Zoomed \(String(format: "%.1f", Double(scale)))×" : "")
            } else {
                ProgressView().tint(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .task(id: "\(message.id)/\(index)") { await load() }
        .onAppear { if startScale > 1 { scale = startScale } }
        .onDisappear {
            player?.pause()
            player = nil
            if let videoFile { try? FileManager.default.removeItem(at: videoFile) }
            videoFile = nil
            full = nil
            preview = nil
        }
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
        do {
            preview = try await model.chatMediaData(chat, message, index: index, part: item.kind == .video ? .poster : .feed)
            let data = try await model.chatMediaData(chat, message, index: index, part: .full)
            guard !Task.isCancelled else { return }
            if item.kind == .video {
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("chat-video-\(UUID().uuidString).mp4")
                try data.write(to: url)
                videoFile = url
                player = AVPlayer(url: url)
            } else {
                full = data
            }
        } catch {
            expired = ChatMediaLogic.isExpired(error)
        }
    }
}
