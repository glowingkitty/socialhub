// Posts puts the latest own post above discovery, in the widening circles by author (one
// section per city, filler last) or by day. The
// shell's filter button opens the Posts filter panel (search, sort, circles, visibility,
// "+ Write a post"); the shell's add button opens the composer. Posts opened from the map
// show in a dialog.
//
// Web counterparts: frontend/src/lib/pages/PostsPage.tsx, PostsPage.css,
// frontend/src/lib/components/PostsOverview.tsx, PostsOverview.css, SectionList.tsx, SectionOverview.tsx,
// frontend/src/lib/components/FilterPanel.tsx, FilterPanel.css, frontend/src/lib/circles.ts,
// frontend/src/lib/circle-order.ts, frontend/src/lib/demo-filler.ts,
// frontend/src/lib/list-groups.ts, frontend/src/lib/windowing.ts (lazy stacks here), AroundYou.tsx,
// frontend/src/lib/post-place.ts (map focus of the feed scope), frontend/src/lib/own-post-route.ts (olderOwnPostsHref),
// frontend/src/lib/ai-filter.ts and AiMediaToggle.tsx (the "Hide AI-generated media" filter)
import SwiftUI
import SocialHubKit

/// What the Posts section shows over everything (composer, or posts opened on the map).
enum PostsModal: Identifiable, Equatable {
    case posts([String])
    var id: String {
        switch self {
        case .posts(let ids): "posts:" + ids.joined(separator: ",")
        }
    }
}

