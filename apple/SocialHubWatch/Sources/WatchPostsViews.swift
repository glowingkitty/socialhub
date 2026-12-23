// Posts on the watch: frame 07 (feed) and frame 08 (full-screen media). The feed order, circles,
// dummy posts and AI filter are iOS `visiblePosts` (`PostCircles`, `DemoFiller`, `AiMediaFilter`).
import AVFoundation
import AVKit
import MapKit
import SocialHubKit
import SwiftUI
import WatchKit

struct PostsScreen: View {
    @Environment(WatchModel.self) private var model
    var body: some View {
        let sections = model.feedSections
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 6) {
                let toggle = ViewToggle(grid: Binding(get: { model.postsGrid }, set: { model.postsGrid = $0 }))
                toggle.frame(maxWidth: .infinity)
                if sections.latest == nil, sections.groups.isEmpty {
                    Text(L10n.Watch.noPosts).font(WatchFont.meta).foregroundStyle(WatchColor.muted).padding(.top, 20)
                }
                if let latest = sections.latest {
                    WatchGroupHeading(heading: ListHeading(title: L10n.Watch.latestPost))
                        .accessibilityIdentifier("watch-latest-own-heading")
                    if model.postsGrid {
                        // Like iPhone and web: your latest post sits in the grid too.
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)], spacing: 5) {
                            PostTile(post: latest)
                        }
                    } else {
                        LatestOwnRow(post: latest)
                    }
                }
                ForEach(sections.groups) { group in
                    if let heading = group.heading {
                        WatchGroupHeading(heading: heading)
                            .accessibilityIdentifier("watch-posts-heading-\(group.key)")
                    }
                    if model.postsGrid {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)], spacing: 5) {
                            ForEach(group.items) { PostTile(post: $0) }
                        }
                    } else {
                        ForEach(group.items) { PostCard(post: $0) }
                    }
                }
            }
        }
        .scrollTicks()
        .task { await model.refresh() }
    }
}

/// List or grid (iOS posts header toggle).
struct ViewToggle: View {
    @Binding var grid: Bool
    var body: some View {
        HStack(spacing: 6) {
            option(L10n.Watch.a11yListView, id: "list", symbol: "rectangle.grid.1x2", on: !grid) { grid = false }
            option(L10n.Watch.a11yGridView, id: "grid", symbol: "square.grid.2x2", on: grid) { grid = true }
        }
    }
    private func option(_ label: String, id: String, symbol: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 20, weight: .semibold))
                .foregroundStyle(on ? WatchColor.inverse : WatchColor.ink)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Capsule().fill(on ? WatchColor.control : WatchColor.surfaceStrong))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("watch-posts-\(id)")
    }
}

