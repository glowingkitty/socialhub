// Square image and video tiles shared by the Posts section and profile Posts tab.
// Badges in the top-right corner (AI label icon-only, then the play badge and the photo count;
// MediaBadges.swift). Web counterparts: frontend/src/lib/components/PostGrid.tsx, PostGrid.css,
// frontend/src/lib/components/MediaBadges.tsx, frontend/src/lib/post-ai.ts.
import SwiftUI
import SocialHubKit

func postsViewTransition(reduced: Bool) -> AnyTransition {
    reduced ? .opacity : .opacity.combined(with: .scale(scale: 0.985))
}

/// The same nearby and date headings frame both the list and the grid.
struct PostsGroupContent: View {
    /// The group's key: its icon in the refined design.
    var key = ""
    let heading: ListHeading?
    let posts: [Post]
    let first: Bool
    var gridColumns: Int? = nil
    let gallery: [Post]
    var destination: OwnPostDestination? = nil
    var latestID: String? = nil
    /// The main feed: VoiceOver moves to the first post "Show more posts" revealed.
    var revealFocus: AccessibilityFocusState<String?>.Binding? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let heading { PostGroupHeading(key: key, heading: heading, first: first) }
            if let gridColumns {
                PostsMediaGrid(posts: posts, columns: gridColumns, gallery: gallery, latestID: latestID, revealFocus: revealFocus)
            } else {
                PostFeed(posts: posts, gallery: gallery, destination: destination, revealFocus: revealFocus)
            }
        }
        .accessibilityElement(children: .contain)
    }
}

/// A group's heading in a list or grid of posts: today two lines, refined with the group's icon.
struct PostGroupHeading: View {
    @Environment(\.shellMetrics) private var metrics
    let key: String
    let heading: ListHeading
    let first: Bool

    var body: some View {
        if RefinedDesign.isOn {
            RefinedSectionHeader(icon: RefinedIcons.groupIcon(key: key), title: heading.title, kicker: heading.kicker)
                .padding(.top, metrics.contentWidth >= 700 ? 28 : 24)
                .padding(.bottom, 14)
        } else {
            GroupHeadingView(heading: heading)
                .padding(.top, first ? (metrics.wide ? 30 : 22) : (metrics.wide ? 46 : 34))
                .padding(.bottom, metrics.wide ? 24 : 18)
        }
    }
}

struct PostsMediaGrid: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.searchHighlight) private var query
    @Environment(\.reducedMotion) private var reduced
    let posts: [Post]
    let columns: Int
    let gallery: [Post]
    var latestID: String? = nil
    var revealFocus: AccessibilityFocusState<String?>.Binding? = nil
    @Environment(\.prefetchPostsAfter) private var prefetch
    @Environment(\.postViewerLanding) private var viewerLanding
    @State private var selection: Post?
    @State private var pendingDetail: String?
    /// How the viewer was left, applied once it is gone (the grid lands on the post last viewed).
    @State private var viewerExit: PostViewerExit?

    private static var gap: CGFloat { RefinedDesign.isOn ? 10 : CollectionLayout.gap }

    private static func tracks(_ count: Int) -> [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: gap, alignment: .top), count: count)
    }

    /// Two beside each other on the phone, three on wider columns (refined: from iPad on).
    static func columns(for width: CGFloat) -> Int {
        RefinedDesign.isOn ? (width >= 576 ? 3 : 2) : CollectionLayout.columns(for: width)
    }

    static func hasMedia(_ post: Post) -> Bool {
        post.attachments?.isEmpty == false || post.image != nil || post.video != nil || post.pendingMediaCount > 0
    }

    var body: some View {
        LazyVGrid(columns: Self.tracks(columns), spacing: Self.gap) {
            ForEach(posts.filter { $0.id == latestID || Self.hasMedia($0) }) { post in
                PostGridTile(post: post, selected: selection?.id == post.id, latest: post.id == latestID) {
                    if Self.hasMedia(post) { present(post) }
                    else { animate(reduced, Motion.page(reduced:)) { model.push(.post(post.id)) } }
                }
                    .modifier(OwnPostHighlight(active: model.publishedPostID == post.id, radius: RefinedDesign.isOn ? 22 : 12))
                    .modifier(RevealFocus(focus: revealFocus, id: post.id))
                    .onAppear { prefetch(post.id) }
                    .id(post.id)
            }
        }
        .postViewerPresentation(item: $selection, onDismiss: openDetail) { post in
            let index = gallery.firstIndex { $0.id == post.id }
            PostMediaViewer(posts: index == nil ? [post] : gallery, initialIndex: index ?? 0,
                            close: { present(nil) }, onPost: { id in
                                pendingDetail = id
                                present(nil)
                            },
                            closesPastEnd: viewerLanding != nil && index != nil,
                            onExit: { viewerExit = $0 })
                .environment(model)
                .environment(\.theme, theme)
                .environment(\.searchHighlight, query)
                .environment(\.reducedMotion, reduced)
        }
    }

    private func present(_ post: Post?) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { selection = post }
    }

    private func openDetail() {
        if let exit = viewerExit {
            viewerExit = nil
            viewerLanding?(exit)
        }
        guard let id = pendingDetail else { return }
        pendingDetail = nil
        animate(reduced, Motion.page(reduced:)) { model.push(.post(id)) }
    }
}

