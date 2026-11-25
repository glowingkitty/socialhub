// A post card: author row (photo, name, time, audience dot, place), text, photo or video
// (opens the fullscreen viewer), AI note, and the footer with like (pop + ring burst, rolling
// count), comment count with commenter photos, and the comments toggle that expands the
// comments below (300 ms ease-in-out). `PostFeed` stacks cards with the web spacing.
// Profile pages reuse both.
//
// Web counterparts: frontend/src/lib/components/PostCard.tsx, PostCard.css,
// frontend/src/lib/components/PostComments.tsx, PostComments.css,
// frontend/src/lib/pages/PostsPage.css (.post-feed gap), frontend/src/lib/post-location.ts
import SwiftUI
import SocialHubKit

/// Cards in a vertical stack: 21pt apart (26pt on wide layouts).
struct PostFeed: View {
    @Environment(\.shellMetrics) private var metrics
    @Environment(AppModel.self) private var model
    let posts: [Post]
    var gallery: [Post]? = nil
    var destination: OwnPostDestination? = nil

    var body: some View {
        let media = gallery ?? posts.filter(PostsMediaGrid.hasMedia)
        let spacing: CGFloat = metrics.wide ? 26 : 21
        if destination == nil {
            LazyVStack(spacing: spacing) { cards(media) }
        } else {
            VStack(spacing: spacing) { cards(media) }
        }
    }

    private func cards(_ media: [Post]) -> some View {
        ForEach(posts) { post in
            let active = destination?.id == post.id
            PostCard(post: post, gallery: media, startsWithComments: active && destination?.comments == true)
                .modifier(OwnPostHighlight(active: active || model.publishedPostID == post.id))
                .id(post.id)
        }
    }
}

struct OwnPostHighlight: ViewModifier {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let active: Bool
    var radius: CGFloat = 23
    @State private var highlighted = false
    @State private var entered = false

