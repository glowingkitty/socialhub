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

/// The picture fills the screen with no text. A tap shows the post text on a scrim; press and
/// hold shows the large like and comment buttons. Swipe up or down, or the Digital Crown, moves
/// to the next or previous post, like the iOS full-screen viewer. Videos play with sound.
struct PostViewer: View {
    @Environment(WatchModel.self) private var model
    let start: String
    @State private var selection: String = ""

    var body: some View {
        let posts = model.feed.filter { model.mediaPath($0) != nil || $0.video != nil }
        let list = posts.contains { $0.id == start } ? posts : (model.post(start).map { [$0] } ?? []) + posts
        TabView(selection: $selection) {
            ForEach(list) { post in
                ViewerPage(post: post, current: selection == post.id).tag(post.id)
            }
        }
        .tabViewStyle(.verticalPage)
        .ignoresSafeArea()
        .background(Color.black.ignoresSafeArea())
        .overlay(alignment: .topLeading) {
            Button { model.viewer = nil } label: {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left.circle.fill").font(.system(size: 18, weight: .semibold))
                        .symbolRenderingMode(.palette).foregroundStyle(Color.black, Color.white)
                    Text("Posts").font(WatchFont.lexend(15, .medium)).foregroundStyle(.white)
                }
                .shadow(color: .black.opacity(0.7), radius: 3)
            }
            .buttonStyle(.plain)
            .padding(.leading, 8).padding(.top, 4)
            .accessibilityLabel("Back to Posts")
            .accessibilityIdentifier("watch-viewer-back")
        }
        .onAppear { selection = start }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("watch-viewer")
    }
}

private struct ViewerPage: View {
    @Environment(WatchModel.self) private var model
    let post: Post
    let current: Bool
    @State private var showText = false
    @State private var showActions = false

    var body: some View {
        ZStack {
            if let url = WatchMedia.videoURL(post.video) {
                LoopingVideo(url: url, muted: false, poster: post.image, playing: current)
            } else if let path = model.mediaPath(post) {
                WatchPhoto(path: path, name: post.id, initials: false)
            }
            if showText {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(model.person(post.authorId)?.name ?? "").font(WatchFont.lexend(14, .bold))
                        Text(post.text).font(WatchFont.lexend(14, .medium))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.top, 30)
                }
                .background(Color.black.opacity(0.62))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("watch-viewer-text")
            }
            if showActions {
                Color.black.opacity(0.35)
                VStack(spacing: 14) {
                    actionButton(.heart, label: post.liked ? "Unlike" : "Like", tint: post.liked ? WatchColor.accent : WatchColor.inverse) {
                        model.toggleLike(post.id)
                    }
                    actionButton(.comment, label: "Comment", tint: WatchColor.inverse) {
                        model.viewer = nil
                        model.path.append(.comments(post.id))
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("watch-viewer-actions")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture {
            if showActions { showActions = false } else { showText.toggle() }
        }
        .onLongPressGesture(minimumDuration: 0.45) { showText = false; showActions = true }
        .onChange(of: current) { _, on in if !on { showText = false; showActions = false } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(post.imageAlt ?? "Post by \(model.person(post.authorId)?.name ?? "someone")")
        .accessibilityAction(named: "Show text") { showText.toggle() }
        .accessibilityAction(named: "Like and comment") { showActions = true }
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
