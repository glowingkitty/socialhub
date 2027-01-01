// The unified profile page for you and for everyone else: curved header, actions, the
// horizontally scrolling tab bar (Posts, About me, We both have met, Events, Projects; on
// wide screens Posts, Events, Projects, About me, We both have met) and the tab content.
// Your own profile is the `.profile` section (no top bar, plain "‹ People" back link);
// other people open as the `.person(id)` detail page with the breadcrumb pill.
//
// Follow shows only for people you haven't met (met people and close friends get Message and
// the connection menu; demo filler is never shown as connected). "We both have met" is left
// out when there are no real mutual connections. Message to someone you haven't met (an account
// or a public People profile) opens a normal chat with them whose first message is the message
// request (RequestChats.swift, docs/specs/message-requests.md); it is hidden when they don't take
// requests, reads "Request sent" while one waits; a guest's tap says "Sign up to send message
// requests." and opens sign-up (no chat).
// Public profiles of people you haven't met (and every profile a guest views) have no "We've met".
//
// Web counterparts: frontend/src/lib/pages/ProfilePage.tsx, ProfilePage.css,
// frontend/src/lib/components/ProfileHeader.tsx, frontend/src/lib/circle-order.ts (relationOf),
// frontend/src/lib/mutual.ts, frontend/src/lib/components/ViewControls.tsx,
// frontend/src/lib/request-chats.ts (requestChatFor). No re-upload prompt for pictures saved before
// the three sizes (owner correction, 5 Dec 2026): the core fills in the sizes silently.
// Guests use this same page for their own profile (private name, person glyph, Posts with the
// composer). Your own profile has no Edit profile button (owner request, 5 Dec 2026): About me
// is edited in place (OwnAboutView.swift), the name in the header jumps there, and the picture
// and background (accounts) open their sheets, each with a small camera badge.
import SwiftUI
import SocialHubKit

enum ProfilePageSheet: Equatable {
    case meet, pendingMeeting, remove, share, block
    /// Refined design: where you met.
    case met
}

/// Kept while a post, event or project detail covers the profile.
struct ProfileViews {
    var tab: ProfileTab = .posts
    var postsGrid = true
    var postsMap = false
    var postsSearch = ""
    var postsSort: ListSort = .nearby
    var postsAudience: PostAudienceFilter = .all
    var eventsMap = false
    var eventsSearch = ""
    var eventsSort: ListSort = .nearby
    var eventsGoing = false
    /// Only set by the refined filter sheet.
    var eventsInterests: [String] = []
    var eventsNarrowing = EventNarrowing()
}