    func body(content: Content) -> some View {
        content
            .opacity(active && !reduced && !entered ? 0.55 : 1)
            .offset(y: active && !reduced && !entered ? 8 : 0)
            .overlay {
                if highlighted {
                    RoundedRectangle(cornerRadius: radius)
                        .strokeBorder(theme.accent, lineWidth: 2)
                        .padding(-3)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .task(id: active) {
                guard active else {
                    highlighted = false
                    entered = false
                    return
                }
                highlighted = true
                await Task.yield()
                withAnimation(reduced ? nil : .easeOut(duration: 0.24)) { entered = true }
                try? await Task.sleep(for: .seconds(2.4))
                if !Task.isCancelled { highlighted = false }
            }
    }
}

struct PostCard: View {
    @Environment(\.searchHighlight) private var query
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.shellMetrics) private var metrics
    let post: Post
    var gallery: [Post] = []
    var startsWithComments = false

    @State private var commentsOpen = false
    @State private var commentsMounted = false
    @State private var commentsExpanded = false
    @State private var fullscreen = false
    @State private var closeTask: Task<Void, Never>?

    init(post: Post, gallery: [Post] = [], startsWithComments: Bool = false) {
        self.post = post
        self.gallery = gallery
        self.startsWithComments = startsWithComments
    }

    /// The live post (likes and comments change while the card is on screen).
    private var current: Post { model.postById(post.id) ?? post }
    private var author: Person? { model.person(current.authorId) }
    private var hasMedia: Bool { PostsMediaGrid.hasMedia(current) }

    var body: some View {
        let item = current
        VStack(alignment: .leading, spacing: 0) {
            header(item)
            Text(SearchHighlight.text(item.text, query: query, theme: theme))
                .font(.lexend(16, .medium))
                .lineSpacing(metrics.wide ? 6 : 0)
                .foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 19)
                .padding(.top, hasMedia ? (metrics.wide ? 16 : 7) : 17)
                .padding(.bottom, hasMedia ? (metrics.wide ? 18 : 14) : 13)
            if hasMedia { media(item) }
            if item.ai == true { aiNote }
            footer(item)
            if commentsMounted {
                PostComments(post: item)
                    .frame(height: commentsExpanded ? nil : 0, alignment: .top)
                    .clipped()
            }
        }
        .padding(1) // inside the 1pt border, like the web's border box
        .background(theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 23, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 23, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("post-\(item.id)")
        .onAppear {
            if startsWithComments && !commentsOpen { setComments(true, animated: false) }
        }
        .coverPresentation(isPresented: $fullscreen) {
            let index = gallery.firstIndex { $0.id == item.id }
            PostMediaViewer(posts: index == nil ? [item] : gallery, initialIndex: index ?? 0,
                            close: { presentMedia(false) })
                .environment(model)
                .environment(\.theme, theme)
                .environment(\.searchHighlight, query)
                .environment(\.reducedMotion, reduced)
        }
    }

    // MARK: Header

    private func header(_ item: Post) -> some View {
        Button {
            model.openPostAuthor(item.authorId)
        } label: {
            HStack(spacing: 10) {
                Avatar(path: author?.avatar, size: 47, id: author?.id, name: author?.name)
                VStack(alignment: .leading, spacing: 2) {
                    Text(SearchHighlight.text(author?.name ?? "", query: query, theme: theme))
                        .font(.lexend(16, .bold))
                        .foregroundStyle(theme.ink)
                    metaLine(item)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .padding(.top, metrics.wide ? 14 : 10)
        .padding(.leading, metrics.wide ? 15 : 9)
        .padding(.trailing, 9)
        .accessibilityLabel(headerLabel(item))
        .accessibilityHint("Opens the author's profile")
        .accessibilityIdentifier("post-author-\(item.id)")
    }

    private func headerLabel(_ item: Post) -> String {
        let audience = item.audience == "met" ? "People you have met" : item.audience == "close" ? "Close friends" : "Public"
        var parts = [author?.name ?? "", item.time, audience]
        if let location = item.location { parts.append("Shared from \(PostLocations.text(location))") }
        return parts.joined(separator: ", ")
    }

    /// "2 min ago ● Met  📍 xHain Hack & Makespace": the place wraps to its own line when it
    /// does not fit (inline-flex on the web).
    @ViewBuilder
    private func metaLine(_ item: Post) -> some View {
        if let location = item.location {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    timeAndAudience(item)
                    place(location).padding(.leading, 6)
                }
                VStack(alignment: .leading, spacing: 0) {
                    timeAndAudience(item)
                    place(location).padding(.leading, 6)
                }
            }
        } else {
            timeAndAudience(item)
        }
    }

    private func timeAndAudience(_ item: Post) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(item.time)
                .font(.lexend(14))
                .foregroundStyle(theme.ink)
            Text(item.audience == "met" ? "● Met" : item.audience == "close" ? "♥ Close friends" : "◎ Public")
                .font(.lexend(9.6))
                .foregroundStyle(theme.muted)
        }
        .lineLimit(1)
    }

