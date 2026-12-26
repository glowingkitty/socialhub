// A post card: author row (photo, the name the post's audience sees, time, place; on your own
// posts the audience and share-link icons beside it, each its own tap target), text, photo or video
// (opens the fullscreen viewer), AI note, and the footer with like (pop + ring burst, rolling
// count), a comments summary and an inline share panel; the "· edited" mark beside the time and
// the "Paid partnership" label under the author row; on your own posts the statement of reasons of
// a removal (StatementOfReasons.swift) and "Is this a paid partnership or ad?" while a post waits
// for that answer. Comments have an options menu (Report / Delete), "Checking…" for your own
// public comments and plain-text links from people who haven't met the author. The "Post options"
// button, its menu and dialogs and the moderation note of own posts are in PostActions.swift. Both panels expand below the row.  `PostFeed` stacks cards with the web spacing.
// Profile pages reuse both.
//
// Web counterparts: frontend/src/lib/components/PostCard.tsx, PostCard.css (.author: plain, no surface or shadow; .post-options,
// .post-status), frontend/src/lib/components/MediaBadges.tsx, frontend/src/lib/post-ai.ts,
// frontend/src/lib/components/PostComments.tsx, PostComments.css,
// frontend/src/lib/pages/PostsPage.css (.post-feed gap), frontend/src/lib/post-location.ts,
// frontend/src/lib/post-place.ts (the place opens the map of the card's list: PostCard
// `data-post-action="location"`, `PostListScopeContext`), frontend/src/lib/display-name.ts
// (postAuthorName), frontend/src/lib/components/AudienceIcon.tsx (`.post-own-icons`)
import SwiftUI
import SocialHubKit

/// Cards in a vertical stack: 21pt apart (26pt on wide layouts).
struct PostFeed: View {
    @Environment(\.shellMetrics) private var metrics
    @Environment(AppModel.self) private var model
    let posts: [Post]
    var gallery: [Post]? = nil
    var destination: OwnPostDestination? = nil
    var revealFocus: AccessibilityFocusState<String?>.Binding? = nil
    @Environment(\.prefetchPostsAfter) private var prefetch

    var body: some View {
        let media = gallery ?? posts.filter(PostsMediaGrid.hasMedia)
        let spacing: CGFloat = PostFeedGap.value(wide: metrics.wide)
        if destination == nil {
            LazyVStack(spacing: spacing) { cards(media) }
        } else {
            VStack(spacing: spacing) { cards(media) }
        }
    }

    private func cards(_ media: [Post]) -> some View {
        ForEach(posts) { post in
            PostFeedCard(post: post, gallery: media, destination: destination, revealFocus: revealFocus)
        }
    }
}

/// The space between two cards of a list (web `.post-feed` gap; refined the same everywhere).
enum PostFeedGap {
    static func value(wide: Bool) -> CGFloat { RefinedDesign.isOn ? 14 : wide ? 26 : 21 }
}

/// One card of a post list with its highlight, VoiceOver landing, image prefetch and scroll id:
/// a row of `PostFeed` and of the main feed's single lazy stack (PostsScreen `feedRow`).
struct PostFeedCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.prefetchPostsAfter) private var prefetch
    let post: Post
    let gallery: [Post]
    var destination: OwnPostDestination? = nil
    var revealFocus: AccessibilityFocusState<String?>.Binding? = nil

    var body: some View {
        let active = destination?.id == post.id
        PostCard(post: post, gallery: gallery, startsWithComments: active && destination?.comments == true)
            .modifier(OwnPostHighlight(active: active || model.publishedPostID == post.id))
            .modifier(RevealFocus(focus: revealFocus, id: post.id))
            .onAppear { prefetch(post.id) }
            .id(post.id)
    }
}

struct OwnPostHighlight: ViewModifier {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let active: Bool
    var radius: CGFloat = RefinedDesign.isOn ? CGFloat(RefinedTokens.radius) : 23
    /// How long the ring stays (2.4 s; a post opened by share link 2.6 s, web `HIGHLIGHT_MS`).
    var seconds: Double = 2.4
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
                try? await Task.sleep(for: .seconds(seconds))
                if !Task.isCancelled { highlighted = false }
            }
    }
}

private struct CenterPostPanelKey: EnvironmentKey {
    static let defaultValue: (String) -> Void = { _ in }
}

/// The list hosting the full-screen viewer (web PostsOverview: the feed and the profile Posts
/// tab): past the last post the viewer closes onto what follows, and closing lands on the post
/// last viewed. Nil elsewhere (post detail, dialogs): the viewer just closes.
private struct PostViewerLandingKey: EnvironmentKey {
    static let defaultValue: ((PostViewerExit) -> Void)? = nil
}

/// A dialog or sheet holding the card (the map's "posts here" dialog): it closes before the
/// author's profile opens (web ProfilePosts / PostsPage pin sheet `onAuthor`), also from the
/// card's full-screen viewer. Nil in lists and pages.
private struct ClosePostContainerKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

/// The list a card is in (web `PostListScopeContext`): its place opens that list's map.
private struct PostListScopeKey: EnvironmentKey {
    static let defaultValue: PostListScope = .feed
}

extension EnvironmentValues {
    var centerPostPanel: (String) -> Void {
        get { self[CenterPostPanelKey.self] }
        set { self[CenterPostPanelKey.self] = newValue }
    }

    var postListScope: PostListScope {
        get { self[PostListScopeKey.self] }
        set { self[PostListScopeKey.self] = newValue }
    }

    var closePostContainer: (() -> Void)? {
        get { self[ClosePostContainerKey.self] }
        set { self[ClosePostContainerKey.self] = newValue }
    }

    var postViewerLanding: ((PostViewerExit) -> Void)? {
        get { self[PostViewerLandingKey.self] }
        set { self[PostViewerLandingKey.self] = newValue }
    }
}