private struct PostGridTile: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @State private var hovered = false
    let post: Post
    let selected: Bool
    let latest: Bool
    let action: () -> Void

    var body: some View {
        let first = post.attachments?.first
        let isVideo = first?.isVideo == true || post.video != nil
        let count = post.attachments?.count ?? 0
        let ai = PostAI.hasAi(post)
        let badges = MediaBadgeKind.column(ai: ai, isVideo: isVideo,
                                           duration: first?.shownDuration.map(PostMediaPreparation.durationLabel),
                                           count: count, tile: true)
        Button(action: action) {
            GeometryReader { proxy in
                Group {
                    if post.pendingMediaCount > 0, model.liveMediaUnavailable.contains(post.id) {
                        // Could not be loaded (web `.post-grid-unavailable`); the post opens to Try again.
                        Rectangle().fill(theme.surfaceStrong)
                            .overlay {
                                Text(L10n.Posts.mediaUnavailableShort)
                                    .font(.lexend(12))
                                    .foregroundStyle(theme.muted)
                                    .multilineTextAlignment(.center)
                                    .padding(8)
                            }
                    } else if post.pendingMediaCount > 0 {
                        // Still decrypting (web `.post-grid-pending`): the square stays.
                        Rectangle().fill(theme.surfaceStrong)
                    } else if let first {
                        LocalPostImage(attachment: first, part: .thumb)
                            .checkingSensitive(from: post.authorId)
                    } else if PostsMediaGrid.hasMedia(post) {
                        WebPhoto(path: post.image ?? "media:post/\(post.id)", placeholderKey: "post/\(post.id)", shape: .square) // i18n-ignore: path
                    } else {
                        Text(post.text)
                            .font(.lexend(13))
                            .foregroundStyle(theme.ink)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .padding(.horizontal, RefinedDesign.isOn ? 14 : 12)
                            .padding(.top, RefinedDesign.isOn ? 38 : 34)
                            .padding(.bottom, RefinedDesign.isOn ? 14 : 12)
                            .background(theme.surfaceSoft)
                    }
                }
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
                    .brightness(hovered ? 0.07 : 0)
                    .overlay(alignment: .topLeading) {
                        if latest {
                            Text(L10n.Posts.yourLatestPost)
                                .font(.lexend(11))
                                .foregroundStyle(theme.ink)
                                .lineLimit(1)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(theme.surface, in: Capsule())
                                .padding(6)
                                // Beside the badge column (web `.beside-badges`).
                                .frame(maxWidth: badges.isEmpty ? nil : max(0, proxy.size.width - 44), alignment: .leading)
                        } else if GuestPreviewLabel.enabled, model.fixtures.posts.contains(where: { $0.id == post.id }) {
                            GuestPreviewLabel(overlay: true).padding(8)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        MediaBadgeColumn(badges: badges, compact: true)
                    }
            }
            .aspectRatio(1, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: RefinedDesign.isOn ? 22 : 12))
        }
        .buttonStyle(.pressable)
        .onPinchOpen {
            if PostsMediaGrid.hasMedia(post) { action() }
        }
        .onHover { hovered = $0 }
        .animation(reduced ? nil : CollectionLayout.hover, value: hovered)
        .focusEffectDisabled(selected)
        .accessibilityLabel(tileLabel(isVideo: isVideo, ai: ai))
        .accessibilityValue(tileValue(first))
        .accessibilityHint(latest ? L10n.Posts.yourLatestPost : "")
        .accessibilityIdentifier("post-tile-\(post.id)")
    }

    // Split out: one long expression made Xcode 26.6 time out type-checking `body`.
    private func tileLabel(isVideo: Bool, ai: Bool) -> String {
        let open: String = isVideo ? L10n.Posts.a11yOpenVideoPost
            : (PostsMediaGrid.hasMedia(post) ? L10n.Posts.a11yOpenPhotoPost : L10n.Posts.a11yOpenTextPost)
        let label: String = post.text.isEmpty ? open : L10n.Posts.a11yTileText(label: open, text: post.text)
        return ai ? L10n.Posts.a11yTileAi(label: label) : label
    }
    private func tileValue(_ first: PostAttachment?) -> String {
        if let duration = first?.shownDuration { return PostMediaPreparation.durationLabel(duration) }
        let count: Int = post.attachments?.count ?? 0
        return count > 1 ? L10n.Posts.photoCount(count: count) : ""
    }
}

/// VoiceOver focus for the first post that "Show more posts" revealed (web: focus moves to it).
struct RevealFocus: ViewModifier {
    let focus: AccessibilityFocusState<String?>.Binding?
    let id: String

    func body(content: Content) -> some View {
        if let focus {
            content.accessibilityFocused(focus, equals: id)
        } else {
            content
        }
    }
}

private struct PrefetchPostsAfterKey: EnvironmentKey {
    static let defaultValue: @MainActor (String) -> Void = { _ in }
}

extension EnvironmentValues {
    /// A card or tile appeared: fetch the images of the next few posts ahead (web `prefetchImages`).
    var prefetchPostsAfter: @MainActor (String) -> Void {
        get { self[PrefetchPostsAfterKey.self] }
        set { self[PrefetchPostsAfterKey.self] = newValue }
    }
}