    private func place(_ location: PostLocation) -> some View {
        HStack(spacing: 3) {
            PostLocationPinShape()
                .fill(theme.ink, style: FillStyle(eoFill: true))
                .frame(width: 10, height: 12)
            Text(SearchHighlight.text(PostLocations.text(location), query: query, theme: theme))
                .font(.lexend(14))
                .foregroundStyle(theme.ink)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    // MARK: Media

    private func media(_ item: Post) -> some View {
        let local = item.attachments?.first
        let isVideo = local?.isVideo == true || item.video != nil
        let portrait = item.mediaLayout == "portrait"
        let fixtureRatio: CGFloat = metrics.wide ? (portrait ? 700.0 / 766.0 : 700.0 / 437.0) : (portrait ? 362.0 / 580.0 : 1.6)
        let ratio = local.map { CGFloat($0.width) / max(1, CGFloat($0.height)) } ?? fixtureRatio
        return Button {
            presentMedia(true)
        } label: {
            Color.clear
                .aspectRatio(ratio, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .overlay {
                    if let local {
                        LocalPostImage(attachment: local, thumbnail: isVideo, contentMode: .fit)
                    } else {
                        WebPhoto(path: item.image ?? item.video, contentMode: metrics.wide && portrait ? .fit : .fill,
                                 placeholderKey: "post/\(item.id)", shape: portrait ? .portrait : .landscape)
                    }
                }
                .background(theme.surfaceStrong)
                .clipped()
                .overlay {
                    if isVideo { PostPlaySymbol(size: 60) }
                }
                .overlay(alignment: .bottomTrailing) {
                    if let duration = local?.duration {
                        PostMediaBadge(title: PostMediaPreparation.durationLabel(duration)).padding(8)
                    } else if let count = item.attachments?.count, count > 1 {
                        PostMediaBadge(title: "\(count) photos").padding(8)
                    } else if item.ai == true {
                        IconView(.ai, size: 19)
                            .foregroundStyle(Color.hex(0x262626))
                            .padding(3)
                            .background(Circle().fill(Color.white.opacity(0.79)))
                            .padding(8)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(isVideo ? "Open video fullscreen" : "Open photo fullscreen")
        .accessibilityValue(item.imageAlt ?? (isVideo ? "Video shared with the post" : "Photo shared with the post"))
        .focusEffectDisabled(fullscreen)
        .accessibilityIdentifier("post-media-\(item.id)")
    }

    private func presentMedia(_ shown: Bool) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { fullscreen = shown }
    }

    private var aiNote: some View {
        HStack(spacing: 6) {
            IconView(.ai, size: 19).foregroundStyle(theme.muted)
            Text("Image is AI generated")
                .font(.lexend(14))
                .foregroundStyle(theme.muted)
            Text("?")
                .font(.lexend(11.2))
                .foregroundStyle(theme.ink)
                .frame(width: 16, height: 16)
                .background(Circle().fill(theme.surfaceStrong))
                .accessibilityLabel("The author marked this image as generated with AI.")
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 6)
        .accessibilityElement(children: .combine)
    }

    // MARK: Footer

    private func footer(_ item: Post) -> some View {
        HStack(spacing: 0) {
            PostLikeButton(liked: item.liked, likes: item.likes) {
                if !item.liked { Haptics.like() }
                model.togglePostLike(item.id)
            }
            .accessibilityIdentifier("like-\(item.id)")
            Spacer(minLength: 4)
            Button { setComments(!commentsOpen, animated: true) } label: { counts(item) }
                .buttonStyle(.pressableFlat)
                .accessibilityLabel("\(item.likes) likes, \(item.comments.count) comments")
                .accessibilityIdentifier("comment-count-\(item.id)")
            Spacer(minLength: 4)
            Button { setComments(!commentsOpen, animated: true) } label: {
                IconView(.comment, size: 24)
                    .foregroundStyle(theme.accent)
                    .frame(width: 40, height: 36)
                    .background(Circle().fill(commentsOpen ? theme.accentSoft : Color.clear).frame(width: 40, height: 40))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(commentsOpen ? "Hide comments" : "Show comments")
            .accessibilityValue(commentsOpen ? "Expanded" : "Collapsed")
            .accessibilityIdentifier("comments-\(item.id)")
            if item.authorId == model.state.me.id {
                Spacer(minLength: 4)
                Button {
                    model.openOwnPost(OwnPostDestination(id: item.id))
                } label: {
                    IconView(.share, size: 18)
                        .foregroundStyle(theme.accent)
                        .frame(width: 40, height: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pressableFlat)
                .accessibilityLabel("Open post link with comments")
                .accessibilityIdentifier("post-link-\(item.id)")
            }
        }
        .padding(.horizontal, 13)
        .padding(.top, metrics.wide ? 8 : 3)
        .padding(.bottom, metrics.wide ? 10 : 6)
        .frame(minHeight: 44)
    }

    /// Comment count, followed by up to three commenter photos and "+N" when there are comments.
    private func counts(_ item: Post) -> some View {
        HStack(spacing: 5) {
            Text("\(item.comments.count)")
            IconView(.miniComment, size: 12)
            if !item.comments.isEmpty {
                Text("by")
                HStack(spacing: -6) {
                    ForEach(Array(item.comments.prefix(3).enumerated()), id: \.offset) { entry in
                        let person = model.commenter(entry.element)
                        Avatar(path: person?.avatar, size: 20, ring: 1, id: person?.id, name: person?.name)
                    }
                }
                .padding(.leading, -3)
                if item.comments.count > 3 {
                    Text("+\(item.comments.count - 3)")
                }
            }
        }
        .font(.lexend(14))
        .foregroundStyle(theme.accent)
        .padding(4)
        .contentShape(Capsule())
    }

    // MARK: Comments reveal

    /// Opening mounts the comments at height 0, then grows them; closing shrinks them and
    /// unmounts once closed (web grid rows 0fr ↔ 1fr, 300 ms). Reduced motion: no animation.
    private func setComments(_ open: Bool, animated: Bool) {
        commentsOpen = open
        closeTask?.cancel()
        let animation: Animation? = (animated && !reduced) ? Animation.timingCurve(0.65, 0, 0.35, 1, duration: 0.3) : nil
        if open {
            commentsMounted = true
            if animation == nil {
                commentsExpanded = true
            } else {
                DispatchQueue.main.async {
                    withAnimation(animation) { commentsExpanded = true }
                }
            }
        } else {
            withAnimation(animation) { commentsExpanded = false }
            let delay: UInt64 = animation == nil ? 0 : 320_000_000
            closeTask = Task { @MainActor in
                if delay > 0 { try? await Task.sleep(nanoseconds: delay) }
                guard !Task.isCancelled, !commentsOpen else { return }
                commentsMounted = false
            }
        }
    }
}

// MARK: Like

/// Outline heart that fills red when liked; liking pops it (1 → 1.3 → 0.94 → 1, 420 ms) with
/// a red ring bursting out (460 ms) and rolls the count. Reduced motion: only the colour changes.
struct PostLikeButton: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let liked: Bool
    let likes: Int
    let action: () -> Void

    @State private var pops = 0
    @State private var rolls = 0

    static let red = Color.hex(0xe0245e)
    static let redInk = Color.hex(0xc81d50)

    var body: some View {
        Button {
            let liking = !liked
            action()
            guard !reduced else { return }
            rolls += 1
            if liking { pops += 1 }
        } label: {
            HStack(spacing: 4) {
                heart
                count
            }
            .padding(.leading, 8)
            .padding(.trailing, 10)
            .frame(minHeight: 36)
            .background(Capsule().fill(liked ? theme.accentSoft : Color.clear))
            .contentShape(Capsule())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(liked ? "Unlike post" : "Like post")
        .accessibilityValue("\(likes) likes")
        .accessibilityAddTraits(liked ? .isSelected : [])
    }

    private var heart: some View {
        ZStack {
            Circle()
                .strokeBorder(Self.red, lineWidth: 2)
                .frame(width: 36, height: 34)
                .keyframeAnimator(initialValue: 1.0, trigger: pops) { content, progress in
                    content
                        .scaleEffect(CGFloat(0.35 + 1.35 * progress))
                        .opacity(0.75 * (1 - progress))
                } keyframes: { _ in
                    KeyframeTrack {
                        MoveKeyframe(0.0)
                        CubicKeyframe(1.0, duration: 0.46)
                    }
                }
                .allowsHitTesting(false)
            ZStack {
                PostHeartShape().fill(liked ? Self.red : Color.clear)
                PostHeartShape().stroke(liked ? Self.red : theme.accent, lineWidth: 2)
            }
            .frame(width: 24, height: 22)
            .animation(reduced ? nil : .easeInOut(duration: 0.16), value: liked)
            .keyframeAnimator(initialValue: 1.0, trigger: pops) { content, scale in
                content.scaleEffect(CGFloat(scale))
            } keyframes: { _ in
                KeyframeTrack {
                    CubicKeyframe(1.3, duration: 0.168)
                    CubicKeyframe(0.94, duration: 0.134)
                    CubicKeyframe(1.0, duration: 0.118)
                }
            }
        }
        .frame(width: 24, height: 22)
    }

    private var count: some View {
        let direction: CGFloat = liked ? 7 : -7
        return Text("\(likes)")
            .font(.lexend(12.8, .semibold))
            .foregroundStyle(liked ? Self.redInk : theme.muted)
            .monospacedDigit()
            .keyframeAnimator(initialValue: 1.0, trigger: rolls) { content, progress in
                content
                    .offset(y: direction * CGFloat(1 - progress))
                    .opacity(progress)
            } keyframes: { _ in
                KeyframeTrack {
                    MoveKeyframe(0.0)
                    CubicKeyframe(1.0, duration: 0.22)
                }
            }
    }
}

// MARK: Comments

/// "Comments · N", each comment, and the add-comment row.
struct PostComments: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let post: Post
    @State private var reply = ""
    @FocusState private var focused: Bool

    private var canPost: Bool { !reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Comments · \(post.comments.count)")
                .font(.lexend(14.4, .bold))
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            ForEach(post.comments) { comment in
                VStack(alignment: .leading, spacing: 3) {
                    Text(comment.author).font(.lexend(13.6, .bold))
                    Text(comment.text).font(.lexend(13.6))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .foregroundStyle(theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if post.comments.isEmpty {
                Text("Start the conversation.")
                    .font(.lexend(13.6))
                    .foregroundStyle(theme.muted)
                    .padding(.vertical, 2.04) // web p: 21.08pt line (1.55)
            }
            HStack(spacing: 8) {
                TextField("", text: $reply, prompt: Text("Add a comment…").foregroundStyle(theme.muted))
                    .font(.lexend(16))
                    .foregroundStyle(theme.ink)
                    .focused($focused)
                    .submitLabel(.send)
                    .onSubmit(send)
                    .padding(.horizontal, 12)
                    .frame(height: 46)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.page))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                    .accessibilityLabel("Add a comment")
                    .accessibilityIdentifier("comment-input-\(post.id)")
                    .onChange(of: reply) { _, value in
                        if value.count > 1000 { reply = String(value.prefix(1000)) }
                    }
                Button(action: send) {
                    Text("Post")
                        .font(.lexend(14.4, .medium))
                        .foregroundStyle(canPost ? theme.inverse : theme.disabledInk)
                        .padding(.horizontal, 14)
                        .frame(height: 46)
                        .background(Capsule().fill(canPost ? theme.accent : theme.surfaceSoft))
                }
                .buttonStyle(.pressable)
                .disabled(!canPost)
                .accessibilityLabel("Post comment")
                .accessibilityIdentifier("comment-send-\(post.id)")
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surface)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Comments")
    }

    private func send() {
        guard canPost else { return }
        model.addPostComment(post.id, text: reply)
        reply = ""
    }
}

// MARK: Shapes

/// The web's 24×22 heart path (PostCard.tsx `.heart`).
struct PostHeartShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 24, sy = rect.height / 22
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy) }
        var path = Path()
        path.move(to: p(12, 20.3))
        path.addLine(to: p(10.6, 19))
        path.addCurve(to: p(2, 7.5), control1: p(5.4, 14.4), control2: p(2, 11.3))
        path.addCurve(to: p(7.5, 2), control1: p(2, 4.46), control2: p(4.46, 2))
        path.addCurve(to: p(12, 4.1), control1: p(9.2, 2), control2: p(10.9, 2.8))
        path.addCurve(to: p(16.5, 2), control1: p(13.1, 2.8), control2: p(14.8, 2))
        path.addCurve(to: p(22, 7.5), control1: p(19.54, 2), control2: p(22, 4.46))
        path.addCurve(to: p(13.4, 19), control1: p(22, 11.3), control2: p(18.6, 14.4))
        path.addLine(to: p(12, 20.3))
        path.closeSubpath()
        return path
    }
}

/// The 10×12 place pin with a round hole (fill with eoFill).
struct PostLocationPinShape: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 10, sy = rect.height / 12
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * sx, y: rect.minY + y * sy) }
        var path = Path()
        path.move(to: p(0, 5))
        path.addCurve(to: p(5, 0), control1: p(0, 2.24), control2: p(2.24, 0))
        path.addCurve(to: p(10, 5), control1: p(7.76, 0), control2: p(10, 2.24))
        path.addCurve(to: p(5, 12), control1: p(10, 8.6), control2: p(5, 12))
        path.addCurve(to: p(0, 5), control1: p(5, 12), control2: p(0, 8.6))
        path.closeSubpath()
        path.addEllipse(in: CGRect(origin: p(3, 3), size: CGSize(width: 4 * sx, height: 4 * sy)))
        return path
    }
}

/// White play disc over a video poster.
struct PostPlaySymbol: View {
    var size: CGFloat
    var body: some View {
        Text("▶")
            .font(.system(size: size * 0.43))
            .foregroundStyle(Color.hex(0x333333))
            .frame(width: size, height: size)
            .background(Circle().fill(Color.white.opacity(0.87)))
            .accessibilityHidden(true)
    }
}