struct PostCard: View {
    @Environment(\.centerPostPanel) private var centerPanel
    @Environment(\.openURL) private var openURL
    @Environment(\.postListScope) private var listScope
    @Environment(\.postViewerLanding) private var viewerLanding
    @Environment(\.closePostContainer) private var closeContainer
    @Environment(\.searchHighlight) private var query
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.shellMetrics) private var metrics
    let post: Post
    var gallery: [Post] = []
    var startsWithComments = false
    /// Opened by share link (SharedVisitPost.swift, pinned on the author's profile): shown
    /// plainly, without audience, likes, comments, share or options (web PostCard `sharedLink`).
    var sharedAuthor: SharedPostAuthor? = nil
    /// The profile the shared post's author row opens ("me" or the author's id; empty when the
    /// link named no author). Web SharedVisitPost `openPanel({ kind: "profile", id: authorId })`.
    var sharedAuthorId: String? = nil

    private enum Panel: Equatable { case comments, share }
    @State private var panel: Panel?
    @State private var visiblePanel: Panel?
    @State private var expanded = false
    @Environment(\.postViewportHeight) private var viewportHeight
    @State private var cardHeight: CGFloat = 0
    @State private var mediaHeight: CGFloat = 0

    private var mediaHeightLimit: CGFloat {
        max(48, viewportHeight - (cardHeight > 0 ? max(0, cardHeight - mediaHeight) : 220))
    }

    @State private var fullscreen = false
    @State private var clipPlaying = false
    @State private var openingAttachment = 0
    /// How the viewer was left, applied once it is gone (the list lands on the post last viewed).
    @State private var viewerExit: PostViewerExit?
    @State private var transitionTask: Task<Void, Never>?

    init(post: Post, gallery: [Post] = [], startsWithComments: Bool = false, sharedAuthor: SharedPostAuthor? = nil,
         sharedAuthorId: String? = nil) {
        self.post = post
        self.gallery = gallery
        self.startsWithComments = startsWithComments
        self.sharedAuthor = sharedAuthor
        self.sharedAuthorId = sharedAuthorId
    }

    private var shared: Bool { sharedAuthor != nil }
    /// The live post (likes and comments change while the card is on screen).
    private var current: Post { shared ? post : model.postById(post.id) ?? post }
    private var author: Person? { shared ? nil : model.person(current.authorId) }
    /// The name the post's audience sees (web `postAuthorName`): met and close-friends posts the
    /// private name, public posts the username; a shared link shows the username it came with.
    private var authorName: String {
        if let sharedAuthor { return sharedAuthor.name }
        guard let author else { return "" }
        return DisplayName.postAuthor(author, post: current, own: model.isOwnPost(current))
    }
    /// Your own post: the audience (and link) icons beside the name (web PostCard `own`).
    private var ownIcons: Bool { PostOwnIcons.shows(own: model.isOwnPost(current), sharedLink: shared) }
    private var hasMedia: Bool { PostsMediaGrid.hasMedia(current) }
    /// Whose profile the name and avatar open (owner, 30 Nov 2026: always the author's, in every
    /// list, dialog, viewer and on shared-link posts); empty only for a link without an author.
    private func authorTarget(_ item: Post) -> String { shared ? (sharedAuthorId ?? "") : item.authorId }

    /// The name or avatar: a dialog holding the card closes first, then the profile opens.
    private func openAuthor(_ item: Post) {
        let id = authorTarget(item)
        guard !id.isEmpty else { return }
        closeContainer?()
        model.openPostAuthor(id)
    }

    var body: some View {
        let item = current
        VStack(alignment: .leading, spacing: 0) {
            TimelineView(.periodic(from: .now, by: 60)) { _ in
                if RefinedDesign.isOn {
                    refinedHeader(item, time: PostTime.label(item, now: Date()))
                } else {
                    header(item, time: PostTime.label(item, now: Date()))
                }
            }
            if item.paidPartnership == true {
                // Under the name, past the avatar (web `.post-paid-label`).
                Text(PaidPartnershipCopy.label)
                    .font(.lexend(13, .semibold))
                    .foregroundStyle(theme.muted)
                    .padding(.leading, RefinedDesign.isOn ? 74 : (metrics.wide ? 15 : 9) + 57)
                    .padding(.top, 2)
                    .accessibilityIdentifier("post-paid-\(item.id)")
            }
            if !shared, GuestPreviewLabel.enabled, model.fixtures.posts.contains(where: { $0.id == item.id }) {
                GuestPreviewLabel()
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
            }
            if !shared, model.isOwnPost(item) { ownStatus(item) }
            let gatherings = SharedPostLink.gatheringReferences(in: item.text)
            let reference = SharedPostLink.reference(in: gatherings.text)
            if let clip = item.audioClip {
                PostAudioPlayer(clip: clip, postID: item.id, autoplay: !shared, covered: fullscreen) { clipPlaying = $0 }
            }
            VStack(alignment: .leading, spacing: 3) {
                let text = reference?.text ?? gatherings.text
                if !text.isEmpty {
                    PostTextBlock(id: item.id, text: SearchHighlight.text(text, query: query, theme: theme))
                }
                if let url = reference?.url {
                    Button(L10n.Posts.openOriginal) { model.openPostURL(url) }
                        .buttonStyle(.pressableFlat)
                        .foregroundStyle(theme.accent)
                }
            }
            .font(RefinedDesign.isOn ? RefinedText.body : .lexend(DesignTokens.fontBody, .medium))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(textInsets(item))
            Group {
                if item.pendingMediaCount > 0, model.liveMediaUnavailable.contains(item.id) { unavailableMedia(item.id) }
                else if item.pendingMediaCount > 0 { pendingMedia }
                else if let attachments = item.attachments, attachments.count > 1 { mediaGrid(item, attachments) }
                else if hasMedia { media(item) }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { mediaHeight = $0 }
            if let poll = item.poll, item.status == nil {
                PostPollView(definition: poll, canVote: !model.guest.active && !shared && !PublicPreviewAPI.isPublicAuthor(item.authorId),
                             load: { try await model.pollResults(for: item) },
                             vote: { try await model.vote(in: item, answers: $0) })
                    .id(item.id)
            }
            if PostAI.hasAi(item) { aiNote(item) }
            if !shared || item.audience == "public" {
                ForEach(model.state.projects.filter { project in
                    ChatMentions.namesProject(project.title, in: gatherings.text) &&
                        !gatherings.links.contains { SharedPostLink.gathering(from: $0)?.id == project.id }
                }) { project in
                    MentionCard(mention: ChatMentions.mention(project)) { _ in model.show(.project(project.id)) }
                        .padding(.horizontal, 12).padding(.bottom, 6)
                }
            }
            ForEach(gatherings.links, id: \.self) { url in
                if let target = SharedPostLink.gathering(from: url) {
                    if let mention = model.gatheringMention(kind: target.kind, id: target.id), !shared || item.audience == "public" {
                        MentionCard(mention: mention) { _ in model.openPostURL(url) }
                            .padding(.horizontal, 12).padding(.bottom, 6)
                    } else {
                        ItemButton(title: target.kind == "space" ? L10n.Posts.openCommunityReference : target.kind == "event" ? L10n.Posts.openEventReference : L10n.Posts.openProjectReference, identifier: "post-reference-\(target.id)") {
                            model.openPostURL(url)
                        }
                    }
                }
            }
            if shared {
                Color.clear.frame(height: 6)
            } else {
                if RefinedDesign.isOn { refinedFooter(item) } else { footer(item) }
            }
            if let visiblePanel {
                Group {
                    switch visiblePanel {
                    case .comments: PostComments(post: item, close: { if panel == .comments { toggle(.comments) } })
                    case .share: PostShare(post: item, close: { if panel == .share { toggle(.share) } })
                    }
                }
                .frame(height: expanded ? nil : 0, alignment: .top)
                .clipped()
                .accessibilityHidden(panel == nil)
                .id(panelID)
            }
        }
        .padding(RefinedDesign.isOn ? 0 : 1) // inside the 1pt border, like the web's border box
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
            if visiblePanel == nil { cardHeight = height }
        }
        .modifier(PostCardSurface())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("post-\(item.id)")
        .onAppear {
            if startsWithComments && visiblePanel == nil {
                panel = .comments
                visiblePanel = .comments
                expanded = true
            }
        }
        .postViewerPresentation(isPresented: $fullscreen, onDismiss: {
            guard let exit = viewerExit else { return }
            viewerExit = nil
            viewerLanding?(exit)
        }) {
            let index = gallery.firstIndex { $0.id == item.id }
            PostMediaViewer(posts: index == nil ? [item] : gallery, initialIndex: index ?? 0,
                            close: { presentMedia(false) },
                            openingAttachment: openingAttachment,
                            closesPastEnd: viewerLanding != nil && index != nil,
                            onExit: { viewerExit = $0 })
                .environment(model)
                .environment(\.theme, theme)
                .environment(\.searchHighlight, query)
                .environment(\.reducedMotion, reduced)
                .environment(\.closePostContainer, closeContainer)
        }
    }

    // MARK: Refined design

    /// Room around the text. Refined: the same everywhere, less below a text without media.
    private func textInsets(_ item: Post) -> EdgeInsets {
        if RefinedDesign.isOn {
            return EdgeInsets(top: 12, leading: 16, bottom: hasMedia ? 12 : 6, trailing: 16)
        }
        let onOwnProfile = listScope.profileID != nil && model.isOwnPost(item)
        let top: CGFloat = onOwnProfile ? 3 : (hasMedia ? (metrics.wide ? 16 : 7) : 17)
        let bottom: CGFloat = hasMedia ? (metrics.wide ? 18 : 14) : 13
        return EdgeInsets(top: top, leading: 19, bottom: bottom, trailing: 19)
    }

    /// Pictures fill their frame; on wide windows a tall one, whose frame gives up height, stays whole.
    private func mediaMode(portrait: Bool) -> ContentMode {
        RefinedDesign.isOn && !(portrait && metrics.wide) ? .fill : .fit
    }

    private func refinedHeader(_ item: Post, time: String) -> some View {
        let link = ownIcons && PostOwnIcons.showsLink(audience: item.audience, sharedByLink: item.sharedByLink)
        return RefinedPostHead(
            post: item, name: authorName, time: time, label: headerLabel(item, time: time), shared: shared, showsLink: link,
            openAuthor: authorTarget(item).isEmpty ? nil : { openAuthor(item) },
            openShare: { if panel != .share { toggle(.share) } },
            openPlace: { openLocation($0, of: item) }
        ) { authorPicture }
        .padding(EdgeInsets(top: 12, leading: 14, bottom: 0, trailing: showsOptions(item) ? 56 : 14))
        .overlay(alignment: .topTrailing) {
            if showsOptions(item) {
                PostOptionsButton(post: item).padding(.top, 14).padding(.trailing, 8)
            }
        }
    }

    @ViewBuilder private var authorPicture: some View {
        if let sharedAuthor {
            Avatar(path: sharedAuthor.avatar, size: 48, id: sharedAuthor.avatarId, name: sharedAuthor.name)
        } else {
            Avatar(path: author?.avatar, size: 48, id: author?.id, name: author?.name)
        }
    }

    private func refinedFooter(_ item: Post) -> some View {
        RefinedPostFooter(
            post: item, commentLabel: commentLabel(item), commentsOpen: panel == .comments, shareOpen: panel == .share,
            showsShare: model.showsShareAction(item) && !model.isFiller(post: item),
            like: {
                if !item.liked { Haptics.like() }
                model.togglePostLike(item.id)
            },
            comments: { toggle(.comments) }, share: { toggle(.share) })
    }

    // MARK: Header

    private func header(_ item: Post, time: String) -> some View {
        // Name row (web `.post-head-row`): the author (opens the profile) and, for the author
        // only, the audience and link icons, never part of the name's tap area.
        HStack(spacing: 6) {
            Button {
                openAuthor(item)
            } label: {
                HStack(spacing: 10) {
                    if let sharedAuthor {
                        Avatar(path: sharedAuthor.avatar, size: 47, id: sharedAuthor.avatarId, name: sharedAuthor.name)
                    } else {
                        Avatar(path: author?.avatar, size: 47, id: author?.id, name: author?.name)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(SearchHighlight.text(authorName, query: query, theme: theme))
                            .font(.lexend(16, .bold))
                            .foregroundStyle(theme.ink)
                        metaLine(item, time: time)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PlainAuthorRowStyle())
            .layoutPriority(1)
            .disabled(authorTarget(item).isEmpty)
            .accessibilityLabel(headerLabel(item, time: time))
            .accessibilityHint(authorTarget(item).isEmpty ? "" : L10n.Posts.a11yOpensAuthorProfile)
            .accessibilityIdentifier("post-author-\(item.id)")
            Spacer(minLength: 0)
            if ownIcons {
                PostOwnIconButtons(post: item, openShare: { if panel != .share { toggle(.share) } })
            } else if !shared {
                PostAudienceDetailsButton(post: item)
            }
        }
        .padding(.top, metrics.wide ? 14 : 10)
        .padding(.leading, metrics.wide ? 15 : 9)
        .padding(.trailing, showsOptions(item) ? 56 : 9)
        .overlay(alignment: .bottomLeading) {
            // The place inside the author button opens the map by touch or pointer; this is the
            // same for VoiceOver and keyboards (web `.post-location-button`, visually hidden).
            if let location = item.location, !shared {
                Button { openLocation(location, of: item) } label: {
                    Text(PostPlaces.showOnMapLabel(location)).font(.lexend(12)).fixedSize()
                }
                .buttonStyle(.pressableFlat)
                .frame(width: 1, height: 1)
                .clipped()
                .accessibilityLabel(PostPlaces.showOnMapLabel(location))
                .accessibilityIdentifier("post-location-\(item.id)")
            }
        }
        .overlay(alignment: .topTrailing) {
            if showsOptions(item) {
                PostOptionsButton(post: item).padding(.top, 12).padding(.trailing, 12)
            }
        }
    }

    /// Delete your own post or report someone else's (web `canManage`).
    private func showsOptions(_ item: Post) -> Bool {
        if shared { return item.editedAt != nil && item.previousVersions?.isEmpty == false }
        if PublicPreviewAPI.isPublicAuthor(item.authorId) { return item.editedAt != nil }
        return model.canManagePost(item)
    }

    /// The author, time and place; who can see it is only on the author's own icons (web, 29 Nov 2026).
    private func headerLabel(_ item: Post, time: String) -> String {
        var parts = [authorName, time]
        if let location = item.location { parts.append(L10n.Posts.a11ySharedFrom(place: PostLocations.text(location))) }
        return parts.joined(separator: ", ")
    }

    /// "2 min ago  📍 xHain Hack & Makespace": the place wraps to its own line when it does not
    /// fit (inline-flex on the web).
    @ViewBuilder
    private func metaLine(_ item: Post, time: String) -> some View {
        if let location = item.location {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    timeLabel(item, time: time)
                    place(location, of: item).padding(.leading, 6)
                }
                VStack(alignment: .leading, spacing: 0) {
                    timeLabel(item, time: time)
                    place(location, of: item).padding(.leading, 6)
                }
            }
        } else {
            timeLabel(item, time: time)
        }
    }

    private func timeLabel(_ item: Post, time: String) -> some View {
        HStack(spacing: 0) {
            Text(time).accessibilityIdentifier("post-time-\(item.id)")
            if let edited = item.editedAt {
                // "· edited", the edit time as its tooltip (web `.post-edited` title).
                Text(" \(EditedMark.text)")
                    .help(EditedMark.title(edited))
                    .accessibilityLabel(L10n.Posts.a11yEdited)
                    .accessibilityValue(EditedMark.title(edited))
                    .accessibilityIdentifier("post-edited-\(item.id)")
            }
        }
        .font(.lexend(14))
        .foregroundStyle(theme.ink)
        .lineLimit(1)
    }

    /// The place, underlined: a tap opens the Posts map centred there (web `.post-location`
    /// `data-post-action="location"`); the link viewer only shows it.
    private func place(_ location: PostLocation, of item: Post) -> some View {
        let text = PostLocations.text(location)
        return HStack(spacing: 3) {
            PostLocationPinShape()
                .fill(theme.ink, style: FillStyle(eoFill: true))
                .frame(width: 10, height: 12)
            Text(SearchHighlight.text(text, query: query, theme: theme))
                .font(.lexend(14))
                .foregroundStyle(theme.ink)
                .underline(!shared, color: theme.ink.opacity(0.35))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .contentShape(Rectangle())
        .highPriorityGesture(TapGesture().onEnded { openLocation(location, of: item) }, including: shared ? .subviews : .all)
        .help(shared ? L10n.Posts.sharedFrom(place: text) : L10n.Posts.showOnMap(place: text))
    }

    private func openLocation(_ location: PostLocation, of item: Post) {
        model.showPostOnMap(item, scope: listScope)
    }

    // MARK: Own post status

    /// Your own post that isn't published: "Is this a paid partnership or ad?" while it waits for
    /// that answer, the statement of reasons of a removal or hold (with Appeal; a hidden post is
    /// marked "Hidden: this post was reported and breaks the community guidelines: <category>",
    /// web PostCard `post-hidden-notice`), else the note. No strike information (it is private).
    @ViewBuilder
    private func ownStatus(_ item: Post) -> some View {
        let status = PostStatus.unpublished(item.status)
        if status == .awaitingPaidAnswer {
            PaidQuestionCard(postId: item.id)
        } else if let statement = item.statement, status == .restricted || status == .removed || status == .held {
            VStack(alignment: .leading, spacing: 6) {
                // Only the author sees this; it never says who reported it (owner decision, 30 Nov 2026).
                if status == .restricted || status == .removed {
                    Text(ModerationCopy.hiddenHeading(removed: status == .removed, category: statement.category))
                        .font(.lexend(14, .bold))
                        .foregroundStyle(theme.accent)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("post-hidden-notice-\(item.id)")
                }
                StatementOfReasonsView(statement: statement, noun: .post, appeal: item.appeal?.status, appealDecidedAt: item.appeal?.decidedAt,
                                       onAppeal: { try await model.appealPost(item.id) }, identifier: "post-statement-\(item.id)")
            }
                .padding(.vertical, 10).padding(.horizontal, 12)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.accentSoft))
                .padding(.horizontal, 12)
                .padding(.top, 12)
        } else if let note = PostStatusNote.make(item, own: true) {
            PostStatusNoteView(note: note, postId: item.id)
        }
    }

    // MARK: Media

    private func mediaGrid(_ item: Post, _ attachments: [PostAttachment]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible())], spacing: 6) {
            ForEach(attachments.indices, id: \.self) { index in
                let attachment = attachments[index]
                Button {
                    if !shared { presentMedia(true, attachment: index) }
                } label: {
                    Color.clear.aspectRatio(1, contentMode: .fit)
                        .overlay {
                            LocalPostImage(attachment: attachment, part: .feed, contentMode: .fill)
                                .checkingSensitive(from: item.authorId)
                            if attachment.isVideo { PostPlaySymbol(size: 36) }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.pressableFlat)
                .accessibilityLabel(attachment.isVideo
                    ? L10n.Chats.tileOpenVideo(position: L10nFormat.number(index + 1), total: L10nFormat.number(attachments.count))
                    : L10n.Chats.tileOpenPhoto(position: L10nFormat.number(index + 1), total: L10nFormat.number(attachments.count)))
                .accessibilityIdentifier("post-media-\(item.id)-\(index)")
            }
        }
    }

    private func media(_ item: Post) -> some View {
        let local = item.attachments?.first
        let isVideo = local?.isVideo == true || item.video != nil
        let portrait = item.mediaLayout == "portrait"
        let fixtureRatio: CGFloat = metrics.wide ? (portrait ? 700.0 / 766.0 : 700.0 / 437.0) : (portrait ? 362.0 / 580.0 : 1.6)
        let ratio = local.map { CGFloat($0.width) / max(1, CGFloat($0.height)) } ?? fixtureRatio
        let ai = PostAI.hasAi(item)
        return Button {
            if !shared { presentMedia(true) }
        } label: {
            Color.clear
                .aspectRatio(ratio, contentMode: .fit)
                .frame(maxHeight: mediaHeightLimit)
                .frame(maxWidth: .infinity)
                .overlay {
                    if let local {
                        // Cards show the feed size over the thumb (web PostCard).
                        LocalPostImage(attachment: local, part: .feed, contentMode: mediaMode(portrait: portrait || ratio < 1))
                            .checkingSensitive(from: item.authorId)
                    } else {
                        WebPhoto(path: item.image ?? item.video, contentMode: mediaMode(portrait: portrait),
                                 placeholderKey: "post/\(item.id)", shape: portrait ? .portrait : .landscape) // i18n-ignore: id
                    }
                }
                .background(theme.surfaceStrong)
                .clipped()
                .overlay {
                    if isVideo {
                        PostPlaySymbol(size: 60)
                        FeedVideoView(post: item, attachment: local, enabled: !fullscreen, voicePlaying: clipPlaying)
                    }
                }
                .overlay(alignment: .topTrailing) {
                    MediaBadgeColumn(badges: MediaBadgeKind.column(
                        ai: ai, isVideo: isVideo, duration: local?.shownDuration.map(PostMediaPreparation.durationLabel),
                        count: item.attachments?.count ?? 0, tile: false))
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .onPinchOpen { if !shared { presentMedia(true) } }
        .accessibilityLabel(isVideo ? (ai ? L10n.Posts.a11yOpenVideoFullscreenAi : L10n.Posts.a11yOpenVideoFullscreen) : (ai ? L10n.Posts.a11yOpenPhotoFullscreenAi : L10n.Posts.a11yOpenPhotoFullscreen))
        .accessibilityValue(item.imageAlt ?? (isVideo ? L10n.Posts.altVideo : L10n.Posts.altPhoto))
        .focusEffectDisabled(fullscreen)
        .accessibilityIdentifier("post-media-\(item.id)")
    }

    private func presentMedia(_ shown: Bool, attachment: Int = 0) {
        if shown { openingAttachment = attachment }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { fullscreen = shown }
    }

    /// A live post whose thumbs are still decrypting: the media box keeps its place (web
    /// `.post-media-pending`), at the layout's ratio, so the card doesn't grow when they land.
    private var pendingMedia: some View {
        let ratio: CGFloat = metrics.wide ? 700.0 / 437.0 : 1.6
        return Color.clear
            .aspectRatio(ratio, contentMode: .fit)
            .frame(maxHeight: mediaHeightLimit)
            .frame(maxWidth: .infinity)
            .background(theme.surfaceStrong)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(L10n.Posts.a11yLoadingMedia)
            .accessibilityAddTraits(.isImage)
            .accessibilityIdentifier("post-media-pending-\(post.id)")
    }

    /// Media that could not be loaded after its retries (web `.post-media-unavailable`): said
    /// plainly, with Try again, never a silent placeholder (Marco, 12 Dec 2026).
    private func unavailableMedia(_ id: String) -> some View {
        let ratio: CGFloat = metrics.wide ? 700.0 / 437.0 : 1.6
        return Color.clear
            .aspectRatio(ratio, contentMode: .fit)
            .frame(maxHeight: mediaHeightLimit)
            .frame(maxWidth: .infinity)
            .background(theme.surfaceStrong)
            .overlay {
                VStack(spacing: 10) {
                    Text(L10n.Posts.mediaUnavailable)
                        .font(.lexend(15))
                        .foregroundStyle(theme.muted)
                        .multilineTextAlignment(.center)
                    Button {
                        Haptics.tap()
                        model.retryLiveMedia(id)
                    } label: {
                        Text(L10n.Common.retry)
                            .font(.lexend(15, .semibold))
                            .foregroundStyle(theme.ink)
                            .padding(.horizontal, 18)
                            .frame(minHeight: 40)
                            .background(Capsule().fill(theme.surface))
                    }
                    .buttonStyle(.pressable)
                    .accessibilityIdentifier("post-media-retry-\(id)")
                }
                .padding(16)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L10n.Posts.mediaUnavailable)
            .accessibilityIdentifier("post-media-unavailable-\(id)")
    }

    /// "Image is AI generated", "Item 1 of 3 is AI generated", … (web `aiDisclosure`).
    private func aiNote(_ item: Post) -> some View {
        let total = item.attachments?.count ?? (item.image != nil || item.video != nil ? 1 : 0)
        let video = item.attachments?.first?.isVideo == true || item.video != nil
        return HStack(spacing: 6) {
            IconView(.ai, size: 19).foregroundStyle(theme.muted)
            Text(PostAI.disclosure(item, total: total, video: video))
                .font(.lexend(14))
                .foregroundStyle(theme.muted)
            Text("?")
                .font(.lexend(11.2))
                .foregroundStyle(theme.ink)
                .frame(width: 16, height: 16)
                .background(Circle().fill(theme.surfaceStrong))
                .accessibilityLabel(PostAI.hint)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 6)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("post-ai-note-\(item.id)")
    }

    // MARK: Footer

    private var panelID: String { "post-panel-\(post.id)" } // i18n-ignore: id

    private func footer(_ item: Post) -> some View {
        HStack(spacing: 4) {
            PostLikeButton(liked: item.liked, likes: item.likes) {
                if !item.liked { Haptics.like() }
                model.togglePostLike(item.id)
            }
            .accessibilityIdentifier("like-\(item.id)")
            .frame(minWidth: 58, alignment: .leading)
            Button { toggle(.comments) } label: {
                HStack(spacing: 5) {
                    IconView(.comment, size: 16)
                    Text(commentLabel(item)).multilineTextAlignment(.center)
                }
                .font(.lexend(14))
                .foregroundStyle(theme.muted)
                .frame(maxWidth: .infinity, minHeight: 36)
                .background(panel == .comments ? theme.accentSoft : .clear, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(commentLabel(item))
            .accessibilityValue(panel == .comments ? L10n.Posts.a11yExpanded : L10n.Posts.a11yCollapsed)
            .accessibilityIdentifier("comments-\(item.id)")
            // Demo filler: no share links (web PostCard `shareable`).
            if model.showsShareAction(item) && !model.isFiller(post: item) { shareButton(item) }
        }
        .padding(.horizontal, 13)
        .padding(.top, metrics.wide ? 8 : 3)
        .padding(.bottom, metrics.wide ? 10 : 6)
        .frame(minHeight: 44)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("post-actions-\(item.id)")
    }

    private func shareButton(_ item: Post) -> some View {
        Button { toggle(.share) } label: {
            HStack(spacing: 4) {
                IconView(.share, size: 18)
                Text(L10n.Posts.share).font(.lexend(13))
            }
            .foregroundStyle(theme.muted)
            .padding(.horizontal, 5)
            .frame(minWidth: 58, minHeight: 36)
            .background(panel == .share ? theme.accentSoft : .clear, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(L10n.Posts.share)
        .accessibilityValue(panel == .share ? L10n.Posts.a11yExpanded : L10n.Posts.a11yCollapsed)
        .accessibilityIdentifier("share-\(item.id)")
    }

    private func commentLabel(_ item: Post) -> String {
        guard !item.comments.isEmpty else { return L10n.Posts.comment }
        var seen: Set<String> = []
        let names = item.comments.map(\.author).filter { seen.insert($0).inserted }
        var labels = Array(names.prefix(2))
        if names.count > 2 { labels.append(L10n.Posts.moreNames(count: names.count - 2)) }
        return L10n.Posts.commentSummary(count: String(item.comments.count), names: L10nFormat.list(labels))
    }

    private func toggle(_ next: Panel) {
        transitionTask?.cancel()
        let animation: Animation? = reduced ? nil : .timingCurve(0.65, 0, 0.35, 1, duration: 0.3)
        if panel == next {
            panel = nil
            withAnimation(animation) { expanded = false }
            transitionTask = Task { @MainActor in
                if !reduced { try? await Task.sleep(for: .milliseconds(300)) }
                guard !Task.isCancelled else { return }
                visiblePanel = nil
            }
        } else {
            panel = next
            visiblePanel = next
            transitionTask = Task { @MainActor in
                await Task.yield()
                guard !Task.isCancelled else { return }
                withAnimation(animation) { expanded = true }
                if !reduced { try? await Task.sleep(for: .milliseconds(300)) }
                guard !Task.isCancelled else { return }
                centerPanel(panelID)
            }
        }
    }
}

// MARK: Own icons

/// The author's own icons beside the name (web PostCard `.post-own-icons`): the audience (globe,
/// people or star; opens "Who can see this post?") and, while a share link is active on a met or
/// close-friends post, the link (opens the share panel with Stop sharing). 36pt round buttons,
/// muted, the star in the accent colour.
struct PostOwnIconButtons: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let post: Post
    let openShare: () -> Void

    var body: some View {
        let kind = AudienceKind(audience: post.audience) ?? .met
        HStack(spacing: 2) {
            PostAudienceDetailsButton(post: post)
            if PostOwnIcons.showsLink(audience: post.audience, sharedByLink: post.sharedByLink) {
                Button(action: openShare) {
                    PostLinkIconView()
                        .foregroundStyle(theme.muted)
                        .frame(width: 36, height: 36)
                        .contentShape(Circle())
                }
                .buttonStyle(.pressable)
                .help(PostOwnIcons.linkHint)
                .accessibilityLabel(PostOwnIcons.linkLabel)
                .accessibilityIdentifier("post-link-icon-\(post.id)")
            }
        }
        .fixedSize()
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
    var fullscreen = false
    let action: () -> Void

    @State private var pops = 0
    @State private var unlikes = 0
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
            else { unlikes += 1 }
        } label: {
            if refined && fullscreen { roundLook } else { flatLook }
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(liked ? L10n.Posts.a11yUnlike : L10n.Posts.a11yLike)
        .accessibilityValue(L10n.Posts.a11yLikes(count: likes))
        .accessibilityAddTraits(liked ? .isSelected : [])
    }

    /// Refined, on a picture: the number under the heart.
    private var roundLook: some View {
        VStack(spacing: 1) {
            heart
            count
        }
        .frame(width: 56, height: 56)
        .background(RefinedViewerColors.round, in: Circle())
        .contentShape(Circle())
    }

    private var flatLook: some View {
        HStack(spacing: refined ? 7 : 4) {
            heart
            if !refined || likes > 0 { count }
        }
        .padding(.leading, fullscreen ? 0 : refined ? 12 : 8)
        .padding(.trailing, fullscreen ? 0 : refined ? 12 : 10)
        .frame(width: fullscreen ? CGFloat(PostViewerLayout.actionWidth) : nil)
        .frame(minWidth: refined ? 48 : nil, minHeight: fullscreen ? CGFloat(PostViewerLayout.actionHeight) : refined ? 48 : 36)
        .background(RoundedRectangle(cornerRadius: fullscreen ? 14 : 18).fill(plate))
        .contentShape(Rectangle())
    }

    private var refined: Bool { RefinedDesign.isOn }
    private var ink: Color { fullscreen ? .white : theme.ink }
    private var plate: Color {
        if refined { return .clear }
        return liked ? theme.accentSoft : fullscreen ? theme.surface : .clear
    }
    private var countFont: Font {
        if refined { return fullscreen ? .lexendFixed(12, .semibold) : RefinedText.choiceOn }
        return .lexend(fullscreen ? 11.2 : 12.8, .semibold)
    }
    private var burst: Color { refined ? theme.accent : Self.red }

    private var heart: some View {
        ZStack {
            if fullscreen {
                ForEach(0..<2, id: \.self) { wave in
                    PostHeartShape().stroke(burst, lineWidth: 1.4)
                        .frame(width: 24, height: 22)
                        .keyframeAnimator(initialValue: 1.0, trigger: pops) { content, progress in
                            content.scaleEffect(CGFloat(0.8 + progress * 1.8))
                                .opacity(progress < 0 ? 0 : 0.7 * (1 - progress))
                        } keyframes: { _ in
                            KeyframeTrack {
                                MoveKeyframe(-1.0)
                                LinearKeyframe(-1.0, duration: 0.06 + Double(wave) * 0.14)
                                MoveKeyframe(0.0)
                                CubicKeyframe(1.0, duration: 0.72)
                            }
                        }
                        .allowsHitTesting(false)
                }
            }
            Circle()
                .strokeBorder(burst, lineWidth: 2)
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
            Group {
                if refined {
                    RefinedIcon(.heart, size: 23, filled: liked).foregroundStyle(liked ? theme.accent : ink)
                } else {
                    ZStack {
                        PostHeartShape().fill(liked ? Self.red : Color.clear)
                        PostHeartShape().stroke(liked ? Self.red : theme.accent, lineWidth: 2)
                    }
                }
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
            .keyframeAnimator(initialValue: 1.0, trigger: unlikes) { content, scale in
                content.scaleEffect(CGFloat(scale))
            } keyframes: { _ in
                KeyframeTrack {
                    CubicKeyframe(0.8, duration: 0.135)
                    CubicKeyframe(1.0, duration: 0.165)
                }
            }
        }
        .frame(width: 24, height: 22)
    }

    private var count: some View {
        let direction: CGFloat = liked ? 7 : -7
        return Text("\(likes)")
            .font(countFont)
            .foregroundStyle(refined ? (fullscreen && liked ? theme.accent : ink) : liked ? Self.redInk : fullscreen ? theme.accent : theme.muted)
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

// MARK: Paid partnership question

/// "Is this a paid partnership or ad?" on your own post while it waits for that answer (the check
/// found it looks like paid promotion; a nudge, never a block). Web PostCard `.post-paid-question`.
struct PaidQuestionCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let postId: String
    @State private var answering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(question)
                .font(.lexend(13.6))
                .foregroundStyle(theme.ink)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                ChatDialogButton(title: PaidPartnershipCopy.yes, identifier: "post-paid-yes-\(postId)") { answer(true) }
                    .disabled(answering)
                ChatDialogButton(title: PaidPartnershipCopy.no, identifier: "post-paid-no-\(postId)") { answer(false) }
                    .disabled(answering)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 10).padding(.horizontal, 12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.accentSoft))
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(PaidPartnershipCopy.question)
        .accessibilityIdentifier("post-paid-question-\(postId)")
    }

    private var question: AttributedString {
        var bold = AttributedString(PaidPartnershipCopy.question)
        bold.font = Font.lexend(13.6, .bold)
        return bold + AttributedString(" \(PaidPartnershipCopy.cardNote)")
    }

    private func answer(_ paid: Bool) {
        guard !answering else { return }
        answering = true
        Task { @MainActor in
            await model.answerPaidQuestion(postId, paid: paid)
            answering = false
        }
    }
}

// MARK: Comments

/// "Comments · N", each comment with its options (Report / Delete), your own comments while they
/// are checked or after the check stopped them, and the add-comment row. Live posts read their
/// replies from the core (`post_replies`) and reply through it; a guest's public posts read the
/// server's public replies; the demo checks public comments on this device (web PostComments.tsx).
/// Blocked people's comments are left out; links from people who haven't met the post's author
/// are plain text.
struct PostComments: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let post: Post
    /// Refined design: the round close button beside the heading.
    var close: (() -> Void)? = nil
    /// Refined design, in the full-screen viewer: the list scrolls between heading and field.
    var scrolls = false
    /// The viewer's sheet has little room: a lower emoji panel.
    var lowEmoji = false
    @State private var reply = ""
    @State private var sending = false
    /// Replies read from the server (live or public posts); nil while loading.
    @State private var loaded: [Comment]?
    @State private var loadFailed = false
    /// Your comments that aren't in the list (yet): being checked, held or stopped.
    @State private var local: [LocalComment] = []
    @FocusState private var focused: Bool

    private var canPost: Bool { !sending && !reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    /// Your own post that isn't public yet: comments are closed, with the reason (web `closed`).
    private var closed: String? { CommentsClosed.copy(status: post.status, own: post.authorId == model.state.me.id) }
    /// No account: the fixture guest preview, or live without signing in (web `guestAccount`).
    private var isGuest: Bool { GuestPreviewLabel.fixtureGuest || (model.guest.isLive && model.guest.active) }
    private var isPublicPreviewPost: Bool { PublicPreviewAPI.isPublicAuthor(post.authorId) }
    private var isLivePost: Bool { model.livePostsActive && post.live == true }
    /// Report and Delete are offered (not for guests, sample or filler posts; web `canMenu`).
    private var canMenu: Bool { !isGuest && !model.isFiller(post: post) && model.canManagePost(post) }
    /// nil while a public post's replies load (web `publicReplies`).
    private var comments: [Comment]? {
        let all: [Comment]?
        if isPublicPreviewPost { all = loaded } else if isLivePost { all = loaded ?? post.comments } else { all = post.comments }
        return all.map(model.shownComments)
    }

    var body: some View {
        Group {
            if RefinedDesign.isOn { refinedLook } else { currentLook }
        }
        .task(id: post.id) { await load() }
    }

    // MARK: Refined design

    private var refinedLook: some View {
        VStack(alignment: .leading, spacing: 18) {
            RefinedCommentsHead(postID: post.id, close: close)
            if scrolls {
                ScrollView { refinedList }.scrollBounceBehavior(.basedOnSize)
            } else {
                refinedList
            }
            refinedEnd
        }
        .padding(EdgeInsets(top: 16, leading: 16, bottom: 24, trailing: 16))
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Posts.a11yComments)
    }

    private var refinedList: some View {
        let comments = self.comments
        return VStack(alignment: .leading, spacing: 18) {
            ForEach(comments ?? []) { comment in refinedRow(comment) }
            ForEach(local) { entry in localRow(entry) }
            if let closed {
                Text(closed).accessibilityIdentifier("comments-closed-\(post.id)")
            } else if comments == nil {
                Text(loadFailed ? L10n.Posts.commentsLoadError : L10n.Posts.commentsLoading)
                    .accessibilityIdentifier("comments-status-\(post.id)")
            } else if comments?.isEmpty == true && local.isEmpty {
                Text(isGuest ? L10n.Posts.commentsEmptyGuest : L10n.Posts.commentsEmpty)
            }
        }
        .font(RefinedCommentText.body)
        .foregroundStyle(theme.muted)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func refinedRow(_ comment: Comment) -> some View {
        let actions = canMenu ? PostMenuItem.items(for: comment, postId: post.id, model: model) : []
        return RefinedCommentRow(comment: comment, text: commentText(comment)) {
            if !actions.isEmpty { CommentOptionsButton(postId: post.id, comment: comment) }
        }
        .tint(theme.accent)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("comment-\(comment.id)")
    }

    @ViewBuilder private var refinedEnd: some View {
        if isGuest {
            RefinedSmallButton(title: L10n.Posts.commentSignup) { model.guest.signupOpen = true }
        } else if model.isFiller(post: post) {
            DummyHint(DemoFiller.Hint.post, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if closed == nil, model.lockdownOn, post.audience == "public" {
            LockdownCommentField(postID: post.id)
        } else if closed == nil {
            RefinedCommentField(postID: post.id, text: $reply, sending: sending, low: lowEmoji, send: send)
        }
    }

    // MARK: Today's look

    private var currentLook: some View {
        let comments = self.comments
        return VStack(alignment: .leading, spacing: 16) {
            Text(comments.map { L10n.Posts.commentsHeadingCount(count: String($0.count)) } ?? L10n.Posts.commentsHeading)
                .font(.lexend(14.4, .bold))
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("comments-heading-\(post.id)")
            if let closed {
                Text(closed)
                    .font(.lexend(13.6))
                    .foregroundStyle(theme.muted)
                    .accessibilityIdentifier("comments-closed-\(post.id)")
            } else if comments == nil {
                Text(loadFailed ? L10n.Posts.commentsLoadError : L10n.Posts.commentsLoading)
                    .font(.lexend(13.6))
                    .foregroundStyle(theme.muted)
                    .accessibilityIdentifier("comments-status-\(post.id)")
            }
            ForEach(comments ?? []) { comment in row(comment) }
            ForEach(local) { entry in localRow(entry) }
            if comments?.isEmpty == true && local.isEmpty && closed == nil {
                Text(isGuest ? L10n.Posts.commentsEmptyGuest : L10n.Posts.commentsEmpty)
                    .font(.lexend(13.6))
                    .foregroundStyle(theme.muted)
                    .padding(.vertical, 2.04) // web p: 21.08pt line (1.55)
            }
            if isGuest {
                Button { model.guest.signupOpen = true } label: {
                    Text(L10n.Posts.commentSignup)
                        .font(.lexend(14))
                        .underline()
                        .foregroundStyle(theme.muted)
                        .frame(minHeight: 44)
                }
                .buttonStyle(.pressable)
            } else if model.isFiller(post: post) {
                // Demo filler: its sample comments only, nothing sent (web PostComments `dummy`).
                DummyHint(DemoFiller.Hint.post, alignment: .leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if closed == nil {
                HStack(spacing: 8) {
                    TextField("", text: $reply, prompt: Text(L10n.Posts.addCommentPlaceholder).foregroundStyle(theme.muted))
                        .font(.lexend(16))
                        .foregroundStyle(theme.ink)
                        .focused($focused)
                        .submitLabel(.send)
                        .onSubmit(send)
                        .padding(.horizontal, 12)
                        .frame(height: 46)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.page))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                        .accessibilityLabel(L10n.Posts.addComment)
                        .accessibilityIdentifier("comment-input-\(post.id)")
                        .onChange(of: reply) { _, value in
                            if value.count > 1000 { reply = String(value.prefix(1000)) }
                        }
                    Button(action: send) {
                        Text(L10n.Posts.commentPost)
                            .font(.lexend(14.4, .medium))
                            .foregroundStyle(canPost ? theme.inverse : theme.disabledInk)
                            .padding(.horizontal, 14)
                            .frame(height: 46)
                            .background(Capsule().fill(canPost ? theme.accent : theme.surfaceSoft))
                    }
                    .buttonStyle(.pressable)
                    .disabled(!canPost)
                    .accessibilityLabel(L10n.Posts.a11yPostComment)
                    .accessibilityIdentifier("comment-send-\(post.id)")
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.surface)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Posts.a11yComments)
    }

    // MARK: Rows

    private func row(_ comment: Comment) -> some View {
        let actions = canMenu ? PostMenuItem.items(for: comment, postId: post.id, model: model) : []
        return HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(comment.author).font(.lexend(13.6, .bold))
                Text(commentText(comment)).font(.lexend(13.6))
                    .fixedSize(horizontal: false, vertical: true)
                    .help(comment.editedAt.map { EditedMark.title($0) } ?? "")
                    .accessibilityHint(comment.editedAt.map { EditedMark.title($0) } ?? "")
                    .accessibilityIdentifier("comment-text-\(comment.id)")
            }
            .foregroundStyle(theme.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            if !actions.isEmpty { CommentOptionsButton(postId: post.id, comment: comment) }
        }
        .tint(theme.accent)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("comment-\(comment.id)")
    }

    /// The text with its links: opening for people who have met the post's author, plain otherwise.
    private func commentText(_ comment: Comment) -> AttributedString {
        let opens = CommentLinks.opens(comment)
        var out = AttributedString()
        for segment in CommentLinks.segments(comment.text) {
            var part = AttributedString(segment.text)
            if segment.isLink && opens, let url = segment.url {
                part.link = url
                part.underlineStyle = Text.LineStyle.single
                part.foregroundColor = theme.accent
            }
            out.append(part)
        }
        if comment.editedAt != nil {
            var mark = AttributedString(" \(EditedMark.text)")
            mark.foregroundColor = theme.muted
            mark.font = RefinedDesign.isOn ? RefinedText.small : Font.lexend(12.8)
            out.append(mark)
        }
        return out
    }

    private func localRow(_ entry: LocalComment) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.comment.author).font(RefinedDesign.isOn ? RefinedText.choiceOn : .lexend(13.6, .bold))
                Text(entry.comment.text).font(RefinedDesign.isOn ? RefinedCommentText.body : .lexend(13.6)).fixedSize(horizontal: false, vertical: true)
                if entry.state != .blocked {
                    Text(entry.state == .pending ? CommentCopy.checking : CommentCopy.held)
                        .font(.lexend(12.8)).foregroundStyle(theme.muted)
                        .accessibilityIdentifier("comment-state-\(entry.state.rawValue)")
                }
            }
            .foregroundStyle(theme.ink)
            .opacity(entry.state == .pending ? 0.7 : 1)
            if entry.state == .blocked {
                VStack(alignment: .leading, spacing: 6) {
                    if let statement = entry.statement {
                        StatementOfReasonsView(statement: statement, noun: .comment, onAppeal: commentAppeal(entry.id),
                                               identifier: "comment-statement")
                    } else {
                        Text(CommentCopy.notPublished).font(.lexend(13.6)).foregroundStyle(theme.ink)
                    }
                    Button {
                        local.removeAll { $0.id == entry.id }
                    } label: {
                        Text(CommentCopy.dismiss).font(.lexend(14)).underline().foregroundStyle(theme.accent)
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.pressableFlat)
                    .accessibilityIdentifier("comment-dismiss")
                }
                .padding(.vertical, 10).padding(.horizontal, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.accentSoft))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.accent, lineWidth: 1))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("comment-local-\(entry.state.rawValue)")
    }

    /// A stopped comment's appeal (not before the server named it).
    private func commentAppeal(_ id: String) -> (() async throws -> Void)? {
        guard !id.hasPrefix("pending-") else { return nil }
        return { try await model.appealPost(id) }
    }

    // MARK: Loading and sending

    private func load() async {
        if isPublicPreviewPost {
            guard isGuest else { return }
            loaded = nil
            loadFailed = false
            do { loaded = try await model.publicReplies(post.id) } catch { if !Task.isCancelled { loadFailed = true } }
        } else if isLivePost, closed == nil, let live = model.guest.live {
            do { loaded = try await live.replies(post.id) } catch { if !Task.isCancelled { model.notify(CoreErrors.message(error)) } }
        }
    }

    private func send() {
        guard canPost, !isGuest, !model.isFiller(post: post) else { return }
        if post.audience == "public", model.refusedInLockdown(.comment, again: { send() }) { return }
        let text = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        sending = true
        // Public posts: the comment appears only after its check; until then it shows "Checking…".
        let pending = LocalComment(comment: Comment(id: "pending-\(UUID().uuidString)", author: model.state.me.name, text: text,
                                                    authorId: model.state.me.id), state: .pending)
        if post.audience == "public" { local.append(pending) }
        let id = post.id, live = isLivePost ? model.guest.live : nil
        Task { @MainActor in
            defer { sending = false }
            do {
                let result = try await model.sendComment(id, text: text)
                reply = ""
                local = LocalComment.settle(local, pendingId: pending.id, result: result)
                if result.status == "published", let live { loaded = try await live.replies(id) }
            } catch {
                local.removeAll { $0.id == pending.id }
                model.notify(CommentCopy.failure(error))
            }
        }
    }
}

