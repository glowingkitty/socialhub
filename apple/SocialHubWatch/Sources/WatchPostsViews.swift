// Posts on the watch: frame 07 (feed) and frame 08 (full-screen media). The feed order, circles,
// dummy posts and AI filter are iOS `visiblePosts` (`PostCircles`, `DemoFiller`, `AiMediaFilter`).
import AVFoundation
import AVKit
import SocialHubKit
import SwiftUI

struct PostsScreen: View {
    @Environment(WatchModel.self) private var model
    var body: some View {
        let posts = model.feed
        ScrollView {
            LazyVStack(spacing: 10) {
                if posts.isEmpty {
                    Text("No posts to show.").font(WatchFont.meta).foregroundStyle(WatchColor.muted).padding(.top, 20)
                }
                ForEach(posts) { PostCard(post: $0) }
            }
        }
        .task { await model.refresh() }
    }
}

/// One feed card: author, time, audience and place; the text cut after four lines; the square
/// picture or video with its AI badge; like, the commenters and comment.
struct PostCard: View {
    @Environment(WatchModel.self) private var model
    let post: Post
    @State private var aiInfo = false

    var body: some View {
        let author = model.person(post.authorId)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 7) {
                WatchAvatar(person: author, size: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(author.map { DisplayName.postAuthor($0, post: post, own: post.authorId == model.state.me.id) } ?? "SocialHub")
                        .font(WatchFont.lexend(14, .bold)).lineLimit(1)
                    HStack(spacing: 4) {
                        Text(PostTime.label(post, now: Date(), compact: true)).font(WatchFont.small).foregroundStyle(WatchColor.muted)
                        if let symbol = AudienceSymbol.name(post.audience) {
                            Image(systemName: symbol).font(.system(size: 9, weight: .bold)).foregroundStyle(WatchColor.muted)
                                .accessibilityLabel(post.audience)
                        }
                        if model.isFiller(post: post) {
                            Text("Dummy").font(WatchFont.lexend(9, .bold)).foregroundStyle(WatchColor.muted)
                        }
                    }
                    if let place = WatchNavigation.shortPlace(post.location?.label, limit: 16) {
                        Label(place, systemImage: "mappin").font(WatchFont.small).foregroundStyle(WatchColor.muted).lineLimit(1)
                            .accessibilityLabel("Place: \(post.location?.label ?? place)")
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10).padding(.top, 10)
            if !post.text.isEmpty {
                Text(post.text).font(WatchFont.lexend(14, .medium)).lineLimit(4).truncationMode(.tail)
                    .padding(.horizontal, 10)
            }
            if let media = model.mediaPath(post) ?? (post.video != nil ? post.image : nil) {
                PostMedia(post: post, path: media)
                    .aspectRatio(1, contentMode: .fit)
                    .clipped()
                    .overlay(alignment: .bottomTrailing) {
                        if AiMediaFilter.hasAiMedia(post) {
                            WatchIconView(.ai, size: 18).foregroundStyle(.white).padding(7)
                                .shadow(color: .black.opacity(0.5), radius: 3)
                                .accessibilityLabel("AI generated")
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { model.viewer = ViewerState(start: post.id) }
                    .accessibilityAddTraits(.isButton)
                    .accessibilityIdentifier("watch-post-media-\(post.id)")
                if AiMediaFilter.hasAiMedia(post) {
                    Button { aiInfo = true } label: {
                        HStack(spacing: 4) {
                            WatchIconView(.ai, size: 12)
                            Text("Image is AI generated").font(WatchFont.small)
                            Image(systemName: "questionmark.circle.fill").font(.system(size: 11))
                        }
                        .foregroundStyle(WatchColor.muted).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.plain)
                }
            }
            HStack(spacing: 8) {
                Button { model.toggleLike(post.id) } label: {
                    HStack(spacing: 3) {
                        WatchIconView(.heart, size: 22).foregroundStyle(post.liked ? WatchColor.accent : WatchColor.ink)
                        if post.likes > 0 { Text("\(post.likes)").font(WatchFont.small) }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(post.liked ? "Unlike" : "Like")
                .accessibilityValue("\(post.likes)")
                .accessibilityIdentifier("watch-like-\(post.id)")
                Spacer()
                StackedAvatars(people: model.commenters(post), size: 18)
                NavigationLink(value: WatchRoute.comments(post.id)) {
                    WatchIconView(.comment, size: 22).foregroundStyle(WatchColor.ink)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(post.comments.isEmpty ? "Comment" : "\(post.comments.count) comments")
                .accessibilityIdentifier("watch-comment-\(post.id)")
            }
            .padding(.horizontal, 10).padding(.bottom, 10)
        }
        .foregroundStyle(WatchColor.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .watchCard(radius: 18)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("watch-post-\(post.id)")
        .alert("AI generated", isPresented: $aiInfo) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The author marked this picture as made or changed with AI.")
        }
    }
}

/// The square picture, or the video muted and looping (sound plays in the viewer).
struct PostMedia: View {
    @Environment(WatchModel.self) private var model
    let post: Post
    let path: String
    var body: some View {
        if let url = WatchMedia.videoURL(post.video) {
            LoopingVideo(url: url, muted: true, poster: path)
        } else {
            WatchPhoto(path: path, name: post.id, initials: false)
        }
    }
}

struct LoopingVideo: View {
    let url: URL
    var muted: Bool
    var poster: String?
    var playing = true
    @State private var player: AVPlayer?
    @State private var loop: NSObjectProtocol?

    var body: some View {
        ZStack {
            if let poster { WatchPhoto(path: poster, initials: false) }
            if let player {
                VideoPlayer(player: player)
                    .allowsHitTesting(!muted)
                    .accessibilityIdentifier(muted ? "watch-feed-video" : "watch-viewer-video")
            }
        }
        .onAppear {
            // watchOS has no AVPlayerLooper: seek back to the start at the end.
            let video = AVPlayer(url: url)
            video.isMuted = muted
            video.actionAtItemEnd = .none
            loop = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification,
                                                          object: video.currentItem, queue: .main) { _ in
                video.seek(to: .zero)
                video.play()
            }
            player = video
            if playing { video.play() }
        }
        .onDisappear {
            player?.pause()
            player = nil
            if let loop { NotificationCenter.default.removeObserver(loop) }
            loop = nil
        }
        .onChange(of: playing) { _, on in if on { player?.play() } else { player?.pause() } }
    }
}

// MARK: Comments

struct CommentsScreen: View {
    @Environment(WatchModel.self) private var model
    let id: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if let post = model.post(id) {
                    PostCard(post: post)
                    ForEach(post.comments) { comment in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(comment.author).font(WatchFont.lexend(13, .bold))
                            Text(comment.text).font(WatchFont.meta)
                        }
                        .foregroundStyle(WatchColor.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8).watchCard()
                    }
                    if model.isFiller(post: post) {
                        Text(DemoFiller.Hint.post).font(WatchFont.small).foregroundStyle(WatchColor.muted)
                    } else {
                        // Dictation, Scribble or the keyboard (watchOS text input).
                        TextFieldLink(prompt: Text("Comment")) {
                            Label("Add a comment", systemImage: "bubble.left.fill").font(WatchFont.body)
                                .frame(maxWidth: .infinity, minHeight: 40).watchCard(WatchColor.accentSoft)
                        } onSubmit: { text in Task { await model.comment(text, on: id) } }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("watch-add-comment")
                    }
                }
            }
        }
        .backHeader("Posts")
        .task { await model.loadComments(id) }
    }
}

