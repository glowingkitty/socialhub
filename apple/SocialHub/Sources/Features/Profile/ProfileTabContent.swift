// What each profile tab shows: Posts (the shared media grid, list or map), About me
// (their text, interests, the city they're from; once you've met the messenger circles, with a
// lock on what only you added, and simple rows for their home address and where you met;
// strangers see their public links; your own About me is edited in place, OwnAboutView.swift),
// We both have met
// ("Familiar faces": real mutual connections only), Events (Upcoming / Past, the past ones also
// from this device's history) and Projects.
//
// A hidden-post notice's link pins that post (yours, hidden after a report) at the top of your own
// Posts tab, marked, with the next step and Appeal, and marks the notice seen.
//
// Web counterparts: frontend/src/lib/pages/ProfilePage.tsx (tab panels), ProfilePosts.tsx (hiddenPost),
// PostsOverview.css (.hidden-post-pin),
// ProfilePage.css, frontend/src/lib/components/ProfileCards.tsx, ProfileCards.css,
// frontend/src/lib/components/PrivateMessengers.tsx, PublicLinks.tsx, frontend/src/lib/mutual.ts,
// ProfileCard.tsx/.css (familiar faces), GatheringCard.tsx, EventsPage.tsx (events, EventTimeSwitch), ProjectCard.tsx/.css
// About me interests: frontend/src/lib/components/InterestChips.tsx (Features/Interests).
import SwiftUI
import MapKit
import SocialHubKit

struct ProfileTabContent: View {
    @Environment(AppModel.self) private var model
    @Environment(\.postListScope) private var listScope
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let person: Person
    let own: Bool
    let tab: ProfileTab
    let wide: Bool
    let views: ProfileViews
    let gridColumns: Int
    let largeEvents: Bool
    let eventColumns: Int
    let mapHeight: CGFloat
    let openMapPosts: ([String]) -> Void
    let setEventsMap: (Bool) -> Void
    @State private var locationFilter: MapLocationFilter?
    /// The Events tab's Upcoming / Past switch.
    @State private var eventTime: EventTimeScope = .upcoming
    let destination: OwnPostDestination?
    let openProject: (String) -> Void
    /// The standing for the pinned hidden post's next step (loaded when one is pinned).
    @State private var hiddenStanding: ModerationStanding?