/// The round 44pt three-dot button at the end of a comment (web `.comment-options`).
struct CommentOptionsButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let postId: String
    let comment: Comment

    var body: some View {
        let open = model.commentMenu?.comment.id == comment.id
        Button {
            Haptics.tap()
            withAnimation(.easeOut(duration: 0.16)) {
                model.postMenu = nil
                model.commentMenu = open ? nil : CommentMenuTarget(postId: postId, comment: comment)
            }
        } label: {
            Group {
                if RefinedDesign.isOn {
                    RefinedIcon(.ellipsis, size: 18)
                } else {
                    HStack(spacing: 2.3) {
                        ForEach(0..<3, id: \.self) { _ in Circle().frame(width: 3.2, height: 3.2) }
                    }
                    .frame(width: 16, height: 16)
                }
            }
            .foregroundStyle(open ? theme.ink : theme.muted)
            .frame(width: 44, height: 44)
            .background(Circle().fill(open ? theme.surfaceSoft : Color.clear))
            .shadow(color: RefinedDesign.isOn ? .clear : theme.shadow, radius: 4, x: 0, y: 3)
            .contentShape(Circle())
        }
        .buttonStyle(.pressable)
        .padding(.vertical, RefinedDesign.isOn ? -2 : -10)
        .padding(.trailing, RefinedDesign.isOn ? -8 : -10)
        .anchorPreference(key: PostMenuAnchorKey.self, value: .bounds) { open ? $0 : nil }
        .accessibilityLabel(CommentCopy.options(comment.author))
        .accessibilityValue(open ? L10n.Posts.a11yExpanded : L10n.Posts.a11yCollapsed)
        .accessibilityIdentifier("comment-options-\(comment.id)")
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

/// The author row reads as plain text on the post: no surface, no shadow, no press scale and no
/// dimming, also when it can't be tapped (shared-link views, guest previews) (web PostCard.css
/// `.post-card .author`, owner, 30 Nov 2026).
struct PlainAuthorRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(Rectangle())
    }
}