struct PostsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.shellMetrics) private var metrics

    @State private var filter: PostFilter = .all
    @State private var visibility: PostAudienceFilter = .all
    @State private var sort: ListSort = .nearby
    @State private var modal: PostsModal?
    @State private var composeRequest = 0
    @State private var composeTap: PostComposerTap?
    /// Posts shown (no infinite scroll): 10 more after each "Show more posts".
    @State private var pageLimit = PostPaging.pageSize
    @State private var loadingMore = false
    /// The pinned latest own post the AI filter collapsed, opened with "Show post".
    @State private var showPinned: String?
    @AccessibilityFocusState private var revealFocus: String?

    private var mapOn: Bool { model.hasSectionItems(.posts) && model.mapMode.contains(.posts) }
    private var search: Binding<String> {
        Binding(get: { model.searches[.posts] ?? "" }, set: { model.searches[.posts] = $0 })
    }

    var body: some View {
        let visible = model.visiblePosts(filter: filter, audience: visibility)
        let pinned = visible.first { $0.authorId == model.state.me.id }
        // "Hide AI-generated media" (SocialHubKit AiMediaFilter): list, grid and map; the pinned
        // latest own post is collapsed instead (web PostsPage `withoutAiMedia`).
        let ai = AiMediaFilter.split(visible.filter { $0.authorId != model.state.me.id }, hide: model.hideAiMedia)
        let discovery = ai.kept
        let focus = model.postMapFocus?.forScope(.feed)
        ZStack(alignment: .topLeading) {
            ScrollViewReader { reader in
                list(discovery, pinned: pinned, aiHidden: ai.hidden, reader: reader)
                    .environment(\.centerPostPanel, { id in
                        withAnimation(reduced ? nil : .easeInOut(duration: 0.3)) { reader.scrollTo(id, anchor: .center) }
                    })
                    .opacity(mapOn ? 0 : 1)
                    .allowsHitTesting(!mapOn)
                    .accessibilityHidden(mapOn)
                    .onChange(of: composeRequest) { _, _ in reader.scrollTo("discovery-composer", anchor: .top) }
                    // Closing the map clears a tapped place's focus (web PostsOverview `onCollapse`)
                    // and brings the list back with that post in view.
                    .onChange(of: mapOn) { _, on in
                        guard !on, let id = model.clearPostMapFocus(in: .feed) else { return }
                        Task { @MainActor in
                            await Task.yield()
                            reader.scrollTo(id, anchor: .center)
                        }
                    }
            }
            if mapOn {
                // The tapped post always gets its pin, even where this map would not list it
                // (e.g. an older own post: the feed lists only the latest one).
                PostsMap(pins: PostPin.pins(PostMapFocus.mapPosts([pinned].compactMap { $0 } + discovery, focus: focus)) { model.person($0) },
                         center: model.grouper.knownCity(PostCircles.contextCity(model.state.me)),
                         latestID: pinned?.id,
                         focus: focus,
                         open: { ids in present(.posts(ids)) })
                    .transition(postsViewTransition(reduced: reduced))
            }
            if model.overlay == .filter {
                PostsFilterPanel(filter: $filter, visibility: $visibility, sort: $sort, searchText: search,
                                 onClose: { model.overlay = .none },
                                 compose: focusComposer)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomLeading)))
                    .zIndex(5)
            }
        }
        .simultaneousGesture(SpatialTapGesture(coordinateSpace: .global).onEnded {
            composeTap = PostComposerTap(point: $0.location)
        })
        .animation(Motion.small(reduced: reduced), value: mapOn)
        // A place tapped in the map's post dialog: the dialog gives way to the map there.
        .onChange(of: model.postMapFocus?.stamp) { _, stamp in
            if stamp != nil, model.postMapFocus?.scope == .feed, modal != nil { present(nil) }
        }
        .onChange(of: sort) { _, value in model.sorts[.posts] = value }
        .onAppear(perform: takePendingAdd)
        // Signed in on the live core: the account's newest feed page (web `posts.refresh`).
        .task { await model.refreshLivePosts() }
        // Live guests: public posts from the server (web GuestBrowse `/public/preview`).
        .task(id: model.showsPublicPreview) { await model.loadPublicPreview() }
        .task(id: model.guest.active) {
            model.refreshEvents()
            model.refreshSpaces()
        }
        .onChange(of: model.pendingAdd) { _, _ in takePendingAdd() }
        .onChange(of: model.topRoute) { _, route in
            // An author opened from the map dialog: the profile replaces the dialog.
            if route != nil, case .posts? = modal { present(nil) }
        }
        .coverPresentation(item: $modal) { item in
            modalContent(item)
                .environment(model)
                .environment(\.theme, theme)
                .environment(\.reducedMotion, reduced)
                .environment(\.shellMetrics, metrics)
                .font(TextRole.body)
                .foregroundStyle(theme.ink)
                .tint(theme.accent)
        }
    }

    // MARK: List

    /// The feed's groups: in the grid only media posts, with the latest own post first (web
    /// PostsOverview `visibleGroups`); it counts towards the first page.
    private func feedGroups(_ posts: [Post], pinned: Post?, grid: Bool) -> [ListGroup<Post>] {
        // Demo filler after every real group (web PostsPage `fillerGroups`).
        let groups = DemoFiller.trailing(posts, isFiller: { model.isFiller(post: $0) }) { list, _ in
            PostCircles.listGroups(list, sort: sort, me: model.state.me, authorOf: { model.person($0) },
                                   grouper: model.grouper)
        }
        guard grid else { return groups }
        var media = groups.compactMap { group -> ListGroup<Post>? in
            var copy = group
            copy.items = group.items.filter(PostsMediaGrid.hasMedia)
            return copy.items.isEmpty ? nil : copy
        }
        if let pinned {
            if media.isEmpty {
                media = [ListGroup(key: "latest", heading: nil, city: nil, distanceKm: nil, items: [pinned])]
            } else {
                media[0].items.insert(pinned, at: 0)
            }
        }
        return media
    }

    private func list(_ posts: [Post], pinned: Post?, aiHidden: Int, reader: ScrollViewProxy) -> some View {
        let grid = model.postsGrid
        let groups = feedGroups(posts, pinned: pinned, grid: grid)
        let ordered = groups.flatMap(\.items)
        // No infinite scroll: the first `pageLimit` posts, a break after every 10 (web PostsOverview paging).
        let page = PostPaging.page(groups, limit: pageLimit)
        let shownPosts = Array(ordered.prefix(page.shown))
        let hasMore = PostPaging.hasMore(total: ordered.count, shown: page.shown, hasOlder: model.liveHasOlderPosts)
        let gallery = ((grid ? [Post]() : [pinned].compactMap { $0 }) + shownPosts).filter(PostsMediaGrid.hasMedia)
        let inset = metrics.split ? CollectionLayout.splitGutter : CollectionLayout.gutter
        let available = CollectionLayout.width(in: metrics.contentWidth, inset: inset)
        let columns = CollectionLayout.columns(for: available)
        let columnWidth = min(available, grid ? CollectionLayout.maxWidth : CollectionLayout.postsListMaxWidth)
        let more = ShowMorePostsButton(loading: loadingMore) { showMore(grid: grid, shown: page.shown) }
        return SectionScroll(identifier: grid ? "posts-grid" : "posts-list", topGap: 0,
                             collectionMaxWidth: grid ? CollectionLayout.maxWidth : CollectionLayout.postsListMaxWidth) {
            VStack(alignment: .leading, spacing: 12) {
                PostComposer(focusRequest: composeRequest, pageTap: composeTap)
                    .frame(maxWidth: CollectionLayout.postsListMaxWidth)
                    .frame(maxWidth: .infinity)
                    .id("discovery-composer")
                // A share link: "Opening the shared post…", or the note that it no longer works
                // (web PostsOverview `top`, SharedVisitPost `where="feed"`).
                if model.sharedVisit.phase == .loading || model.sharedVisit.phase == .expired {
                    SharedVisitPostView(place: .feed)
                        .frame(maxWidth: CollectionLayout.postsListMaxWidth)
                        .frame(maxWidth: .infinity)
                }
                if !grid, let pinned {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Your latest post").font(.lexend(13)).foregroundStyle(theme.muted).padding(.horizontal, 3)
                        // The AI filter collapses (never hides) it, with "Show post" (web `pinnedCollapsed`).
                        if AiMediaFilter.collapsesPinned(pinned, hide: model.hideAiMedia) && showPinned != pinned.id {
                            LatestOwnCollapsed { showPinned = pinned.id }
                        } else {
                            PostCard(post: pinned, gallery: gallery)
                                .modifier(OwnPostHighlight(active: model.publishedPostID == pinned.id))
                        }
                        if let older = PostCircles.olderOwnPost(in: model.state.posts.filter { !model.isFiller(post: $0) },
                                                                userID: model.state.me.id) {
                            olderOwnLink(older)
                        }
                    }
                    .id(pinned.id)
                    .frame(maxWidth: CollectionLayout.postsListMaxWidth)
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("latest-own-post")
                }
                commentNotice
                if model.showsPublicPreview && !grid { publicPosts }
                if aiHidden > 0 {
                    AiHiddenNote(count: aiHidden)
                        .frame(maxWidth: CollectionLayout.postsListMaxWidth)
                        .frame(maxWidth: .infinity)
                }
                ZStack(alignment: .topLeading) {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        if page.groups.isEmpty {
                            Text(grid ? "No media posts match your search and filters." : "No posts match your search and filters.")
                                .font(.lexend(14))
                                .foregroundStyle(theme.muted)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 22)
                                .accessibilityIdentifier("posts-empty")
                        } else {
                            ForEach(Array(page.groups.enumerated()), id: \.element.group.id) { entry in
                                let paged = entry.element
                                ForEach(PostPaging.chunks(count: paged.group.items.count, start: paged.start), id: \.lowerBound) { range in
                                    let end = paged.start + range.upperBound
                                    // The heading stays with the group's first chunk (the break may fall inside a group).
                                    PostsGroupContent(heading: range.lowerBound == 0 ? paged.group.heading : nil,
                                                      posts: Array(paged.group.items[range]),
                                                      first: entry.offset == 0, gridColumns: grid ? columns : nil, gallery: gallery,
                                                      latestID: grid ? pinned?.id : nil, revealFocus: $revealFocus)
                                    if PostPaging.breakAfter(end: end, shown: page.shown, hasMore: hasMore) {
                                        AroundYouSection(picks: nearbyPicks(block: PostPaging.block(end: end)), width: columnWidth)
                                            .id(Self.breakID(end))
                                        if end >= page.shown { more.id(Self.moreID) }
                                    }
                                }
                            }
                            if hasMore && !PostPaging.endsAtBreak(shown: page.shown) { more.id(Self.moreID) }
                        }
                    }
                    .id(grid)
                    .transition(postsViewTransition(reduced: reduced))
                }
                .frame(maxWidth: .infinity)
                .animation(Motion.small(reduced: reduced), value: grid)
            }
        }
        // The full-screen viewer: past the last post it closes onto the "Around you" break (or
        // "Show more posts") after that batch; closing lands on the post last viewed (web
        // PostsOverview `closeMedia`).
        .environment(\.postViewerLanding, { exit in
            let target = PostViewerFlow.landing(exit, shownIDs: shownPosts.map(\.id), pinnedID: grid ? nil : pinned?.id,
                                                hasMore: hasMore, paged: true)
            land(target, near: exit.last, reader: reader)
        })
        // Fetch the next few images before they scroll in, including the ones behind the button.
        .environment(\.prefetchPostsAfter, { id in
            guard let index = shownPosts.firstIndex(where: { $0.id == id }) else { return }
            model.prefetchPostImages(PostPaging.prefetch(ordered, after: index, shown: page.shown, hasMore: hasMore),
                                     grid: grid)
        })
    }

    static func breakID(_ end: Int) -> String { "posts-break-\(end)" }
    static let moreID = "posts-show-more"

    /// After the viewer closed: the post last viewed in view at once (it may be far from where the
    /// viewer opened), then past the end the break or button after it, eased.
    private func land(_ target: PostViewerLanding, near last: String, reader: ScrollViewProxy) {
        let after: String
        switch target {
        case .stay: return
        case .post(let id):
            reader.scrollTo(id, anchor: .center)
            return
        case .pageBreak(let end): after = Self.breakID(end)
        case .showMore: after = Self.moreID
        }
        reader.scrollTo(last, anchor: .center)
        Task { @MainActor in
            await Task.yield()
            withAnimation(reduced ? nil : Motion.page) { reader.scrollTo(after, anchor: .top) }
        }
    }

    /// "Public posts" from the server for live guests (web PostsPage `guest-public-posts`).
    @ViewBuilder private var publicPosts: some View {
        let cards = model.publicPostCards(filterAll: filter == .all || filter == .discover,
                                          visibilityAllOrPublic: visibility == .all || visibility == .public)
        let gallery = cards.filter(PostsMediaGrid.hasMedia)
        VStack(alignment: .leading, spacing: 12) {
            if model.publicPreviewFailed {
                Text("Public posts couldn’t load.")
                    .font(.lexend(13.6))
                    .foregroundStyle(theme.muted)
                    .accessibilityIdentifier("public-posts-unavailable")
            }
            if !cards.isEmpty {
                Text("Public posts")
                    .font(.lexend(13.6))
                    .foregroundStyle(theme.muted)
                    .accessibilityAddTraits(.isHeader)
                ForEach(cards) { post in
                    PostCard(post: post, gallery: gallery)
                }
            }
        }
        .frame(maxWidth: CollectionLayout.postsListMaxWidth)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Public posts")
        .accessibilityIdentifier("guest-public-posts")
    }

    /// The people, events and spaces of one break (web `aroundYouPicks`).
    private func nearbyPicks(block: Int) -> NearbyPicks {
        NearbyPicks.make(me: model.state.me, people: model.shownPeople, events: model.catalogEvents, spaces: model.catalogSpaces,
                         city: PostCircles.contextCity(model.state.me), block: block, grouper: model.grouper,
                         fixtures: model.fixtures)
    }

    /// "Show more posts": the next 10, after loading older posts from the server when the loaded
    /// ones run out (live mode). VoiceOver moves to the first new post.
    private func showMore(grid: Bool, shown: Int) {
        guard !loadingMore else { return }
        let next = PostPaging.nextLimit(after: max(pageLimit, shown))
        Task { @MainActor in
            let loaded = orderedFeed(grid: grid).count
            if PostPaging.needsOlder(loaded: loaded, next: next, hasOlder: model.liveHasOlderPosts) {
                loadingMore = true
                do { try await model.loadOlderLivePosts() } catch {
                    model.notify(CoreErrors.message(error, fallback: "Couldn’t load more posts."))
                }
                loadingMore = false
            }
            pageLimit = next
            let ordered = orderedFeed(grid: grid)
            guard ordered.indices.contains(shown) else { return }
            let id = ordered[shown].id
            try? await Task.sleep(for: .milliseconds(120))
            revealFocus = id
        }
    }

    private func orderedFeed(grid: Bool) -> [Post] {
        let visible = model.visiblePosts(filter: filter, audience: visibility)
        let pinned = visible.first { $0.authorId == model.state.me.id }
        let discovery = AiMediaFilter.split(visible.filter { $0.authorId != model.state.me.id }, hide: model.hideAiMedia).kept
        return feedGroups(discovery, pinned: pinned, grid: grid).flatMap(\.items)
    }

    /// Under the pinned latest own post: a quiet way to the rest, the own profile's Posts tab at
    /// the post right after the latest one, its comments closed (web PostsOverview `.older-own-posts`).
    private func olderOwnLink(_ older: Post) -> some View {
        Button {
            model.openOwnPost(OwnPostDestination(id: older.id, comments: false))
        } label: {
            Text("Show my older posts")
                .font(.lexend(12.8))
                .foregroundStyle(theme.muted)
                .underline(color: theme.muted.opacity(0.35))
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
        }
        .buttonStyle(.pressableFlat)
        .padding(.top, 3)
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityAddTraits(.isLink)
        .accessibilityIdentifier("older-own-posts")
    }

    private var commentNotice: some View {
        Button {
            model.openOwnPost(.fixtureComment)
        } label: {
            Text("Lena commented on your post")
                .font(.lexend(14))
                .foregroundStyle(theme.accent)
                .underline()
        }
        .buttonStyle(.pressableFlat)
        .accessibilityAddTraits(.isLink)
        .accessibilityIdentifier("post-comment-notice")
        .padding(.horizontal, 12)
        .frame(maxWidth: CollectionLayout.postsListMaxWidth, alignment: .leading)
        .frame(maxWidth: .infinity)
    }

    // MARK: Modals

    @ViewBuilder
    private func modalContent(_ item: PostsModal) -> some View {
        switch item {
        case .posts(let ids):
            PostsMapDialog(ids: ids, close: { present(nil) })
        }
    }

    /// Covers appear without the system slide; the dialog fades itself in.
    private func present(_ next: PostsModal?) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { modal = next }
    }

    private func takePendingAdd() {
        guard model.pendingAdd == .posts else { return }
        model.pendingAdd = nil
        focusComposer()
    }

    private func focusComposer() {
        model.overlay = .none
        model.mapMode.remove(.posts)
        composeRequest += 1
    }
}