/// A list heading as on iOS (`GroupHeadingView`): the small kicker above, the large name below.
struct WatchGroupHeading: View {
    let heading: ListHeading
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let kicker = heading.kicker, !kicker.isEmpty {
                Text(kicker).font(WatchFont.lexend(11, .medium)).foregroundStyle(WatchColor.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(heading.title).font(WatchFont.lexend(15, .bold)).foregroundStyle(WatchColor.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// "Your latest post" as one compact row (iOS `LatestOwnRow`): your picture, the text cut to two
/// lines with "time · place", and a square thumbnail when it has media. The picture is its own
/// tap target (owner, 6 Dec 2026): your profile with your posts. The rest opens the post: media
/// in the full-screen viewer, a text post with its comments.
struct LatestOwnRow: View {
    @Environment(WatchModel.self) private var model
    let post: Post

    var body: some View {
        let media = model.mediaPath(post) ?? (post.video != nil ? post.image : nil)
        HStack(spacing: 0) {
            NavigationLink(value: WatchRoute.profile) {
                WatchAvatar(person: model.me, size: 26)
                    .padding(.leading, 6)
                    .padding(.trailing, 6)
                    .frame(minWidth: 44, minHeight: 44)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.Watch.a11yOpenYourProfile)
            .accessibilityIdentifier("watch-latest-own-author-\(post.id)")
            Button {
                if media != nil { model.viewer = ViewerState(start: post.id) } else { model.path.append(.comments(post.id)) }
            } label: {
                HStack(spacing: 7) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(LatestOwnPosts.rowText(post)).font(WatchFont.lexend(12, .semibold)).lineLimit(1)
                        Text(LatestOwnPosts.meta(post, now: Date())).font(WatchFont.small).foregroundStyle(WatchColor.muted).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    if let media {
                        WatchPhoto(path: media, name: post.id, initials: false)
                            .frame(width: 34, height: 34)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
                .foregroundStyle(WatchColor.ink)
                .padding(.vertical, 5)
                .padding(.trailing, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(post.text.isEmpty ? L10n.Watch.a11yOpenLatest : L10n.Watch.a11yOpenLatestText(text: post.text))
            .accessibilityIdentifier("watch-latest-own-\(post.id)")
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .watchCard(radius: 16)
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
                NavigationLink(value: authorRoute) { WatchAvatar(person: author, size: 32) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(post.authorId == "me" || post.authorId == model.state.me.id ? L10n.Watch.a11yOpenYourProfile : author.map { L10n.Watch.a11yOpenProfileOf(name: $0.name) } ?? L10n.Watch.a11yOpenAuthorProfile)
                    .accessibilityIdentifier("watch-post-avatar-\(post.id)")
                VStack(alignment: .leading, spacing: 1) {
                    NavigationLink(value: authorRoute) {
                        Text(author.map { DisplayName.postAuthor($0, post: post, own: post.authorId == model.state.me.id) } ?? "SocialHub") // i18n-ignore: product name
                            .font(WatchFont.lexend(14, .bold)).lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("watch-post-author-\(post.id)")
                    HStack(spacing: 4) {
                        Text(PostTime.label(post, now: Date(), compact: true)).font(WatchFont.small).foregroundStyle(WatchColor.muted)
                        if let symbol = AudienceSymbol.name(post.audience) {
                            Image(systemName: symbol).font(.system(size: 9, weight: .bold)).foregroundStyle(WatchColor.muted)
                                .accessibilityLabel(post.audience)
                        }
                        if model.isFiller(post: post) {
                            Text(L10n.Watch.dummy).font(WatchFont.lexend(9, .bold)).foregroundStyle(WatchColor.muted)
                        }
                    }
                    if let place = WatchNavigation.shortPlace(post.location?.label, limit: 16) {
                        NavigationLink(value: WatchRoute.postPlace(post.id)) {
                            Label(place, systemImage: "mappin").font(WatchFont.small).foregroundStyle(WatchColor.muted).lineLimit(1)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L10n.Watch.a11yPlace(place: post.location?.label ?? place))
                        .accessibilityHint(L10n.Watch.a11yShowsOnMap)
                        .accessibilityIdentifier("watch-post-place-\(post.id)")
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
                                .accessibilityLabel(L10n.Watch.aiGenerated)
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
                            Text(L10n.Watch.imageIsAi).font(WatchFont.small)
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
                        if post.likes > 0 { Text(String(post.likes)).font(WatchFont.small) }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(post.liked ? L10n.Watch.unlike : L10n.Watch.like)
                .accessibilityValue(String(post.likes))
                .accessibilityIdentifier("watch-like-\(post.id)")
                Spacer()
                StackedAvatars(people: model.commenters(post), size: 18)
                NavigationLink(value: WatchRoute.comments(post.id)) {
                    WatchIconView(.comment, size: 22).foregroundStyle(WatchColor.ink)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(post.comments.isEmpty ? L10n.Watch.comment : L10n.Watch.commentsCount(count: post.comments.count))
                .accessibilityIdentifier("watch-comment-\(post.id)")
            }
            .padding(.horizontal, 10).padding(.bottom, 10)
        }
        .foregroundStyle(WatchColor.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .watchCard(radius: 18)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("watch-post-\(post.id)")
        .alert(L10n.Watch.aiGenerated, isPresented: $aiInfo) {
            Button(L10n.Common.ok, role: .cancel) {}
        } message: {
            Text(L10n.Watch.aiExplain)
        }
    }
}

extension PostCard {
    /// Your own posts open your profile; anyone else's their profile (private for people you've met).
    var authorRoute: WatchRoute {
        post.authorId == "me" || post.authorId == model.state.me.id ? .profile : .person(post.authorId)
    }
}

/// Grid view (iOS posts grid): two square tiles per row, the picture or the start of the text;
/// a tap opens the full-screen viewer (or the comments of a text post).
struct PostTile: View {
    @Environment(WatchModel.self) private var model
    let post: Post
    var body: some View {
        let media = model.mediaPath(post) ?? (post.video != nil ? post.image : nil)
        Button {
            if media != nil { model.viewer = ViewerState(start: post.id) } else { model.path.append(.comments(post.id)) }
        } label: {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if let media {
                        PostMedia(post: post, path: media)
                    } else {
                        Text(post.text).font(WatchFont.lexend(11, .medium)).foregroundStyle(WatchColor.ink)
                            .lineLimit(5).padding(6)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .background(WatchColor.surfaceStrong)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if model.mediaPaths(post).count > 1 {
                        Label("\(model.mediaPaths(post).count)", systemImage: "square.on.square") // i18n-ignore
                            .font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 5).padding(.vertical, 3)
                            .background(Capsule().fill(.black.opacity(0.55))).padding(4)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if post.video != nil || post.attachments?.first?.isVideo == true {
                        Image(systemName: "play.fill").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                            .padding(4).background(Circle().fill(.black.opacity(0.5))).padding(4)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(post.imageAlt ?? (post.text.isEmpty ? L10n.Watch.postFallback : post.text))
        .accessibilityIdentifier("watch-post-tile-\(post.id)")
    }
}

/// Where a post was shared, on the in-app map (iOS opens the posts map at the pin).
struct PostPlaceScreen: View {
    @Environment(WatchModel.self) private var model
    let id: String
    var body: some View {
        let post = model.post(id)
        Group {
            if let location = post?.location {
                let coordinate = CLLocationCoordinate2D(latitude: location.latitude, longitude: location.longitude)
                Map(initialPosition: .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: location.precision == "exact" ? 800 : 12_000,
                                                                longitudinalMeters: location.precision == "exact" ? 800 : 12_000))) {
                    Marker(PostLocations.text(location), coordinate: coordinate).tint(WatchColor.accent)
                }
                .ignoresSafeArea(edges: .bottom)
                .accessibilityIdentifier("watch-post-place-map")
            } else {
                Text(L10n.Watch.noPlace).font(WatchFont.meta).foregroundStyle(WatchColor.muted)
            }
        }
        .backHeader(model.tab.title)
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
                        TextFieldLink(prompt: Text(L10n.Watch.comment)) {
                            Label(L10n.Watch.addComment, systemImage: "bubble.left.fill").font(WatchFont.body)
                                .frame(maxWidth: .infinity, minHeight: 40).watchCard(WatchColor.accentSoft)
                        } onSubmit: { text in Task { await model.comment(text, on: id) } }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("watch-add-comment")
                    }
                }
            }
        }
        .backHeader(L10n.Common.posts)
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
        // One vertical sequence: all pictures of a post (with a page indicator), then the next post.
        let pages: [ViewerEntry] = list.flatMap { post in
            let count = max(1, model.mediaPaths(post).count)
            return (0..<count).map { ViewerEntry(post: post, index: $0, count: count) }
        }
        let selectedPost = pages.first { $0.key == selection }?.post.id
        NavigationStack {
            ZStack {
                TabView(selection: $selection) {
                    ForEach(pages) { entry in
                        ViewerPage(post: entry.post, index: entry.index, count: entry.count,
                                   current: selection == entry.key) { tapped in
                            overlay = tapped
                        }
                        .tag(entry.key)
                    }
                }
                .tabViewStyle(.verticalPage)
                // While text or the buttons show, the Crown scrolls the text instead of paging.
                .disabled(overlay != .none)
                .ignoresSafeArea()

                if let post = list.first(where: { $0.id == selectedPost }) ?? model.post(start) {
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
                            Text(L10n.Common.posts).font(WatchFont.lexend(15, .medium)).foregroundStyle(.white)
                        }
                        .shadow(color: .black.opacity(0.7), radius: 3)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L10n.Watch.a11yBackTo(title: L10n.Common.posts))
                    .accessibilityIdentifier("watch-viewer-back")
                }
            }
        }
        // Swipe right goes back from every state (vertical swipes still page or scroll).
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
            let dx = value.translation.width, dy = value.translation.height
            if dx > 50, abs(dx) > abs(dy) * 1.5 { close() }
        })
        .onAppear { selection = "\(start)#0" }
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
private struct ViewerEntry: Identifiable {
    let post: Post
    let index: Int
    let count: Int
    var key: String { "\(post.id)#\(index)" }
    var id: String { key }
}

private struct ViewerPage: View {
    @Environment(WatchModel.self) private var model
    let post: Post
    var index = 0
    var count = 1
    let current: Bool
    let show: (ViewerOverlay) -> Void

    var body: some View {
        ZStack {
            if index == 0, let url = WatchMedia.videoURL(post.video) {
                LoopingVideo(url: url, muted: false, poster: post.image, playing: current)
            } else if let path = model.mediaPaths(post).indices.contains(index) ? model.mediaPaths(post)[index] : model.mediaPath(post) {
                WatchPhoto(path: path, name: post.id, initials: false)
            }
            if index == 0, post.video != nil, WatchMedia.videoURL(post.video) == nil {
                // Media off (no bundled demo video): the poster with the play disc, no video requested.
                WatchPlayDisc()
            }
            if count > 1 {
                HStack {
                    Spacer()
                    VStack(spacing: 4) {
                        ForEach(0..<count, id: \.self) { dot in
                            Circle().fill(dot == index ? Color.white : Color.white.opacity(0.4)).frame(width: 6, height: 6)
                        }
                    }
                    .padding(.vertical, 6).padding(.horizontal, 4)
                    .background(Capsule().fill(.black.opacity(0.45)))
                    .padding(.trailing, 3)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(index + 1)/\(count)") // i18n-ignore
                .accessibilityIdentifier("watch-viewer-pages")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .onTapGesture { show(.text) }
        .onLongPressGesture(minimumDuration: 0.45) { show(.actions) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(post.imageAlt ?? model.person(post.authorId).map { L10n.Watch.a11yPostBy(name: $0.name) } ?? L10n.Watch.a11yPostBySomeone)
        .accessibilityAction(named: L10n.Watch.actionShowText) { show(.text) }
        .accessibilityAction(named: L10n.Watch.actionLikeComment) { show(.actions) }
        .accessibilityIdentifier("watch-viewer-page-\(post.id)")
    }
}

/// The media-off stand-in for a demo video (docs/specs/media-placeholders.md, iOS
/// `DemoPicture(video:)`): a black disc at 35% with radius 0.14 × the shorter side and a white
/// play triangle, centred.
struct WatchPlayDisc: View {
    var body: some View {
        GeometryReader { proxy in
            let diameter = min(proxy.size.width, proxy.size.height) * 0.28
            ZStack {
                Circle().fill(Color.black.opacity(0.35))
                PlayTriangle().fill(Color.white)
            }
            .frame(width: diameter, height: diameter)
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.Posts.altPostVideo)
        .accessibilityIdentifier("watch-viewer-video-placeholder")
    }
}

private struct PlayTriangle: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width, rect.height) / 2
        let x = rect.midX, y = rect.midY
        var triangle = Path()
        triangle.move(to: CGPoint(x: x - 0.35 * radius, y: y - 0.5 * radius))
        triangle.addLine(to: CGPoint(x: x - 0.35 * radius, y: y + 0.5 * radius))
        triangle.addLine(to: CGPoint(x: x + 0.55 * radius, y: y))
        triangle.closeSubpath()
        return triangle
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
                        Text(author.map { DisplayName.postAuthor($0, post: post, own: post.authorId == model.state.me.id) } ?? "SocialHub") // i18n-ignore: product name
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
        .accessibilityAction(named: L10n.Watch.actionHideText, hide)
    }
}

/// Press and hold: the large like and comment buttons over the blurred picture (fading in and
/// out). Like plays a heart and a wave of hearts across the screen, then the buttons close by
/// themselves. A tap beside them hides them.
private struct ViewerActions: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let post: Post
    let hide: () -> Void
    @State private var burst = false
    @State private var liking = false

    var body: some View {
        ZStack {
            Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
                .overlay(Color.black.opacity(0.25).ignoresSafeArea())
            VStack(spacing: 8) {
                actionButton(.heart, label: post.liked ? L10n.Watch.unlike : L10n.Watch.like, tint: post.liked ? WatchColor.accent : WatchColor.inverse,
                             identifier: "watch-viewer-like") { like() }
                actionButton(.comment, label: L10n.Watch.comment, tint: WatchColor.inverse, identifier: "watch-viewer-comment") {
                    model.viewer = nil
                    model.path.append(.comments(post.id))
                }
                actionButton(.share, label: L10n.Common.share, tint: WatchColor.inverse, identifier: "watch-viewer-share") {
                    model.viewer = nil
                    model.path.append(.shareItem("post:\(post.id)")) // i18n-ignore
                }
            }
            .opacity(burst ? 0 : 1)
            if burst { HeartWave(reduceMotion: reduceMotion).allowsHitTesting(false) }
        }
        // A tap anywhere but on the two buttons hides them.
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture(perform: hide)
        .onAppear { WKInterfaceDevice.current().play(.click) } // haptic: the action buttons are up
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("watch-viewer-actions")
        .accessibilityAction(named: L10n.Watch.actionHide, hide)
    }

    private func like() {
        guard !liking else { return }
        let liked = post.liked
        model.toggleLike(post.id)
        guard !liked else { hide(); return }
        liking = true
        WKInterfaceDevice.current().play(.success)
        withAnimation(.easeOut(duration: 0.15)) { burst = true }
        Task {
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 600 : 1_400))
            hide()
        }
    }

    private func actionButton(_ icon: WatchIcon, label: String, tint: Color, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            WatchIconView(icon, size: 30)
                .foregroundStyle(tint)
                .frame(width: 84, height: 46)
                .background(Capsule().fill(WatchColor.control))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}

/// The like animation: a big heart pops in the middle while a wave of small hearts rises
/// across the screen and fades.
private struct HeartWave: View {
    let reduceMotion: Bool
    @State private var go = false

    private struct Heart: Identifiable {
        let id: Int
        var x: CGFloat { CGFloat(id % 7) / 6 }
        var delay: Double { Double(id) * 0.045 }
        var size: CGFloat { CGFloat(12 + (id * 7) % 14) }
    }

    private static let hearts: [Heart] = (0..<14).map { Heart(id: $0) }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                if !reduceMotion {
                    ForEach(Self.hearts) { heart in
                        smallHeart(heart, in: proxy.size)
                    }
                }
                bigHeart.position(x: proxy.size.width / 2, y: proxy.size.height / 2)
            }
        }
        .ignoresSafeArea()
        .onAppear { go = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.Watch.liked)
        .accessibilityIdentifier("watch-viewer-heart")
    }

    private func smallHeart(_ heart: Heart, in size: CGSize) -> some View {
        let x: CGFloat = 12 + heart.x * (size.width - 24)
        let y: CGFloat = go ? -20 : size.height + 20
        return Image(systemName: "heart.fill")
            .font(.system(size: heart.size))
            .foregroundStyle(WatchColor.accent)
            .position(x: x, y: y)
            .opacity(go ? 0 : 0.95)
            .animation(.easeOut(duration: 0.9).delay(heart.delay), value: go)
    }

    private var bigHeart: some View {
        Image(systemName: "heart.fill")
            .font(.system(size: 64))
            .foregroundStyle(WatchColor.accent)
            .shadow(color: .black.opacity(0.35), radius: 6)
            .scaleEffect(go ? 1 : 0.3)
            .opacity(go ? 1 : 0)
            .animation(.spring(response: 0.3, dampingFraction: 0.55), value: go)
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
                TextFieldLink(prompt: Text(L10n.Watch.composePrompt)) {
                    Text(text.isEmpty ? L10n.Watch.composePlaceholder : text)
                        .font(WatchFont.body).foregroundStyle(text.isEmpty ? WatchColor.muted : WatchColor.ink)
                        .frame(maxWidth: .infinity, minHeight: 60, alignment: .topLeading).padding(10).watchCard()
                } onSubmit: { text = $0 }
                .buttonStyle(.plain)
                .accessibilityIdentifier("watch-post-text")
                Picker(L10n.Watch.whoCanSee, selection: $audience) {
                    Text(L10n.Watch.audienceEveryone).tag("public")
                    Text(L10n.Watch.audienceMet).tag("met")
                    Text(L10n.Watch.audienceClose).tag("close")
                }
                .font(WatchFont.body)
                PrimaryButton(title: sending ? L10n.Watch.sharing : L10n.Common.share, identifier: "watch-post-share") {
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
        .backHeader(L10n.Common.posts)
    }
}