struct ProfilePage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.shellMetrics) private var metrics
    @Environment(\.scrollChrome) private var chrome
    let personId: String
    var destination: OwnPostDestination? = nil

    @State private var externalBackground: ProfileBackground?
    @State private var filterOpen = false
    @State private var choosingDrawing = false
    @State private var controlsCollapsed = false
    @State private var postsAtLocation: PostsModal?
    @State private var menuOpen = false
    @State private var sheet: ProfilePageSheet?
    @State private var metRequest = 0
    @State private var pendingMet = false
    @State private var composeRequest = 0
    @State private var composeTap: PostComposerTap?
    /// The header's name was tapped: About me scrolls to the name field.
    @State private var nameScroll = 0
    @State private var reporting = false
    @State private var safetyBusy = false
    @State private var photoConfirmation: ProfilePhotoConfirmation?

    private var own: Bool { personId == "me" }
    /// This profile's Posts tab as a list (post places open its own map; web ProfilePosts `scope`).
    private var listScope: PostListScope { .profile(personId) }
    private var storedViews: ProfileViews {
        model.profileViews[personId] ?? ProfileViews(postsGrid: !own && !personId.hasPrefix(PublicPreviewAPI.personPrefix)
            && !PublicPreviewAPI.isPublicAuthor(personId) && !publicStranger)
    }
    private var preferences: Binding<ProfileViews> {
        Binding(get: { storedViews },
                set: { model.profileViews[personId] = $0 })
    }
    /// A stranger's public People profile (signed in or not) lists its posts, so text posts show
    /// (web ProfilePage, 10609af).
    private var publicStranger: Bool {
        guard let person = model.person(personId) else { return false }
        return person.publicDirectory == true && !person.connected
    }
    private var views: ProfileViews {
        var current = storedViews
        if destination != nil {
            current.tab = .posts
            current.postsGrid = false
            current.postsMap = false
            current.postsSearch = ""
        }
        return current
    }
    /// Real shared connections only; your own profile never has any.
    private var hasMutuals: Bool {
        guard !own, let person = model.person(personId) else { return false }
        return !model.mutualConnections(of: person).isEmpty
    }
    /// The chosen tab, or the first one when it is not shown (no mutuals).
    private var tab: ProfileTab {
        ProfileTab.shown(views.tab, in: ProfileTab.order(contact: false, wide: false, hasMutuals: hasMutuals))
    }
    private var hasViewButtons: Bool {
        guard let person = model.person(personId), !guestPerson(person) else { return false }
        switch tab {
        case .posts: return !ProfileInfo.posts(of: person, in: model.profilePosts(person.id), own: own).isEmpty
        case .events: return !model.profileEvents(of: person, own: own).isEmpty
        default: return false
        }
    }
    /// Someone else's real profile (not yours, a sample or a guest-preview card): Block and Report
    /// (web ProfilePage `otherPerson`).
    private func otherPerson(_ person: Person) -> Bool {
        !own && !model.isFiller(person: person) && !person.id.hasPrefix(PublicPreviewAPI.personPrefix)
            && !person.id.hasPrefix(PublicPreviewAPI.authorPrefix) && ContactBook.contactId(fromCard: person.id) == nil
    }
    /// A guest (joined a group by link without an account): the guest card instead of tabs (web
    /// ProfilePage `guestPerson`; Kit GroupProfiles).
    private func guestPerson(_ person: Person) -> Bool { otherPerson(person) && person.guest == true }
    private var mapOpen: Bool { tab == .posts ? views.postsMap : (tab == .events && views.eventsMap) }

    var body: some View {
        GeometryReader { proxy in
            let inPane = proxy.frame(in: .global).minX > 200
            let wide = inPane || proxy.size.width >= AppShell.wideBreakpoint
            // The shell hides the top bar in the profile section.
            let topOffset: CGFloat = (own || inPane || model.section == .profile) ? 0 : TopBar.height
            if let person = model.person(personId) {
                page(person, size: proxy.size, wide: wide, inPane: inPane, topOffset: topOffset, safeBottom: proxy.safeAreaInsets.bottom)
                    .background(theme.profileGround(beside: inPane))
            } else {
                missing(topOffset: topOffset)
            }
        }
        .simultaneousGesture(SpatialTapGesture(coordinateSpace: .global).onEnded {
            composeTap = PostComposerTap(point: $0.location)
        })
        .background(theme.page)
        .holdsShellControls(when: sheet != nil || filterOpen || menuOpen)
        .animation(Motion.small(reduced: reduced), value: menuOpen)
        .animation(Motion.fade, value: sheet)
        .coverPresentation(item: $postsAtLocation) { selection in
            if case let .posts(ids) = selection {
                PostsMapDialog(ids: ids, close: { showMapPosts(nil) })
                    // Cards in the dialog belong to this profile's list: their places use its map.
                    .environment(\.postListScope, listScope)
                    .environment(model)
                    .environment(\.theme, theme)
                    .environment(\.reducedMotion, reduced)
                    .environment(\.shellMetrics, metrics)
                    .font(TextRole.body)
                    .foregroundStyle(theme.ink)
                    .tint(theme.accent)
            }
        }
    }

    // MARK: Page

    private func page(_ person: Person, size: CGSize, wide: Bool, inPane: Bool, topOffset: CGFloat, safeBottom: CGFloat) -> some View {
        let tabs = ProfileTab.order(contact: false, wide: wide && !RefinedDesign.isOn, hasMutuals: hasMutuals)
        let contentWidth = !RefinedDesign.isOn ? min(size.width - 28, 700) : size.width >= 700 ? min(size.width - 48, 640) : size.width - 32
        let postsWidth = CollectionLayout.width(in: size.width, inset: CollectionLayout.gutter)
        let columns = PostsMediaGrid.columns(for: postsWidth)
        // Shared floating offset (ScrollChrome.floatingBottom): above the tab bar, or at the edge.
        let besideNav = !inPane && BottomNav.fitsButtonsBeside(size)
        // Beside the tab bar: level with its middle, like the sections' buttons (AppShell `bottomChrome`).
        let besideBottom = max(0, (RefinedDesign.isOn ? (wide ? 20 : 16) : (wide ? 14 : 10)) - safeBottom) + (BottomNav.height - SectionViewButtons.buttonSize) / 2
        let controlBottom: CGFloat = besideNav ? besideBottom : own || chrome.navShown ? BottomNav.height + 22 : ScrollChrome.edgeBottom
        let controlsHeight: CGFloat = RefinedDesign.isOn ? RefinedTokens.addButton : tab == .posts ? SectionViewButtons.threeButtons : SectionViewButtons.twoButtons
        let scrollBottom = hasViewButtons && !besideNav ? controlBottom + controlsHeight + 12 : (inPane ? 30 : metrics.bottomInset)
        return ScrollViewReader { reader in
            ScrollView {
                VStack(spacing: 0) {
                    header(person, wide: RefinedDesign.isOn ? inPane || size.width >= 700 : wide, topOffset: topOffset, ground: theme.profileGround(beside: inPane))
                        .overlay(alignment: .topLeading) {
                            if own && model.topRoute?.isOwnProfile != true { ownBack.padding(.leading, 20).padding(.top, 19) }
                        }
                    if guestPerson(person) {
                        VStack(spacing: 12) {
                            Text(L10n.Profile.tabAbout).font(.lexend(17, .semibold)).accessibilityAddTraits(.isHeader)
                            guestCard(person)
                            safetyRow(person)
                        }
                        .frame(width: contentWidth)
                    }
                    // Guests have a card in place of profile sections.
                    if !guestPerson(person) {
                        ProfileSections(tabs: tabs, selected: tab, barWidth: contentWidth,
                                        width: size.width, fitTabs: !own,
                                        icon: RefinedDesign.isOn ? { RefinedIcons.section[$0.rawValue] ?? .sparkles } : nil,
                                        title: { $0 == .bothMet && RefinedDesign.isOn ? L10n.People.bothMet : $0.label }, identifier: { "profile-tab-" + $0.rawValue }, select: select) { section, active in
                            let sectionWidth = section == .posts
                                ? (views.postsGrid || views.postsMap ? postsWidth : min(postsWidth, CollectionLayout.postsListMaxWidth))
                                : contentWidth
                            VStack(spacing: 0) {
                                if RefinedDesign.isOn && section == .aboutMe { Color.clear.frame(height: 12) }
                                if own && section == .posts {
                                    PostComposer(focusRequest: composeRequest, pageTap: composeTap) { hasAttachments in
                                        if !hasAttachments { preferences.postsGrid.wrappedValue = false }
                                        if destination != nil { model.clearOwnPostTarget() }
                                    }
                                    .frame(width: min(postsWidth, CollectionLayout.postsListMaxWidth))
                                    .padding(.bottom, 12)
                                    .id("own-profile-composer")
                                }
                                ProfileTabContent(person: person, own: own, tab: section, wide: wide,
                                                  views: views, gridColumns: columns, largeEvents: wide && contentWidth >= 480,
                                                  eventColumns: wide && contentWidth >= 2 * 270 + CollectionLayout.gap ? 2 : 1,
                                                  mapHeight: max(280, min(480, size.height * 0.56)),
                                                  openMapPosts: { showMapPosts($0) },
                                                  setEventsMap: { preferences.eventsMap.wrappedValue = $0 },
                                                  destination: active ? destination : nil,
                                                  openProject: { id in
                                                      animate(reduced, Motion.page(reduced:)) { model.push(.project(id)) }
                                                  })
                                    .environment(\.searchHighlight, section == .posts ? views.postsSearch : section == .events ? views.eventsSearch : "")
                                    .environment(\.postListScope, listScope)
                                    .frame(width: sectionWidth)
                                    .animation(reduced ? nil : Motion.small, value: views.postsGrid)
                                if section == .aboutMe && otherPerson(person) { safetyRow(person).padding(.vertical, 12) }
                            }
                        }
                        .id("profile-tabs")
                    }
                }
                .padding(.bottom, scrollBottom)
            }
            .environment(\.centerPostPanel, { id in
                withAnimation(reduced ? nil : .easeInOut(duration: 0.3)) { reader.scrollTo(id, anchor: .center) }
            })
            // The full-screen viewer: closing (also past the last post; profiles have no breaks)
            // lands on the post last viewed (web PostsOverview `closeMedia`).
            .environment(\.postViewerLanding, { exit in
                guard case .post(let id) = PostViewerFlow.landing(exit, shownIDs: [], hasMore: false, paged: false) else { return }
                reader.scrollTo(id, anchor: .center)
            })
            .collapsesViewOptions(onCollapse: collapseControls, onTop: { controlsCollapsed = false })
            .scrollIndicators(.hidden)
            .accessibilityIdentifier(own ? "own-profile" : "person-profile")
            .onChange(of: tab) { _, _ in
#if os(iOS)
                ProfilePanTrace.record("profile rendered tab: \(tab.rawValue)") // i18n-ignore: debug trace
#endif
                filterOpen = false
                controlsCollapsed = false
                revealMetHere(reader)
            }
            .onChange(of: model.pendingAdd) { _, request in
                guard own, tab == .posts, request == .profile else { return }
                model.pendingAdd = nil
                preferences.postsMap.wrappedValue = false
                composeRequest += 1
            }
            .onChange(of: composeRequest) { _, _ in reader.scrollTo("own-profile-composer", anchor: .top) }
            .task(id: destination) {
                guard let destination else { return }
                await Task.yield()
                guard !Task.isCancelled else { return }
                reader.scrollTo(destination.id, anchor: UnitPoint(x: 0.5, y: wide ? 0.13 : 0.18))
            }
            .onChange(of: metRequest) { _, _ in revealMetHere(reader) }
            .onChange(of: nameScroll) { _, _ in
                DispatchQueue.main.async {
                    animate(reduced, Motion.page(reduced:)) { reader.scrollTo(OwnAboutView.nameAnchor, anchor: .center) }
                }
            }
            .onChange(of: mapOpen) { _, expanded in
                if expanded {
                    animate(reduced, Motion.page(reduced:)) { reader.scrollTo("profile-tabs", anchor: UnitPoint(x: 0.5, y: 0.18)) }
                } else if tab == .posts, let id = model.clearPostMapFocus(in: listScope) {
                    // Back to the list after a tapped place: the post is in view again (web
                    // PostsOverview `lastFocus`).
                    Task { @MainActor in
                        await Task.yield()
                        reader.scrollTo(id, anchor: .center)
                    }
                }
            }
            // A place tapped in this tab (also when an own-post link gave way to the profile, so
            // this page is new): the map comes into view, and a post dialog gives way to it.
            .task(id: model.postMapFocus?.forScope(listScope)?.stamp) {
                guard model.postMapFocus?.forScope(listScope) != nil else { return }
                if postsAtLocation != nil { showMapPosts(nil) }
                await Task.yield()
                guard !Task.isCancelled, mapOpen else { return }
                animate(reduced, Motion.page(reduced:)) { reader.scrollTo("profile-tabs", anchor: UnitPoint(x: 0.5, y: 0.18)) }
            }
        }
        .overlay(alignment: .bottomLeading) {
            if filterOpen && hasViewButtons {
                profileFilters()
                    .transition(reduced ? .opacity : .opacity.combined(with: .scale(scale: 0.96, anchor: .bottomLeading)))
            }
            if hasViewButtons {
                profileViewButtons(horizontal: besideNav)
                    .viewControlsDock(wide: wide && besideNav)
                    .padding(.bottom, chrome.hidden && !besideNav ? ScrollChrome.edgeBottom : controlBottom)
                    .animation(reduced ? nil : Motion.chrome, value: chrome.hidden)
            } else if chrome.hidden {
                ShowControlsButton(action: chrome.restore)
                    .padding(.leading, ViewControlsDock.leading)
                    .padding(.bottom, ScrollChrome.edgeBottom)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if own && !GuestPreviewLabel.enabled && (tab == .events || tab == .projects) {
                FloatingAddButton(label: tab == .events ? L10n.Profile.a11yCreateEvent : L10n.Profile.a11yCreateProject,
                                  identifier: tab == .events ? "profile-new-event" : "profile-new-project") {
                    model.guest.require(.profile) {
                        if tab == .events && !model.mayComposeGathering() { return }
                        if !model.mayPublish(tab == .events ? .event : .project) { return }
                        model.itemSheet = tab == .events ? .event(nil) : .project(nil)
                    }
                }
                .padding(.trailing, besideNav && wide ? 24 : RefinedDesign.isOn ? RefinedTokens.gutter : 12)
                .padding(.bottom, besideNav ? controlBottom - (RefinedDesign.isOn ? 4 : 9.5) : controlBottom)
            }
        }
        .overlay(alignment: .topTrailing) {
            // Refined: the row under your name has Share.
            if own && model.topRoute?.isOwnProfile == true && (!RefinedDesign.isOn || model.guest.active) {
                Button { model.guest.require(.share) { model.push(.shareProfile) } } label: {
                    Label(L10n.Common.share, systemImage: "square.and.arrow.up")
                        .font(.lexend(13, .medium))
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(theme.surfaceStrong))
                        .shadow(color: theme.shadow, radius: 6, x: 0, y: 3)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(L10n.Profile.a11yShareProfile)
                .accessibilityIdentifier("share-profile")
                .padding(12)
            }
        }
        .overlay(alignment: .topLeading) {
            if !own || model.topRoute?.isOwnProfile == true {
                Breadcrumb(title: model.breadcrumbTitle, identifier: own ? "profile-back" : "breadcrumb") {
                    animate(reduced, Motion.page(reduced:)) { model.pop() }
                }
                .padding(.leading, 12)
                .padding(.top, chrome.breadcrumbTop(topOffset > 0 ? 70 : 20))
                .animation(reduced ? nil : Motion.chrome, value: chrome.hidden)
            }
        }
        .overlayPreferenceValue(ProfileRelationAnchorKey.self) { anchor in
            GeometryReader { proxy in
                if menuOpen, !RefinedDesign.isOn, let anchor {
                    relationMenu(person, trigger: proxy[anchor], size: proxy.size)
                }
            }
        }
        .overlay { dialogs(person) }
        .refinedSheet(isPresented: Binding(get: { RefinedDesign.isOn && menuOpen }, set: { menuOpen = $0 })) { relationSheet(person) }
        .refinedSheet(isPresented: Binding(get: { RefinedMapPage.presentsSheets && filterOpen && hasViewButtons && tab == .events },
                                           set: { if !$0 { filterOpen = false } })) { eventFilters }
        .refinedSheet(isPresented: Binding(get: { sheet == .met }, set: { if !$0, sheet == .met { sheet = nil } })) {
            MetSheet(name: first(person), place: model.metPlace(of: person), save: { model.saveMetPlace($0, for: person) }) { sheet = nil }
        }
        .coverPresentation(isPresented: Binding(get: { RefinedDesign.isOn && reporting }, set: { reporting = $0 })) { reportDialog(person) }
    }

    private var collapseControls: (() -> Void)? {
        guard !controlsCollapsed, !chrome.hidden, !chrome.locked,
              !filterOpen, !menuOpen, sheet == nil else { return nil }
        if let collapse = chrome.collapse { return collapse }
        return hasViewButtons ? { controlsCollapsed = true } : nil
    }

    private func profileViewButtons(horizontal: Bool) -> some View {
        let posts = tab == .posts
        let active = posts ? (!views.postsSearch.isEmpty || views.postsSort != .nearby || views.postsAudience != .all || model.hideAiMedia)
                           : (!views.eventsSearch.isEmpty || views.eventsSort != .nearby || views.eventsGoing
                              || !views.eventsInterests.isEmpty || views.eventsNarrowing.count > 0)
        return SectionViewButtons(
            collapsed: controlsCollapsed || chrome.hidden, horizontal: horizontal, expand: {
                controlsCollapsed = false
                if chrome.hidden { chrome.restore() }
            },
            filterOpen: filterOpen, filterActive: active, mapOn: mapOpen, gridOn: views.postsGrid,
            toggleMap: {
                if posts {
                    if destination != nil {
                        preferences.tab.wrappedValue = .posts
                        model.clearOwnPostTarget()
                    }
                    preferences.postsMap.wrappedValue = !mapOpen
                }
                else { preferences.eventsMap.wrappedValue.toggle() }
            },
            toggleGrid: posts ? {
                var next = preferences.wrappedValue
                next.postsGrid = !views.postsGrid
                if destination != nil {
                    next.tab = .posts
                    model.clearOwnPostTarget()
                }
                next.postsMap = false
                preferences.wrappedValue = next
            } : nil,
            toggleFilter: { filterOpen.toggle() }
        )
    }

    private var eventFilters: some View {
        let items = model.person(personId).map { model.profileEvents(of: $0, own: own) } ?? []
        let state = GatheringFilterState(label: L10n.Shell.filterEvents, searchLabel: L10n.Shell.searchEvents, search: preferences.eventsSearch, profile: true,
                                         sort: preferences.eventsSort, sorts: Sorts.options(for: .events), mine: preferences.eventsGoing,
                                         interests: preferences.eventsInterests,
                                         options: Interests.options(items.map(\.interests), mine: model.myInterestKeys),
                                         reset: resetEventFilters, close: { filterOpen = false })
        return EventFilterSheet(state: state, count: model.profileEvents(items, passing: views).count, narrowing: preferences.eventsNarrowing)
    }

    private func resetEventFilters() {
        var next = preferences.wrappedValue
        next.eventsSearch = ""
        next.eventsSort = .nearby
        next.eventsGoing = false
        next.eventsInterests = []
        next.eventsNarrowing = EventNarrowing()
        preferences.wrappedValue = next
    }

    @ViewBuilder private func profileFilters() -> some View {
        if tab == .posts {
            PostsFilterPanel(filter: .constant(.all), visibility: preferences.postsAudience, sort: preferences.postsSort,
                             searchText: model.searchBinding(.profile(personId, .posts)), showsRelationship: false,
                             onClose: { filterOpen = false })
        } else if tab == .events && RefinedDesign.isOn {
            if !RefinedMapPage.presentsSheets { eventFilters.holdsSectionModal() }
        } else if tab == .events {
            GatheringFilterPanel(section: .events, labels: (all: L10n.Profile.filterAllEvents, mine: L10n.Profile.filterGoing),
                                 onlyMine: preferences.eventsGoing, sort: preferences.eventsSort,
                                 searchText: preferences.eventsSearch,
                                 onClose: { filterOpen = false })
        }
    }

    private func showMapPosts(_ ids: [String]?) {
        if let ids, ids.count == 1 {
            animate(reduced, Motion.page(reduced:)) { model.push(.post(ids[0])) }
            return
        }
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) { postsAtLocation = ids.map(PostsModal.posts) }
    }

    private func header(_ person: Person, wide: Bool, topOffset: CGFloat, ground: Color) -> some View {
        // Own profile: the private name large, @username small below (web ProfileHeader, display-name.ts).
        let name = own ? DisplayName.privateName(person) : person.name
        let background = ProfileBackgrounds.shown(for: person) ?? externalBackground
        return ProfileHeaderView(name: name, handle: own ? DisplayName.ownHandleLine(name: name, handle: person.handle) : nil,
                          lastSeen: own ? nil : model.lastSeenLine(person),
                          tag: guestPerson(person) ? GroupProfiles.guestTag : nil,
                          photo: person.avatar, personId: person.id,
                          dummy: !own && model.isFiller(person: person),
                          photoConfirmation: photoConfirmation.map { confirmation in
                              PhotoConfirmationView(confirmation: confirmation, own: own,
                                                    context: PhotoQuestions.Context(person: person, contacts: model.state.contacts),
                                                    onAnswer: { check, answer in
                                  guard let live = model.guest.live, let account = model.profileAccountId(person.id) else {
                                      throw CoreError("404: profile_photo_unavailable")
                                  }
                                  try await live.answerPhotoQuestion(person: account, check: check, answer: answer)
                                  photoConfirmation = try? await live.profilePhotoConfirmation(person: account)
                              }, onUpdate: own && ownMediaEditable ? { openMediaSheet(.picture) } : nil,
                                                    learnMore: { model.guest.openLegal(.privacy, section: PhotoQuestions.learnMoreSection) })
                          },
                          photoConfirmed: photoConfirmation?.state == .verified,
                          photoAi: person.avatarAi == true,
                          lives: ProfileInfo.livesIn(person), metAt: ProfileInfo.metAt(person),
                          metPlace: own || !CircleOrder.isMet(person) ? nil : model.metPlace(of: person),
                          bio: person.tagline, topOffset: topOffset, wide: wide,
                          onMetAt: { if RefinedDesign.isOn { sheet = .met } else { openMet(person.meetingPlace) } },
                          background: background,
                          mediaEditable: ownMediaEditable,
                          onEditPicture: ownMediaEditable ? { openMediaSheet(.picture, origin: $0) }
                            // In Lockdown mode a drawing is chosen here, also by a guest.
                            : own && model.lockdownOn ? { _ in choosingDrawing = true }
                            : person.avatar.isEmpty && DrawnPictures.shared.picture(person.id) == nil ? nil : { origin in
                                model.visibleProfileMedia = VisibleProfileMedia(path: person.avatar, kind: .picture, origin: origin,
                                                                                personId: person.id, ai: person.avatarAi == true)
                            },
                          onEditBackground: ownMediaEditable && model.guest.live?.profileBackgroundsAvailable == true
                            ? { openMediaSheet(.background) } : background.map { shown in
                                { model.visibleProfileMedia = VisibleProfileMedia(path: shown.header, kind: .background, origin: nil, crop: shown.crop.header,
                                                                            ai: shown.ai == true) }
                            },
                          badges: own && ownMediaEditable,
                          onEditName: own ? { editName() } : nil,
                          // Refined: someone you met is shared from the sheet "How do you know…".
                          onShare: CircleOrder.isMet(person) != RefinedDesign.isOn && canShare(person) ? { sharePerson() } : nil,
                          cornerTop: own && model.topRoute?.isOwnProfile != true ? 72 : (topOffset > 0 ? 118 : 72),
                          ground: ground) {
            VStack(spacing: 10) {
                actions(person)
                // Opened through their profile link without SocialHub (web `.get-socialhub-hint`):
                // a small hint, never a wall.
                if !own, model.linkFor(person.id) != nil, model.profileLinkNeedsProfile {
                    HStack(spacing: 8) {
                        Text(ProfileLinks.newHere).font(.lexend(13.6)).foregroundStyle(theme.muted)
                        ProfileButton(title: ProfileLinks.getSocialHub, kind: .outline, identifier: "profile-get-socialhub") {
                            model.guest.signupTab = "Sign up" // i18n-ignore: tab id
                            model.guest.signupOpen = true
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("profile-get-socialhub-hint")
                }
            }
        }
        .coverPresentation(isPresented: $choosingDrawing) { DrawnPictureSheet { choosingDrawing = false } }
        .task(id: "\(person.id):\(person.avatar)") {
            let account = own ? "me" : model.profileAccountId(person.id)
            guard let account, let live = model.guest.live, live.isSignedIn || !own else {
                photoConfirmation = nil
                return
            }
            let value = try? await live.profilePhotoConfirmation(person: account)
            if !Task.isCancelled { photoConfirmation = value }
        }
        .task(id: person.id) {
            externalBackground = nil
            guard !own, let live = model.guest.live, let accountId = model.profileAccountId(person.id) else { return }
            if person.id.hasPrefix(LiveMirror.personPrefix) {
                async let photo: Void = live.refreshPeerImages(accountId: accountId)
                await live.loadBackgroundHeader(person.id)
                await photo
            } else {
                let background = await live.loadPublicProfileBackground(accountId)
                if !Task.isCancelled { externalBackground = background }
            }
        }
    }

    /// Own profile of a signed-up account: the picture and background open their sheets (web
    /// ProfilePage `onEditPicture` / `onEditBackground`).
    private var ownMediaEditable: Bool { own && model.guest.live?.profileImagesAvailable == true }

    /// Share: someone else's public profile, never yours, a sample filler or a saved contact, and
    /// not for guests (web ProfilePage `onShare`).
    private func canShare(_ person: Person) -> Bool {
        !own && !model.isFiller(person: person) && person.guest != true
            && PublicProfileShare.canShare(person, viewerIsGuest: model.guest.active)
    }

    private func openMediaSheet(_ kind: ProfileMediaKind, origin: CGRect? = nil) {
        Haptics.tap()
        model.profilePictureOrigin = origin
        model.guest.profileMediaSheet = kind
    }

    /// The header's name: About me opens and its private-name field starts editing (web
    /// ProfilePage `onEditName`).
    private func editName() {
        Haptics.tap()
        model.ownNameEditPending = true
        if tab != .aboutMe { preferences.tab.wrappedValue = .aboutMe }
        nameScroll += 1
    }

    @ViewBuilder
    private func actions(_ person: Person) -> some View {
        if RefinedDesign.isOn && (own || !model.isFiller(person: person)) {
            refinedActions(person)
        } else if own {
            // No Edit profile button: everything is edited in place (owner request, 5 Dec 2026).
            EmptyView()
        } else if model.isFiller(person: person) {
            // Demo filler: no follow, connection or message (web ProfileHeader `readOnly` + DummyHint).
            DummyHint(DemoFiller.Hint.profile)
        } else if CircleOrder.isMet(person) {
            GeometryReader { row in
                let sideWidth = max(0, row.size.width - 20) / 3.8
                HStack(spacing: 10) {
                    ProfileSideAction(label: L10n.Profile.callPerson, glyph: .call,
                                      identifier: "profile-call", width: sideWidth) {
                        model.profileCall(person)
                    }
                    messageAction(person)
                    connection(person, width: sideWidth)
                }
            }
            .frame(maxWidth: 360)
            .frame(height: 56)
        } else {
            HStack(alignment: .center, spacing: canShare(person) ? 8 : 10) {
                // Follow only for people you haven't met: met people's and close friends' posts are already yours to see.
                // Not for guests: they have no posts (web `onFollow={guestPerson ? undefined : follow}`).
                if !guestPerson(person) && canShare(person) {
                    ProfileSideAction(label: person.following ? L10n.Profile.following : L10n.Profile.follow,
                                      glyph: person.following ? .following : .follow,
                                      pressed: person.following, identifier: "profile-follow") {
                        Haptics.tap()
                        model.profileToggleFollow(person.id)
                    }
                }
                // Share their PUBLIC profile (owner, 5 Dec 2026): only for signed-up users who
                // have one (SocialHubKit PublicProfileShare; web ProfileHeader `onShare`).
                if canShare(person) {
                    ProfileSideAction(label: L10n.Common.share, glyph: .share, identifier: "profile-share-open",
                                      accessibility: L10n.Common.share) {
                        sharePerson()
                    }
                }
                // Hidden for people who don't take message requests (docs/specs/message-requests.md),
                // unless opened through their profile link (docs/specs/profile-links.md).
                if person.connected || person.messageRequests != false || model.linkFor(person.id) != nil {
                    messageAction(person)
                }
                connection(person)
            }
            // With Share: narrower side buttons and 400pt (web ProfileHeader `.actions.with-share`).
            .environment(\.profileActionsCompact, canShare(person))
            .frame(maxWidth: canShare(person) ? 400 : 360)
        }
    }

    // MARK: Refined actions

    /// Message (or Edit) between two round buttons (web ProfileHeader `refinedActions`).
    @ViewBuilder
    private func refinedActions(_ person: Person) -> some View {
        let first = ProfileInfo.firstName(person.name)
        let met = CircleOrder.isMet(person)
        if own {
            let share = { model.guest.require(.share) { model.push(.shareProfile) } }
            RefinedActionRow(leading: model.guest.active ? nil : RefinedAction(icon: .qrCode, label: L10n.Profile.shareMyCode, identifier: "profile-my-code", action: share),
                             trailing: model.guest.active ? nil : RefinedAction(icon: .share2, label: L10n.Common.share, identifier: "share-profile", action: share)) {
                RefinedMainButton(title: L10n.Common.edit, icon: .pencil, identifier: "profile-edit") { editName() }
            }
        } else {
            ProfileActionRow {
                if met {
                    RefinedRoundButton(icon: .phone, label: L10n.Profile.callPerson, tone: .soft, size: RefinedTokens.actionButton, iconSize: 28,
                                       filled: true, identifier: "profile-call") { model.profileCall(person) }
                } else if !guestPerson(person) && canShare(person) {
                    RefinedRoundButton(icon: person.following ? .userCheck : .userPlus,
                                       label: person.following ? L10n.Profile.following : L10n.Profile.follow,
                                       tone: .soft, size: RefinedTokens.actionButton, iconSize: 28, identifier: "profile-follow") {
                        Haptics.tap()
                        model.profileToggleFollow(person.id)
                    }
                    .accessibilityAddTraits(person.following ? .isSelected : [])
                }
            } main: {
                if met || person.connected || person.messageRequests != false || model.linkFor(person.id) != nil {
                    refinedMessage(person, name: first)
                }
            } trailing: {
                if met {
                    let relation = ProfileInfo.relation(person)
                    ProfileRelationButton(relation: relation) { menuOpen = true }
                } else if refinedCanMeet(person) {
                    RefinedRoundButton(icon: .users, label: L10n.Profile.weMet, tone: .soft, size: RefinedTokens.actionButton, iconSize: 28,
                                       identifier: "profile-we-met") {
                        model.guest.require(.connect) { sheet = .meet }
                    }
                }
            }
            if !met && !refinedCanMeet(person) { connection(person) }
        }
    }

    private func refinedMessage(_ person: Person, name: String) -> some View {
        let request = model.messageRequestApplies(to: person) && !model.messagesViaProfileLink(person)
        let waiting = request && model.sentMessageRequest(to: person.id)?.isPending == true
        return RefinedMainButton(title: waiting ? L10n.Profile.requestSent : L10n.Profile.message, icon: .messageCircle, iconFilled: true,
                                 name: waiting ? nil : L10n.Profile.a11yMessage(name: name), minWidth: 120, identifier: "profile-message") {
            Haptics.tap()
            model.messagePerson(person, reduced: reduced)
        }
    }

    /// Nothing is waiting between you, so "We've met" can be sent; the same conditions as in `connection`.
    private func refinedCanMeet(_ person: Person) -> Bool {
        !model.guest.requests.contains { $0.personId == person.id } && !model.profileRequestPending(person.id)
            && (!model.guest.active || model.state.conversations.contains { $0.link != nil && $0.personIds.first == person.id })
    }

    private func setRelation(_ person: Person, _ value: ProfileRelation) {
        guard value != ProfileInfo.relation(person) else { return }
        Haptics.tap()
        model.profileSetRelation(person.id, value)
        AccessibilityNotification.Announcement(ProfileInfo.relationNote(person, relation: value)).post()
    }

    /// "How do you know Lena?" with the quiet actions below.
    private func relationSheet(_ person: Person) -> some View {
        let first = ProfileInfo.firstName(person.name)
        let never = CatchUpScheduler.shared.isNever(person.id)
        var actions = [RefinedAction(icon: .userMinus, label: L10n.Common.remove, identifier: "relation-remove") { sheet = .remove }]
        if otherPerson(person) {
            actions.append(RefinedAction(icon: .flag, label: L10n.Profile.report, identifier: "relation-report") { reporting = true })
        }
        if canShare(person) {
            actions.append(RefinedAction(icon: .share2, label: L10n.Common.share, identifier: "profile-share-open") { sharePerson() })
        }
        actions.append(RefinedAction(icon: .bell, label: never ? L10n.Notifications.catchUpResumeName(name: first) : L10n.Notifications.catchUpStopName(name: first),
                                     identifier: "relation-catch-up") { CatchUpScheduler.shared.setNever(person.id, !never) })
        return ProfileRelationSheet(portrait: AnyView(PersonPhoto(person: person, size: 104)), name: first, relation: ProfileInfo.relation(person), actions: actions,
                                    choose: { setRelation(person, $0) }, close: { menuOpen = false })
    }

    private func first(_ person: Person) -> String { ProfileInfo.firstName(person.name) }

    private func sharePerson() {
        Haptics.tap()
        sheet = .share
    }

    /// Message: the chat, or for someone you haven't met their request chat (web ProfilePage
    /// `message()`): guests sign up first; otherwise the chat whose first message is the request,
    /// the waiting request's chat, or the accepted request's real chat.
    @ViewBuilder
    private func messageAction(_ person: Person) -> some View {
        let request = model.messageRequestApplies(to: person)
        let viaLink = model.messagesViaProfileLink(person)
        let sent = request && !viaLink ? model.sentMessageRequest(to: person.id) : nil
        ProfilePrimaryAction(title: sent?.isPending == true ? L10n.Profile.requestSent : L10n.Profile.message,
                             accessibility: sent?.isPending == true ? nil : L10n.Profile.a11yMessage(name: ProfileInfo.firstName(person.name))) {
            Haptics.tap()
            // Shared with the profile picture viewer's reply button (AppModel+ProfilePictures.swift).
            model.messagePerson(person, reduced: reduced)
        }
    }

    @ViewBuilder
    private func connection(_ person: Person, width: CGFloat? = nil) -> some View {
        let first = ProfileInfo.firstName(person.name)
        if CircleOrder.isMet(person) {
            ProfileRelationTrigger(relation: ProfileInfo.relation(person), open: menuOpen, width: width) {
                menuOpen.toggle()
            }
        } else if let incoming = model.guest.requests.first(where: { $0.personId == person.id }) {
            VStack(spacing: 4) {
                ProfileButton(title: L10n.Profile.confirmMet, kind: .primary, identifier: "profile-confirm-met") {
                    Task {
                        do { try await model.confirmProfileLinkMet(incoming) }
                        catch { model.notify(CoreErrors.message(error)) }
                    }
                }
                ProfileButton(title: L10n.Profile.notNow, kind: .outline, identifier: "profile-defer-met") {
                    Task {
                        do { try await model.guest.live?.declineRequest(incoming.id) }
                        catch { model.notify(CoreErrors.message(error)) }
                    }
                }
            }
        } else if model.profileRequestPending(person.id) {
            Button { sheet = .pendingMeeting } label: {
                VStack(spacing: 3) {
                    ProfileGlyph(kind: .pending)
                    Text(L10n.Chats.waitingConfirm(name: first))
                        .font(.lexend(12, .bold)).multilineTextAlignment(.center)
                }
                .foregroundStyle(theme.ink)
                .padding(8)
                .frame(maxWidth: 140)
                .background(theme.accentSoft, in: RoundedRectangle(cornerRadius: 18))
                .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
            }
            .buttonStyle(.pressable)
            .accessibilityIdentifier("profile-request-sent")
        } else if !model.guest.active || model.state.conversations.contains(where: { $0.link != nil && $0.personIds.first == person.id }) {
            ProfileSideAction(label: L10n.Profile.weMet, glyph: .met, identifier: "profile-we-met") {
                model.guest.require(.connect) { sheet = .meet }
            }
        }
    }

    private var ownBack: some View {
        Button {
            Haptics.tap()
            model.prepareSwitch(to: .people)
            animate(reduced, Motion.section(reduced:)) { model.select(.people) }
        } label: {
            HStack(spacing: 10) {
                IconView(.back, width: 13.5, height: 24)
                Text(L10n.Common.people).font(.lexend(14, .bold))
            }
            .foregroundStyle(theme.accent)
            .frame(minHeight: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(L10n.Profile.a11yBackTo(label: L10n.language == "de" ? L10n.Common.people : L10n.Common.people.lowercased(with: L10n.locale)))
        .accessibilityIdentifier("profile-back")
    }

    private func missing(topOffset: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Breadcrumb(title: model.breadcrumbTitle) {
                animate(reduced, Motion.page(reduced:)) { model.pop() }
            }
            Text(L10n.Profile.unavailable).font(.lexend(20, .bold))
        }
        .padding(.horizontal, 12)
        .padding(.top, topOffset + 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: Tabs and "You met at …"

    private func select(_ next: ProfileTab) {
        Haptics.tap()
        var updated = storedViews
        updated.tab = next
        model.profileViews[personId] = updated
#if os(iOS)
        ProfilePanTrace.record("profile stored tab: \(storedViews.tab.rawValue)") // i18n-ignore: debug trace
#endif
        if next != .posts && destination != nil { model.clearOwnPostTarget() }
    }

    /// "You met at …": open About me (if needed), then scroll to the We met here card.
    /// "Met at X": the event or space page when it is one on SocialHub, else the place below.
    private func openMet(_ place: MeetingPlace?) {
        if let target = model.metTarget(place) { model.openMetTarget(target) } else { showMetHere() }
    }

    private func showMetHere() {
        pendingMet = true
        if tab != .aboutMe { preferences.tab.wrappedValue = .aboutMe } else { metRequest += 1 }
    }

    private func revealMetHere(_ reader: ScrollViewProxy) {
        guard pendingMet, tab == .aboutMe else { return }
        pendingMet = false
        DispatchQueue.main.async {
            animate(reduced, Motion.page(reduced:)) { reader.scrollTo(ProfileCardsView.metHereId, anchor: .top) }
        }
    }

    // MARK: Connection menu and dialogs

    private func relationMenu(_ person: Person, trigger: CGRect, size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            OverlayBackdrop { menuOpen = false }
            ProfileRelationMenu(relation: ProfileInfo.relation(person), canRemove: true, choose: { value in
                menuOpen = false
                guard value != ProfileInfo.relation(person) else { return }
                Haptics.tap()
                model.profileSetRelation(person.id, value)
                let note = ProfileInfo.relationNote(person, relation: value)
                AccessibilityNotification.Announcement(note).post()
            }, remove: {
                menuOpen = false
                sheet = .remove
            }, catchUp: (key: person.id, name: ProfileInfo.firstName(person.name)))
            .alignmentGuide(.leading) { menu in -(min(trigger.maxX, size.width - 8) - menu.width) }
            .alignmentGuide(.top) { _ in -(trigger.maxY + 6) }
            .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topTrailing)))
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    @ViewBuilder
    private func dialogs(_ person: Person) -> some View {
        let first = ProfileInfo.firstName(person.name)
        if sheet == .meet {
            ProfileConfirmDialog(title: L10n.Profile.tellMetTitle(name: first), message: L10n.Profile.tellMetBody,
                                 confirm: "Send", onConfirm: {
                                     sheet = nil
                                     model.profileSendMeetingRequest(person.id)
                                 }, onCancel: { sheet = nil })
        } else if sheet == .pendingMeeting {
            CompactSheet(label: L10n.Chats.waitingConfirm(name: first), maxWidth: 340, onClose: { sheet = nil }) {
                Text(L10n.Chats.waitingConfirm(name: first)).font(.lexend(16, .semibold))
                if model.guest.isLive {
                    ProfileButton(title: L10n.Profile.remindMet, kind: .outline, identifier: "profile-remind-met") {
                        sheet = nil
                        model.profileRemindMeeting(person.id)
                    }
                }
                ProfileButton(title: L10n.Common.cancel, kind: .outline, identifier: "profile-cancel-met") {
                    sheet = nil
                    model.profileWithdrawMeetingRequest(person.id)
                }
            }
        } else if sheet == .remove {
            ProfileConfirmDialog(title: L10n.Profile.removeConnectionTitle(name: first),
                                 message: L10n.Profile.removeConnectionBody,
                                 confirm: L10n.Profile.removeConnection, danger: true, onConfirm: {
                                     sheet = nil
                                     model.profileRemoveConnection(person.id)
                                     AccessibilityNotification.Announcement(L10n.Profile.disconnected(name: first)).post()
                                 }, onCancel: { sheet = nil })
        } else if sheet == .share {
            ProfileShareSheet(person: person, close: { sheet = nil })
        } else if sheet == .block {
            ProfileConfirmDialog(title: ChatInfoLogic.blockQuestion(first), message: ChatInfoLogic.blockBody(first),
                                 confirm: "Block", danger: true, onConfirm: { block(person) }, onCancel: { sheet = nil })
        }
    }

    // MARK: Guest card, Block and Report (docs/specs/group-chats.md "Profiles from a group")

    /// Web ProfilePage `.guest-card`.
    private func guestCard(_ person: Person) -> some View {
        Text(GroupProfiles.guestCard(person.name))
            .font(.lexend(16))
            .foregroundStyle(theme.muted)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 12.8).padding(.horizontal, 16)
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
            .padding(.top, 12)
            .padding(.bottom, 8)
            .accessibilityIdentifier("profile-guest-card")
    }

    /// Block (or Unblock) · Report (web ProfilePage `.profile-safety`).
    private func safetyRow(_ person: Person) -> some View {
        let blocked = model.isBlocked(person.id)
        return HStack(spacing: 8) {
            Button {
                Haptics.tap()
                if blocked { unblock(person) } else { sheet = .block }
            } label: {
                Text(blocked ? "Unblock" : "Block")
                    .font(.lexend(13.6, .medium))
                    .foregroundStyle(blocked ? theme.muted : Color.hex(0xb3261e))
                    .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .disabled(safetyBusy)
            .accessibilityIdentifier(blocked ? "profile-unblock" : "profile-block")
            Text("·").font(.lexend(13.6)).foregroundStyle(theme.muted).accessibilityHidden(true)
            Button {
                Haptics.tap()
                reporting = true
            } label: {
                Text(L10n.Profile.report)
                    .font(.lexend(13.6, .medium))
                    .foregroundStyle(theme.muted)
                    .frame(minHeight: 44).contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityIdentifier("profile-report")
        }
        .padding(.top, 4)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("profile-safety")
        .coverPresentation(isPresented: Binding(get: { !RefinedDesign.isOn && reporting }, set: { reporting = $0 })) { reportDialog(person) }
    }

    private func reportDialog(_ person: Person) -> some View {
        ReportPostDialog(kind: .profile, encrypted: false, close: { reporting = false }) { reason, note in
            try await model.reportProfile(person.id, reason: reason, note: note)
            model.notify(GroupProfiles.reported)
        }
        .environment(model)
        .environment(\.theme, theme)
        .environment(\.reducedMotion, reduced)
        .presentationBackground(.clear)
    }

    private func block(_ person: Person) {
        sheet = nil
        let first = ProfileInfo.firstName(person.name)
        safetyBusy = true
        Task { @MainActor in
            defer { safetyBusy = false }
            do {
                try await model.blockFromChat(person.id)
                Haptics.success()
                model.notify(ChatInfoLogic.blocked(first))
            } catch {
                model.notify(CoreErrors.message(error, fallback: ChatInfoLogic.blockFailed))
            }
        }
    }

    private func unblock(_ person: Person) {
        let first = ProfileInfo.firstName(person.name)
        safetyBusy = true
        Task { @MainActor in
            defer { safetyBusy = false }
            do {
                try await model.unblockPerson(person.id)
                model.notify(ChatInfoLogic.unblocked(first))
            } catch {
                model.notify(CoreErrors.message(error, fallback: ChatInfoLogic.unblockFailed))
            }
        }
    }
}