// MARK: Full-screen media (frame 08)

/// What the full-screen viewer shows over the picture. Every state can be left: the back button
/// (a system toolbar button beside the clock, drawn above all content), a tap, or a swipe right.
enum ViewerOverlay: Equatable { case none, text, actions }

/// The picture fills the screen with no text. A tap shows the author and the post text over a
/// dark gradient (iOS viewer caption: picture, name, time, text), top left below the back button
/// and scrollable with the Crown; a tap hides it again. Press and hold shows the large like and
/// comment buttons. Swipe up or down, or the Crown, moves to the next or previous post (only while
/// nothing is shown over the picture). A swipe right, or "‹ Posts", closes the viewer.
struct PostViewer: View {
    @Environment(WatchModel.self) private var model
    let start: String
    @State private var selection: String = ""
    @State private var overlay: ViewerOverlay = .none

    var body: some View {
        let posts = model.feed.filter { model.mediaPath($0) != nil || $0.video != nil }
        let list = posts.contains { $0.id == start } ? posts : (model.post(start).map { [$0] } ?? []) + posts
        NavigationStack {
            ZStack {
                TabView(selection: $selection) {
                    ForEach(list) { post in
                        ViewerPage(post: post, current: selection == post.id) { tapped in
                            overlay = tapped
                        }
                        .tag(post.id)
                    }
                }
                .tabViewStyle(.verticalPage)
                // While text or the buttons show, the Crown scrolls the text instead of paging.
                .disabled(overlay != .none)
                .ignoresSafeArea()

                if let post = list.first(where: { $0.id == selection }) ?? model.post(start) {
                    switch overlay {
                    case .text:
                        ViewerText(post: post) { overlay = .none }
                            .transition(.opacity)
                    case .actions:
                        ViewerActions(post: post) { overlay = .none }
                            .transition(.opacity)
                    case .none:
                        EmptyView()
                    }
                }
            }
            .background(Color.black.ignoresSafeArea())
            .animation(.easeOut(duration: 0.18), value: overlay)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { close() } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left.circle.fill").font(.system(size: 18, weight: .semibold))
                                .symbolRenderingMode(.palette).foregroundStyle(Color.black, Color.white)
                            Text("Posts").font(WatchFont.lexend(15, .medium)).foregroundStyle(.white)
                        }
                        .shadow(color: .black.opacity(0.7), radius: 3)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Back to Posts")
                    .accessibilityIdentifier("watch-viewer-back")
                }
            }
        }
        // Swipe right goes back from every state (vertical swipes still page or scroll).
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
            let dx = value.translation.width, dy = value.translation.height
            if dx > 50, abs(dx) > abs(dy) * 1.5 { close() }
        })
        .onAppear { selection = start }
        .onChange(of: selection) { _, _ in overlay = .none }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("watch-viewer")
        .accessibilityAction(.escape) { close() }
    }

    private func close() {
        overlay = .none
        model.viewer = nil
    }
}

