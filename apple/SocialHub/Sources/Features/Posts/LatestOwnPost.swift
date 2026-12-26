// "Your latest post" above the Posts feed (owner decision, 5 Dec 2026). The heading has the same
// large style as the city heading below it (GroupHeadingView).
// - List: one compact row, only slightly taller than a post's profile circle: the avatar (47 pt,
//   as on post cards), the text cut to two lines with "time · place" in small text, and a square
//   thumbnail when the post has media. Tapping it opens the post right here: media in the
//   full-screen viewer (likes and comments), text-only posts on their own with comments open
//   (PostsScreen `.ownPost`). The feed keeps its scroll position.
// - Grid: one row of the latest own photo and video posts, one per column (SocialHubKit
//   LatestOwnPosts.gridRow), text-only posts skipped. Own posts never appear in the others' grid.
// Web counterparts: frontend/src/lib/components/LatestOwnPost.tsx, LatestOwnPost.css,
// frontend/src/lib/components/PostsOverview.tsx (`ownOpen`, `ownViewed`), SectionList.css (.group-title).
import SwiftUI
import SocialHubKit

/// The heading of both views, styled like the city heading (web `.group-title`).
struct LatestOwnHeading: View {
    @Environment(\.shellMetrics) private var metrics
    /// The list's row: refined, its time stands above the heading.
    var post: Post? = nil

    var body: some View {
        if RefinedDesign.isOn {
            TimelineView(.periodic(from: .now, by: 60)) { _ in
                RefinedSectionHeader(icon: .pencil, title: L10n.Posts.yourLatestPost,
                                     kicker: post.map { PostTime.label($0, now: Date()) })
            }
            .padding(.bottom, 12)
            .accessibilityIdentifier("latest-own-heading")
        } else {
            GroupHeadingView(heading: ListHeading(title: L10n.Posts.latestHeading))
                .padding(.top, 6)
                .padding(.bottom, metrics.wide ? 24 : 18)
                .accessibilityIdentifier("latest-own-heading")
        }
    }
}