    var body: some View {
        Group {
            switch tab {
            case .posts: posts
            case .aboutMe: ProfileAboutMe(person: person, own: own)
            case .bothMet: familiar
            case .events: events
            case .projects: projects
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
        // Live: this person's posts page joins the feed's posts (web ProfilePage `authorPosts`).
        .task(id: "\(person.id)-\(model.state.posts.count)") { await model.loadAuthorPosts(person.id) }
    }

    // MARK: Posts

    @ViewBuilder private var posts: some View {
        // A post opened by share link is pinned at the top of its author's tab and not listed
        // again (web ProfilePosts `sharedVisitFor`).
        let pinned = model.sharedVisit.pinned(for: person.id)
        let all = model.sharedVisit.listed(ProfileInfo.posts(of: person, in: model.profilePosts(person.id), own: own), for: person.id)
        // A hidden post opened from its notice is pinned on top and not listed again.
        let hidden = HiddenPostPin.pinned(in: all, target: destination?.id, own: own)
        let items = all.filter { $0.id != hidden?.id }
        let query = views.postsSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        let matching = destination != nil ? items : items.filter {
            (views.postsAudience == .all || $0.audience == views.postsAudience.rawValue)
                && SearchText.matchesPost(query, post: $0, author: person.name)
        }
        // "Hide AI-generated media" (SocialHubKit AiMediaFilter); an own-post link always shows its post.
        let ai = AiMediaFilter.split(matching, hide: model.hideAiMedia && destination == nil)
        let filtered = ai.kept
        let focus = model.postMapFocus?.forScope(listScope)
        let profilePins = (views.postsMap || destination != nil ? [] : filtered.filter { $0.profilePinnedAt != nil })
            .sorted { ($0.profilePinnedAt ?? .distantPast) > ($1.profilePinnedAt ?? .distantPast) }
        let pinnedIDs = Set(profilePins.map(\.id))
        let chronological = filtered.filter { !pinnedIDs.contains($0.id) }
        let visibleItems = views.postsGrid ? chronological.filter(PostsMediaGrid.hasMedia) : chronological
        let groups = views.postsSort == .newest
            ? ListGrouper.groupByNewest(visibleItems, dateOf: { $0.createdAt ?? ListGrouper.postDate($0.time) })
            : ListGrouper.flatList(visibleItems)
        let gallery = groups.flatMap(\.items).filter(PostsMediaGrid.hasMedia)
        VStack(alignment: .leading, spacing: 0) {
        if let hidden {
            hiddenPin(hidden)
        } else if pinned != nil {
            SharedVisitPostView(place: .profile, personId: person.id)
                .padding(.bottom, 12)
        }
        if !profilePins.isEmpty {
            VStack(alignment: .leading, spacing: 20) {
                Text(L10n.Posts.pinnedPosts)
                    .font(.lexend(14, .semibold))
                    .foregroundStyle(theme.muted)
                    .accessibilityAddTraits(.isHeader)
                PostFeed(posts: profilePins)
            }
            .padding(.bottom, 20)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("profile-pinned-posts")
        }
        ZStack(alignment: .topLeading) {
            if hidden != nil && items.isEmpty {
                EmptyView()
            } else if let destination, hidden == nil, !items.contains(where: { $0.id == destination.id }) {
                emptyLine(L10n.Profile.postUnavailable)
            } else if !items.isEmpty && views.postsMap {
                // The tapped post always has its pin, highlighted with its excerpt (web post-place.ts).
                let pins = PostPin.pins(PostMapFocus.mapPosts(filtered, focus: focus)) { _ in person }
                if pins.isEmpty {
                    emptyLine(L10n.Profile.noLocatedPosts)
                        .accessibilityIdentifier("profile-posts-map-empty")
                } else {
                    PostsMap(pins: pins, center: nil, embedded: true, focus: focus, open: openMapPosts)
                        .frame(height: mapHeight)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .accessibilityIdentifier("profile-posts-map")
                        .transition(postsViewTransition(reduced: reduced))
                }
            } else if items.isEmpty {
                if pinned == nil { emptyPosts }
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if ai.hidden > 0 { AiHiddenNote(count: ai.hidden) }
                    if groups.isEmpty {
                        if profilePins.isEmpty {
                            emptyLine(views.postsGrid ? L10n.Profile.noMediaPosts : L10n.Profile.noPostsMatch)
                        }
                    } else {
                        ForEach(Array(groups.enumerated()), id: \.element.id) { entry in
                            PostsGroupContent(heading: entry.element.heading, posts: entry.element.items, first: entry.offset == 0,
                                              gridColumns: views.postsGrid ? gridColumns : nil, gallery: gallery,
                                              destination: hidden == nil ? destination : nil)
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier(views.postsGrid ? "profile-posts-grid" : "profile-posts-list")
                .id(views.postsGrid)
                .transition(postsViewTransition(reduced: reduced))
            }
        }
        .animation(Motion.small(reduced: reduced), value: views.postsMap)
        .animation(Motion.small(reduced: reduced), value: views.postsGrid)
        }
    }

    /// Your hidden post, pinned (web `.hidden-post-pin`): the next step, then the card with its
    /// "Hidden: …" line, the statement of reasons and Appeal. Opening it marks its notices seen.
    private func hiddenPin(_ post: Post) -> some View {
        let next = ModerationCopy.nextStep(hiddenStanding)
        return VStack(alignment: .leading, spacing: 8) {
            if !next.isEmpty {
                Text(next)
                    .font(.lexend(14))
                    .foregroundStyle(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("hidden-post-next-step")
            }
            PostCard(post: post)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(theme.surfaceSoft))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(theme.accent, lineWidth: 1))
        .padding(.bottom, 16)
        .id(post.id)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Profile.a11yHiddenPost)
        .accessibilityIdentifier("hidden-post-\(post.id)")
        .task(id: "\(post.id)|\(destination?.notice ?? "")") {
            let standing = await model.moderationStanding()
            hiddenStanding = standing
            await model.noticesSeen(ModerationCopy.seenIds(standing, notice: destination?.notice, postId: post.id))
        }
    }

    private var emptyPosts: some View {
        ProfilePanel {
            Text(own ? L10n.Profile.postsEmptyOwnTitle : L10n.Profile.postsEmptyTitle(name: ProfileInfo.firstName(person.name)))
                .font(.lexend(20, .bold))
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text(own ? L10n.Profile.postsEmptyOwnBody
                     : L10n.Profile.postsEmptyBody)
                .font(.lexend(16))
                .foregroundStyle(theme.muted)
                .lineSpacing(9)

        }
        .accessibilityIdentifier("profile-posts-empty")
    }

    // MARK: We both have met

    private var familiar: some View {
        let people = model.mutualConnections(of: person)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 14), count: wide ? 3 : 2)
        return VStack(alignment: .leading, spacing: 0) {
            Text(L10n.Profile.familiarFaces)
                .font(.lexend(20, .bold))
                .foregroundStyle(theme.ink)
                .padding(.top, 12).padding(.bottom, 24)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(people) { face in
                    ProfileFaceCard(person: face) {
                        animate(reduced, Motion.page(reduced:)) { model.push(.person(face.id)) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Events and projects

    @ViewBuilder private var events: some View {
        let items = model.profileEvents(of: person, own: own)
        // Upcoming as listed, or past newest first (web EventsPage `profileTime`).
        let split = Joined.split(items)
        let past = eventTime == .past
        let events = Gatherings.filterEvents(past ? split.past : split.upcoming, search: views.eventsSearch, goingOnly: views.eventsGoing,
                                             hostName: { model.person($0)?.name })
        let groups = past ? (events.isEmpty ? [] : [ListGroup(key: "past", items: events)])
            : locationFilter?.eventGroups(events) ?? Gatherings.eventGroups(events, sort: views.eventsSort, grouper: model.grouper, here: model.here,
                                                                           pointOf: { model.point(of: $0) })
        let pastEmpty = own ? L10n.Events.emptyPastOwn : L10n.Events.emptyPast
        let results = GatheringResults(kind: .event, places: model.mapPlaces(events),
                                       groups: makeGatheringGroups(groups, card: { model.gatheringCard($0) }),
                                       emptyText: past && views.eventsSearch.isEmpty && !views.eventsGoing ? pastEmpty
                                           : GatheringEmpty.text(.event, search: views.eventsSearch,
                                                                 filter: views.eventsGoing ? .going : .all, interests: [],
                                                                 nothingText: own ? L10n.Profile.eventsEmptyOwn : L10n.Profile.eventsEmpty),
                                       center: model.hereCenter, large: largeEvents, cardColumns: eventColumns,
                                       onSelect: { id in
                                           animate(reduced, Motion.page(reduced:)) { model.push(.event(id)) }
                                       },
                                       onExpand: {
                                           animate(reduced, Motion.page(reduced:)) { setEventsMap(true) }
                                       }, locationFilter: locationFilter,
                                       onClearLocation: { locationFilter = nil },
                                       onOpenCluster: { filter in
                                           locationFilter = filter
                                           setEventsMap(false)
                                       })
        Group {
            VStack(alignment: .leading, spacing: 0) {
                if !items.isEmpty {
                    EventTimeSwitch(value: $eventTime)
                        .padding(.bottom, 16)
                        .onChange(of: eventTime) { _, _ in locationFilter = nil }
                }
                if !items.isEmpty && views.eventsMap {
                    results.fullMap
                        .frame(height: mapHeight)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .accessibilityIdentifier("profile-events-map")
                } else {
                    results.list(embedded: true, showMap: !items.isEmpty && locationFilter == nil)
                        .accessibilityElement(children: .contain)
                        .accessibilityIdentifier("profile-events-list")
                }
            }
        }
        .transition(postsViewTransition(reduced: reduced))
        .animation(Motion.page(reduced: reduced), value: views.eventsMap)
        .task(id: own && model.guest.isLive) {
            model.refreshEvents()
        }
    }

    /// Live accounts: this person's projects as this account may see them (end-to-end encrypted
    /// ones are opened by the core); the demo keeps its sample projects and the ones made here.
    @ViewBuilder private var projects: some View {
        let personKey = own ? "me" : person.id
        let items = model.guest.isLive && !DemoFiller.isDemoFiller(person)
            ? (model.liveItems != nil ? model.projects(of: personKey) : [])
            : (own ? model.projects(of: "me") : []) + ProfileInfo.projects(of: person.id, in: model.state.projects).filter { $0.own != true }
        VStack(spacing: 18) {
            // As many side by side as the width allows, like event cards (CollectionLayoutRule).
            LazyVGrid(columns: CollectionLayout.tracks(eventColumns), alignment: .leading, spacing: CollectionLayout.gap) {
                ForEach(items) { project in
                    ProfileProjectCard(project: project) { openProject(project.id) }
                }
            }
            if items.isEmpty {
                emptyLine(own ? L10n.Profile.projectsEmptyOwn : L10n.Profile.projectsEmpty)
                    .accessibilityIdentifier("profile-projects-empty")
            }
        }
        .onAppear { model.loadProjects(of: personKey) }
    }

    private func emptyLine(_ text: String) -> some View {
        Text(text)
            .font(.lexend(16))
            .foregroundStyle(theme.muted)
            .multilineTextAlignment(.center)
            .padding(.vertical, 44).padding(.horizontal, 20)
            .frame(maxWidth: .infinity)
    }
}

// MARK: About me

/// About me. Your own: edited in place (OwnAboutView.swift). Someone else's (web ProfilePage):
/// people you've met see their messenger circles, their private text (else the public one) and
/// "From <their private home city>"; everyone else their public links and public text. The
/// "From" line shows only a city (no handle). A listed person's public text and links come with
/// their single profile (`directory_person`), fetched when this opens.
struct ProfileAboutMe: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let person: Person
    let own: Bool

    var body: some View {
        if own {
            OwnAboutView()
        } else {
            others
                .task(id: person.id) { await model.loadPublicDetails(person.id) }
        }
    }

    @ViewBuilder private var others: some View {
        let met = CircleOrder.isMet(person) && PeopleDirectory.meetingKind(person, contacts: model.state.contacts) == .inPerson
        let shown = model.withPublicDetails(person)
        let details = PeopleFilterProfile.allowed(shown, met: met)
        let first = ProfileInfo.firstName(person.name)
        let text = OwnAbout.text(shown, connected: met)
        VStack(spacing: 18) {
            if met {
                PrivateMessengersView(person: person, shared: model.guest.isLive ? [] : PrivateMessengers.fixtureSharedEntries(person))
            } else if let links = shown.publicLinks, !links.isEmpty {
                // What everyone sees: the links they marked public (web PublicLinks).
                PublicLinksView(links: links)
            }
            ProfilePanel {
                Text(L10n.Profile.aboutOtherHeading(name: first))
                    .font(.lexend(20, .bold))
                    .accessibilityAddTraits(.isHeader)
                if text.isEmpty {
                    Text(OwnAbout.empty(firstName: first, own: false))
                        .font(.lexend(16)).foregroundStyle(theme.muted)
                        .accessibilityIdentifier("profile-about-empty")
                } else {
                    Text(text).font(.lexend(16))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("profile-about-text")
                }
                // Public first, then private ones for people they've met; shared ones are
                // highlighted (compared on this device; Features/Interests/InterestViews.swift).
                InterestChipsView(items: Interests.visible(shown, own: false, met: met),
                                  mine: model.myInterestKeys, own: false)
                if let gender = details.gender, gender.kind != .preferNotToSay {
                    Text(gender.description ?? gender.kind.label).font(.lexend(16))
                }
                if let languages = details.languages, !languages.isEmpty {
                    Text(languages.joined(separator: ", ")).font(.lexend(16))
                }
                // The home city (with its country) first; the People filter city only when no home
                // city is known (web ProfilePage about-city).
                let homeCity = OwnAbout.city(shown, connected: met)
                if let from = OwnAbout.fromLine(city: homeCity.isEmpty ? details.city ?? "" : homeCity,
                                               country: homeCity.isEmpty ? nil : person.country) {
                    Rectangle().fill(theme.line).frame(height: 1)
                    Text(from)
                        .font(.lexend(16)).foregroundStyle(theme.muted).lineSpacing(9)
                        .accessibilityIdentifier("profile-about-city")
                }
                if !met {
                    Text(L10n.Profile.contactDetailsAfterAccept)
                        .font(.lexend(16)).foregroundStyle(theme.muted).lineSpacing(9)
                }
            }
            .foregroundStyle(theme.ink)
            // Story (StoryViews.swift) after the about text: public items for everyone, private
            // ones for connections (web ProfilePage StoryView).
            StoryView(person: person, items: AboutStory.merge(public: shown.publicStory ?? [], private: met ? person.privateStory ?? [] : []))
            if met {
                ProfileCardsView(person: person)
            }
        }
    }
}

/// The home address (when its owner shares it with you: close friends, or everyone they've met)
/// and where you met, tappable to Maps.
struct ProfileCardsView: View {
    @Environment(\.openURL) private var openURL
    static let metHereId = "profile-met-here"
    let person: Person

    var body: some View {
        let address = PeopleDirectory.sharedProfileAddress(person)
        let place = CircleOrder.isMet(person) ? person.meetingPlace : nil
        VStack(spacing: 16) {
            if address != nil || place != nil {
                AboutRows {
                    if let address {
                        AboutRow(label: L10n.Story.addressHeading, value: address.label,
                                 action: { open(MapsLink.url(label: address.label, point: address.point)) },
                                 actionLabel: L10n.Profile.a11yOpenHomeAddress(name: person.name))
                            .accessibilityIdentifier("profile-home-address")
                    }
                    if let place {
                        MeetingPlaceDetails(place: place)
                            .metHereScrollTarget()
                            .accessibilityIdentifier("profile-met-here")
                    }
                }
            }
        }
        .frame(maxWidth: 400)
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    private func open(_ url: URL?) {
        if let url { openURL(url) }
    }
}

extension View {
    /// The "You met at …" scroll target: a marker 124pt above the We met here card (web
    /// `scroll-margin-top: 124px`), so the card lands below the top bar and breadcrumb.
    func metHereScrollTarget() -> some View {
        overlay(alignment: .top) {
            Color.clear
                .frame(width: 1, height: 1)
                .alignmentGuide(.top) { _ in 124 }
                .id(ProfileCardsView.metHereId)
                .accessibilityHidden(true)
        }
    }
}

/// A small non-interactive map (zoom ≈ 14, the neighbourhood around the place); tap opens Maps.
struct ProfileMapPreview: View {
    @Environment(\.theme) private var theme
    let point: GeoPoint
    let label: String?
    var height: CGFloat = 180
    let action: () -> Void

    var body: some View {
        let centre = CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
        let camera = MapCameraPosition.region(MKCoordinateRegion(center: centre, latitudinalMeters: 1600, longitudinalMeters: 1600))
        Button(action: action) {
            Map(initialPosition: camera, interactionModes: []) {
                Marker(label ?? "", coordinate: centre)
                    .tint(theme.accent)
            }
            .themedMapSurface()
            .allowsHitTesting(false)
            .frame(height: height)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.pressableFlat)
    }
}

// MARK: Cards

/// Square photo card with the name at the bottom left (familiar faces).
struct ProfileFaceCard: View {
    @Environment(\.theme) private var theme
    let person: Person
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    // The background with its card crop (web ProfileCard), else the photo.
                    if ProfileBackgrounds.isSavedContact(person) {
                        CardCover(person: person)
                    } else if let background = ProfileBackgrounds.shown(for: person) {
                        BackgroundFill(path: background.card, crop: background.crop.card, placeholderKey: "cover/\(person.id)") // i18n-ignore: media key
                    } else if person.cover.isEmpty { PersonPhotoFill(person: person) }
                    else { WebPhoto(path: person.cover, placeholderKey: "cover/\(person.id)") } // i18n-ignore: media key
                }
                .overlay(LinearGradient(stops: [.init(color: .clear, location: 0.25),
                                                .init(color: Color.hex(0x171717, alpha: 0xaa), location: 1)],
                                        startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .bottomLeading) {
                    Text(person.name)
                        .font(.lexend(12, .bold))
                        .foregroundStyle(.white)
                        .shadow(color: .black, radius: 1.5, x: 0, y: 1)
                        .padding(10)
                }
                .background(theme.surfaceStrong)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(L10n.Profile.a11yViewProfile(name: person.name))
        .accessibilityIdentifier("profile-face-\(person.id)")
    }
}

struct ProfileProjectCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let project: Project
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear
                    .aspectRatio(1.8, contentMode: .fit)
                    .overlay {
                        // Real and composed projects keep their media in the post media store.
                        if (project.mediaCount ?? 0) > 0, let cover = model.itemAttachments(project.id).first {
                            LocalPostImage(attachment: cover, thumbnail: true)
                                .overlay(alignment: .topTrailing) { if project.ai == true { AiLabel().padding(8) } }
                        } else if !project.image.isEmpty {
                            WebPhoto(path: project.image, placeholderKey: "project/\(project.id)") // i18n-ignore: media key
                        } else {
                            theme.surfaceSoft.accessibilityIdentifier("project-card-blank")
                        }
                    }
                    .clipped()
                VStack(alignment: .leading, spacing: 9) {
                    Text(project.title).font(.lexend(20, .bold)).foregroundStyle(theme.ink)
                    HStack(spacing: 5) {
                        // The audience with its icon (web ProjectCard, AudienceIcon 14pt).
                        if let kind = AudienceKind(item: project.audience) { AudienceIconView(kind: kind, size: 14) }
                        Text(project.audience.map(ItemCopy.badge) ?? L10n.Profile.projectMembers(count: project.memberIds.count))
                    }
                    .font(.lexend(12)).foregroundStyle(theme.muted)
                    Text(project.description).font(.lexend(14)).foregroundStyle(theme.ink).lineSpacing(8)
                        .multilineTextAlignment(.leading)
                }
                .padding(20)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 23, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 23, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
            .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(L10n.Profile.a11yViewProject(title: project.title))
        .accessibilityIdentifier("profile-project-\(project.id)")
    }
}

// MARK: Flow layout (interest pills)

struct ProfileFlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = arrange(subviews, width: width)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let used = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? used, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(subviews, width: bounds.width)
        for row in rows {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row { var indices: [Int] = []; var y: CGFloat = 0; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        var y: CGFloat = 0
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if needed > width, !current.indices.isEmpty {
                rows.append(current)
                y += current.height + spacing
                current = Row(y: y)
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}