/// Tapping a post pin (Posts map and profile maps): on iPhone a bottom sheet, on iPad and Mac the
/// centred card (web PostSheet: bottom sheet below 900 px, centred card above).
struct PostsMapDialog: View {
    @Environment(AppModel.self) private var model
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    let ids: [String]
    let close: () -> Void

    private var compact: Bool {
        #if os(iOS)
        sizeClass == .compact
        #else
        false
        #endif
    }

    var body: some View {
        let posts = ids.compactMap { model.postById($0) }
        let label = posts.count == 1 ? "Post" : "\(posts.count) posts from \(posts.first?.location?.label ?? "here")"
        if compact {
            PostSheet(label: label, closeLabel: "Close post", identifier: "post-dialog", close: close) {
                VStack(spacing: 21) {
                    ForEach(posts) { post in PostCard(post: post) }
                }
                // The name and avatar close the dialog, then open the author's profile (web pin sheet).
                .environment(\.closePostContainer, close)
            }
        } else {
            PostsDialog(label: label, closeLabel: "Close post", identifier: "post-dialog", padding: 18, close: close) {
                VStack(spacing: 21) {
                    ForEach(posts) { post in PostCard(post: post) }
                }
                .environment(\.closePostContainer, close)
                .padding(.top, 36)
            }
        }
    }
}