struct LatestOwnRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.searchHighlight) private var query
    @Environment(\.reducedMotion) private var reduced
    let post: Post
    let gallery: [Post]
    var covered = false
    let openText: () -> Void
    @State private var viewing: Post?

    /// The avatar on post cards (web `.author .avatar`, 47 px).
    static let avatar: CGFloat = 47

    var body: some View {
        let caption = SharedPostLink.gatheringReferences(in: post.text).text.trimmingCharacters(in: .whitespacesAndNewlines)
        let visibleText = caption.isEmpty ? post.poll?.questions.first?.prompt ?? "" : caption
        let excerpt = {
            var copy = post
            copy.text = visibleText
            return copy
        }()
        let media = LatestOwnPosts.hasMedia(post)
        let author = model.person(post.authorId)
        // Two tap targets side by side, together covering the row (web LatestOwnPost.tsx, owner
        // 6 Dec 2026): the picture opens your profile on its Posts tab, the rest opens the post.
        VStack(alignment: .leading, spacing: 0) {
            // The attached voice clip sits above the text row within the card.
            VStack(alignment: .leading, spacing: 0) {
                if let clip = post.audioClip {
                    PostAudioPlayer(clip: clip, postID: post.id, covered: covered || viewing != nil)
                }
                if RefinedDesign.isOn {
                    refinedRow(visibleText, excerpt: excerpt, media: media)
                } else {
                    currentRow(visibleText, excerpt: excerpt, media: media, author: author)
                }
            }
            .modifier(LatestOwnSurface())
            .modifier(OwnPostHighlight(active: model.publishedPostID == post.id, radius: LatestOwnSurface.radius))
        }
        .accessibilityElement(children: .contain)
        .postViewerPresentation(item: $viewing) { item in
            PostMediaViewer(posts: gallery, initialIndex: gallery.firstIndex(where: { $0.id == item.id }) ?? 0, close: { present(nil) })
                .environment(model)
                .environment(\.theme, theme)
                .environment(\.searchHighlight, query)
                .environment(\.reducedMotion, reduced)
        }
    }

    private func currentRow(_ visibleText: String, excerpt: Post, media: Bool, author: Person?) -> some View {
        HStack(spacing: 0) {
            Button {
                model.openPostAuthor(post.authorId)
            } label: {
                Avatar(path: author?.avatar, size: Self.avatar, id: author?.id, name: author?.name)
                    .padding(.leading, 9)
                    .padding(.vertical, 6)
                    .frame(minWidth: 44, minHeight: 44)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(L10n.Posts.a11yOpenYourProfile)
            .accessibilityHint(L10n.Posts.showsYourPosts)
            .accessibilityIdentifier("latest-own-author")
            Button {
                if media { present(post) } else { openText() }
            } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(visibleText.isEmpty && !media && post.audioClip != nil ? L10n.Composer.postAudio : LatestOwnPosts.rowText(excerpt))
                            .font(.lexend(14, .medium))
                            .lineSpacing(0)
                            .foregroundStyle(theme.ink)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                            .accessibilityIdentifier("latest-own-text")
                        Text(LatestOwnPosts.meta(post, now: Date()))
                            .font(.lexend(11))
                            .foregroundStyle(theme.muted)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .accessibilityIdentifier("latest-own-meta")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if media { thumbnail }
                }
                .padding(.leading, 10)
                .padding(.trailing, 9)
                .padding(.vertical, 6)
                .frame(maxHeight: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(visibleText.isEmpty ? L10n.Posts.a11yOpenLatest : L10n.Posts.a11yOpenLatestText(text: visibleText))
            .accessibilityValue(LatestOwnPosts.meta(post, now: Date()))
            .accessibilityIdentifier("latest-own-row")
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(minHeight: Self.avatar + 14)
    }

    /// Refined: the text and the picture flush at the end, one button that opens the post.
    private func refinedRow(_ text: String, excerpt: Post, media: Bool) -> some View {
        let audioOnly = text.isEmpty && !media && post.audioClip != nil
        return Button {
            if media { present(post) } else { openText() }
        } label: {
            HStack(spacing: 12) {
                Text(audioOnly ? L10n.Composer.postAudio : LatestOwnPosts.rowText(excerpt))
                    .font(.lexend(15, relativeTo: .subheadline))
                    .foregroundStyle(theme.ink)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
                    .accessibilityIdentifier("latest-own-text")
                if media { thumbnail }
            }
            .padding(.leading, 16)
            .padding(.trailing, media ? 0 : 16)
            .frame(minHeight: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(text.isEmpty ? L10n.Posts.a11yOpenLatest : L10n.Posts.a11yOpenLatestText(text: text))
        .accessibilityValue(LatestOwnPosts.meta(post, now: Date()))
        .accessibilityIdentifier("latest-own-row")
    }

    private var thumbnail: some View {
        let first = post.attachments?.first
        let video = first?.isVideo == true || post.video != nil
        return Group {
            if post.pendingMediaCount > 0, model.liveMediaUnavailable.contains(post.id) {
                // Could not be loaded: a clear mark instead of a grey square (web gridImageSrc).
                Rectangle().fill(theme.surfaceStrong)
                    .overlay { Image(systemName: "exclamationmark.triangle").font(.system(size: 14)).foregroundStyle(theme.muted) }
                    .accessibilityLabel(L10n.Posts.mediaUnavailable)
            } else if post.pendingMediaCount > 0 {
                Rectangle().fill(theme.surfaceStrong)
            } else if let first {
                LocalPostImage(attachment: first, part: .thumb)
            } else {
                WebPhoto(path: post.image ?? "media:post/\(post.id)", placeholderKey: "post/\(post.id)", shape: .square) // i18n-ignore: media path
            }
        }
        .frame(width: thumbSize, height: thumbSize)
        .background(theme.surfaceSoft)
        .clipShape(RoundedRectangle(cornerRadius: RefinedDesign.isOn ? 0 : 9, style: .continuous))
        .overlay {
            if video {
                // The web's triangle (M5 2.5v11l8-5.5z in a 16 box), not an SF Symbol.
                LatestOwnPlayShape()
                    .fill(Color.white)
                    .frame(width: 14, height: 14)
                    .padding(3)
                    .background(Circle().fill(Color.black.opacity(0.62)))
                    .accessibilityHidden(true)
            }
        }
        .accessibilityHidden(true)
        .accessibilityIdentifier("latest-own-thumb")
    }

    private var thumbSize: CGFloat { RefinedDesign.isOn ? 64 : Self.avatar }

    private func present(_ next: Post?) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { viewing = next }
    }
}

/// The compact row's own surface.
struct LatestOwnSurface: ViewModifier {
    @Environment(\.theme) private var theme
    static var radius: CGFloat { RefinedDesign.isOn ? 22 : 18 }

    @ViewBuilder func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
        if RefinedDesign.isOn {
            content.background(theme.surface).clipShape(shape)
        } else {
            content
                .background(shape.fill(theme.surface))
                .overlay(shape.strokeBorder(theme.line, lineWidth: 1))
                .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        }
    }
}

/// The grid view's row: the latest own media posts, one per column; the viewer swipes among them only.
struct LatestOwnGrid: View {
    let posts: [Post]
    let columns: Int
    let gallery: [Post]

    var body: some View {
        if !posts.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                LatestOwnHeading()
                PostsMediaGrid(posts: posts, columns: columns, gallery: gallery)
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("latest-own-grid")
        }
    }
}

/// The play triangle of the web's `.latest-own-play` (16-unit viewBox).
struct LatestOwnPlayShape: Shape {
    func path(in rect: CGRect) -> Path {
        let x = rect.width / 16, y = rect.height / 16
        var path = Path()
        path.move(to: CGPoint(x: 5 * x, y: 2.5 * y))
        path.addLine(to: CGPoint(x: 5 * x, y: 13.5 * y))
        path.addLine(to: CGPoint(x: 13 * x, y: 8 * y))
        path.closeSubpath()
        return path
    }
}