/// One post's picture or video. A tap asks for the text, press and hold for like and comment.
private struct ViewerPage: View {
    @Environment(WatchModel.self) private var model
    let post: Post
    let current: Bool
    let show: (ViewerOverlay) -> Void

    var body: some View {
        ZStack {
            if let url = WatchMedia.videoURL(post.video) {
                LoopingVideo(url: url, muted: false, poster: post.image, playing: current)
            } else if let path = model.mediaPath(post) {
                WatchPhoto(path: path, name: post.id, initials: false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { show(.text) }
        .onLongPressGesture(minimumDuration: 0.45) { show(.actions) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(post.imageAlt ?? "Post by \(model.person(post.authorId)?.name ?? "someone")")
        .accessibilityAction(named: "Show text") { show(.text) }
        .accessibilityAction(named: "Like and comment") { show(.actions) }
        .accessibilityIdentifier("watch-viewer-page-\(post.id)")
    }
}

/// The caption: a dark gradient over the whole picture (darkest at the bottom), and from the top
/// left, just below the back button: picture, name, how long ago, then the text, which the Crown
/// scrolls. A tap anywhere hides it.
private struct ViewerText: View {
    @Environment(WatchModel.self) private var model
    let post: Post
    let hide: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        let author = model.person(post.authorId)
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) {
                    WatchAvatar(person: author, size: 28)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(author.map { DisplayName.postAuthor($0, post: post, own: post.authorId == model.state.me.id) } ?? "SocialHub")
                            .font(WatchFont.lexend(14, .bold)).lineLimit(1)
                        Text(PostTime.label(post, now: Date(), compact: true))
                            .font(WatchFont.small).foregroundStyle(.white.opacity(0.75))
                    }
                    Spacer(minLength: 0)
                }
                Text(post.text).font(WatchFont.lexend(14, .medium))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .padding(.bottom, 16)
        }
        .scrollIndicators(.visible)
        .focusable()
        .focused($focused)
        .background {
            LinearGradient(colors: [.black.opacity(0.62), .black.opacity(0.78), .black.opacity(0.94)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: hide)
        .onAppear { focused = true }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("watch-viewer-text")
        .accessibilityAction(named: "Hide text", hide)
    }
}

/// Press and hold: the large like and comment buttons. A tap beside them hides them.
private struct ViewerActions: View {
    @Environment(WatchModel.self) private var model
    let post: Post
    let hide: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(0.4).ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture(perform: hide)
            VStack(spacing: 14) {
                actionButton(.heart, label: post.liked ? "Unlike" : "Like", tint: post.liked ? WatchColor.accent : WatchColor.inverse) {
                    model.toggleLike(post.id)
                }
                actionButton(.comment, label: "Comment", tint: WatchColor.inverse) {
                    model.viewer = nil
                    model.path.append(.comments(post.id))
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("watch-viewer-actions")
        .accessibilityAction(named: "Hide", hide)
    }

    private func actionButton(_ icon: WatchIcon, label: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            WatchIconView(icon, size: 30)
                .foregroundStyle(tint)
                .frame(width: 84, height: 56)
                .background(Capsule().fill(WatchColor.control))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

// MARK: New post (+ on Posts)

struct PostComposer: View {
    @Environment(WatchModel.self) private var model
    @State private var text = ""
    @State private var audience = "public"
    @State private var sending = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                TextFieldLink(prompt: Text("What’s happening?")) {
                    Text(text.isEmpty ? "Write, dictate or scribble…" : text)
                        .font(WatchFont.body).foregroundStyle(text.isEmpty ? WatchColor.muted : WatchColor.ink)
                        .frame(maxWidth: .infinity, minHeight: 60, alignment: .topLeading).padding(10).watchCard()
                } onSubmit: { text = $0 }
                .buttonStyle(.plain)
                .accessibilityIdentifier("watch-post-text")
                Picker("Who can see it", selection: $audience) {
                    Text("Everyone").tag("public")
                    Text("People I’ve met").tag("met")
                    Text("Close friends").tag("close")
                }
                .font(WatchFont.body)
                PrimaryButton(title: sending ? "Sharing…" : "Share", identifier: "watch-post-share") {
                    sending = true
                    Task {
                        if await model.publish(text, audience: audience) { model.path.removeAll() }
                        sending = false
                    }
                }
                .disabled(sending || text.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .foregroundStyle(WatchColor.ink)
        }
        .backHeader("Posts")
    }
}