// MARK: Filter panel

/// The Posts search and filter popover above the filter button: search, sort, circle tabs,
/// visibility, "+ Write a post", reset / show results.
struct PostsFilterPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Binding var filter: PostFilter
    @Binding var visibility: PostAudienceFilter
    @Binding var sort: ListSort
    @Binding var searchText: String
    var bottomInset: CGFloat = BottomNav.height + 12 + 60
    var showsRelationship = true
    let onClose: () -> Void
    var compose: (() -> Void)?
    @State private var openSelect: String?

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottomLeading) {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture(perform: close)
                    .accessibilityHidden(true)
                panel
                    .frame(width: min(360, proxy.size.width - 22))
                    .frame(maxHeight: max(180, min(620, proxy.size.height - bottomInset - 76)), alignment: .bottom)
                    .padding(.leading, 10)
                    .padding(.bottom, bottomInset)
            }
        }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 20) {
            header
            ViewThatFits(in: .vertical) {
                options
                ScrollView { options }
                    .scrollIndicators(.hidden)
            }
            footer
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .shadow(color: theme.ink.opacity(0.2), radius: 24, x: 0, y: 12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Filter posts")
        .accessibilityIdentifier("posts-filter-panel")
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 20) {
            search
            sortOptions
            if showsRelationship { tabs }
            PostSelect(title: "Post visibility", id: "visibility", open: $openSelect, value: visibility.rawValue,
                          options: PostAudienceFilter.allCases.map { ($0.rawValue, $0.label) }) { value in
                visibility = PostAudienceFilter(rawValue: value) ?? .all
            }
            // "Hide AI-generated media" (AiMediaFilterViews.swift): one choice for the feed and
            // every profile's Posts tab.
            AiMediaToggle()
            if let compose {
                Button(action: compose) {
                    Text("+ Write a post")
                        .font(.lexend(11.5, .medium))
                        .foregroundStyle(theme.ink)
                        .padding(.horizontal, 14)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(Capsule().fill(theme.page))
                        .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("filter-compose")
            }
        }
        .padding(3)
    }

    private var header: some View {
        HStack {
            Text("Filter Posts")
                .font(.lexend(17.6, .bold))
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button(action: close) {
                Text("×")
                    .font(.lexend(24))
                    .foregroundStyle(theme.accent)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(theme.surfaceSoft))
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("Close filters")
            .accessibilityIdentifier("close-filters")
        }
    }

    private var search: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Search posts")
                .font(.lexend(13.6, .semibold))
                .foregroundStyle(theme.ink)
            TextField("", text: $searchText, prompt: Text("Search posts…").foregroundStyle(theme.muted))
                .font(.lexend(16))
                .foregroundStyle(theme.ink)
                .autocorrectionDisabled()
                .padding(.horizontal, 12)
                .frame(height: 46)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.page))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                .accessibilityLabel("Search posts")
                .accessibilityIdentifier("search-posts")
        }
    }

    private var sortOptions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Sort").font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
            PostsFlowLayout(spacing: 8) {
                ForEach(Sorts.options(for: .posts), id: \.id) { option in
                    chip(option.label, selected: sort == option.id, identifier: "sort-\(option.id.rawValue)") { sort = option.id }
                }
            }
        }
    }

    private var tabs: some View {
        PostsFlowLayout(spacing: 8) {
            ForEach(PostFilter.allCases, id: \.self) { value in
                chip(value.label, selected: filter == value, identifier: "post-filter-\(value.rawValue)",
                     audience: AudienceKind(postFilter: value)) { filter = value }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Post filters")
    }

    private func chip(_ label: String, selected: Bool, identifier: String, audience: AudienceKind? = nil,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            // "Close friends" / "We’ve met" lead with their audience icon (web PostsPage tabs).
            HStack(spacing: 5) {
                if let audience { AudienceIconView(kind: audience, size: 14) }
                Text(label).font(.lexend(12.8))
            }
                .foregroundStyle(selected ? theme.accent : theme.ink)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(selected ? theme.accentSoft : theme.surfaceSoft))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(selected ? theme.accent : Color.clear, lineWidth: 1))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .audienceGlyphHook(audience)
        .accessibilityIdentifier(identifier)
    }

    private var footer: some View {
        VStack(spacing: 16) {
            Rectangle().fill(theme.line).frame(height: 1)
            HStack(spacing: 10) {
                Button {
                    searchText = ""
                    sort = .nearby
                    filter = .all
                    visibility = .all
                    if model.hideAiMedia { model.setHideAiMedia(false) }
                } label: {
                    Text("Reset filters")
                        .font(.lexend(12.8, .medium))
                        .foregroundStyle(theme.ink)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(theme.page))
                        .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("reset-filters")
                Spacer(minLength: 0)
                Button(action: close) {
                    Text("Show results")
                        .font(.lexend(12.8, .medium))
                        .foregroundStyle(theme.inverse)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(theme.accent))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("show-results")
            }
        }
    }

    private func close() {
        animate(reduced, Motion.small(reduced:), onClose)
    }
}

/// Wrapping row layout for filter chips (flex-wrap on the web).
struct PostsFlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width {
                y += rowHeight + spacing
                x = 0
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                y += rowHeight + spacing
                x = bounds.minX
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
