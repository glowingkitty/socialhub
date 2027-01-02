// People: square profile cards in the widening circles, one section per city ("Close friends
// nearby · Berlin", "People you've met nearby · Berlin", "Close friends in other cities ·
// Leipzig", "People you've met in other cities", then "Other people" for everyone you haven't
// met, demo filler last). Saved contacts and live connections join the same circles, then the
// public People directory (docs/specs/message-requests.md), loaded a page at a time near the end
// (DirectoryMoreView). The one request stack ("Wants to message you" and "Says you've met", PeopleRequestsView) comes first. Tiles
// share the Posts grid dimensions and open the person or saved contact.
//
// Web counterparts: frontend/src/lib/pages/PeoplePage.tsx, PeoplePage.css,
// frontend/src/lib/circle-order.ts, frontend/src/lib/demo-filler.ts,
// frontend/src/lib/components/SectionList.tsx, SectionList.css, SectionOverview.tsx,
// PeopleGroup.tsx, ProfileCard.tsx, FilterPanel.tsx, RequestCards.tsx, frontend/src/lib/circles.ts,
// list-groups.ts, contact-cards.ts, people-map.ts, demo-settings.ts, frontend/src/lib/interests.ts,
// frontend/src/lib/components/InterestFilter.tsx (the Interests group; sorting inside each circle),
// PeopleRequests.tsx, DirectoryMore.tsx, DirectoryMore.css, frontend/src/lib/public-directory.ts
import SwiftUI
import SocialHubKit

struct PeopleScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.shellMetrics) private var metrics

    @State private var locationFilter: MapLocationFilter?
    @State private var compactCards = false
    /// "Shown around …" panel (PeopleLocationView) and the pull that reveals it.
    @State private var locationOpen = false
    @State private var pull: CGFloat = 0
    private let guestDataPreview = ProcessInfo.processInfo.arguments.contains("-SHGuestDataPreview")
    /// The guest intro (fixture guest preview, or a live guest without an account).
    private var showsIntro: Bool { GuestPreviewLabel.fixtureGuest || (model.guest.isLive && model.guest.active) }
    /// Live connections (web PeoplePage guestContacts), matching the search; they are listed in
    /// the circles with everyone else (`peopleListing`).
    private var livePeople: [Person] {
        guard model.guest.isLive else { return [] }
        let query = model.searches[.people] ?? ""
        return model.state.people.filter {
            $0.id.hasPrefix(LiveMirror.personPrefix) && $0.connected && (query.isEmpty || SearchText.matches(query, $0.name, $0.handle))
        }
    }

    var body: some View {
        let result = model.peopleListing(filter: model.peopleFilter, interests: model.activePeopleInterests)
        let mapOn = model.hasSectionItems(.people) && model.mapMode.contains(.people)
        ZStack {
            if mapOn {
                PeopleMapView(pins: result.pins, center: model.grouper.knownCity(model.here), open: open) { filter in
                    locationFilter = filter
                    model.mapMode.remove(.people)
                }
                    .transition(.opacity)
            } else {
                let groups = locationFilter.map { filter in
                    result.groups.compactMap { group -> ListGroup<PeopleEntry>? in
                        var filtered = group
                        filtered.items = group.items.filter { filter.ids.contains($0.person.id) }
                        return filtered.items.isEmpty ? nil : filtered
                    }
                } ?? result.groups
                grid(groups)
                    .onPeoplePinch { scale in
                        if scale <= 0.85 { compactCards = true }
                        if scale >= 1.15 && compactCards { compactCards = false }
                    }
                    .accessibilityAction(named: compactCards ? "Use larger cards" : "Use smaller cards") { compactCards.toggle() }
                    .transition(.opacity)
            }

        }
        .animation(Motion.small(reduced: reduced), value: mapOn)
        .task { try? await model.guest.live?.refreshConnections() }
        // Count the visit and remember what it showed (this device only; PeopleDiscoveryStore).
        .onChange(of: result.shownNewPeople, initial: true) {
            model.peopleDiscovery.listed(shown: result.shownNewPeople, hasList: !result.groups.isEmpty)
        }
        .task(id: model.showsPublicPreview) { await model.loadPublicPreview() }
        // The public People directory for this viewer and city (a new key starts over).
        .task(id: "\(model.directoryMode?.rawValue ?? "-"):\(model.guest.live?.isSignedIn == true):\(model.directoryNear ?? "")") { await model.loadDirectory() }
    }

    // MARK: Layout

    /// The list column beside an open detail pane on large screens.
    private var paneOpen: Bool { metrics.split }
    /// Web ≥ 900px: larger heading margins.
    private var largeScreen: Bool { metrics.wide || paneOpen }

    private var refinedGutter: CGFloat? {
        guard RefinedDesign.isOn else { return nil }
        return largeScreen || metrics.contentWidth >= 700 ? 24 : 16
    }

    private var columns: [GridItem] {
        let inset = refinedGutter ?? (paneOpen ? CollectionLayout.splitGutter : CollectionLayout.gutter)
        let width = CollectionLayout.width(in: metrics.contentWidth, inset: inset)
        return CollectionLayout.tracks(CollectionLayout.columns(for: width) * (compactCards ? 2 : 1))
    }

    private func grid(_ groups: [ListGroup<PeopleEntry>]) -> some View {
        let hasGuestData = guestDataPreview || (model.guest.isLive && (!livePeople.isEmpty || !model.state.conversations.isEmpty))
        let header = showsIntro && locationFilter == nil ? AnyView(GuestIntro(hasGuestData: hasGuestData) { model.guest.signupOpen = true }) : nil
        return SectionScroll(identifier: "people-list", topGap: 0,
                             collectionMaxWidth: CollectionLayout.maxWidth, fullWidthHeader: header,
                             pullChanged: showsIntro ? nil : { pull = $0 },
                             onPull: showsIntro ? nil : { if RefinedDesign.isOn { model.peopleWhereOpen = true } else { locationOpen = true } },
                             pullThreshold: RefinedDesign.isOn ? 136 : 72, gutter: refinedGutter) {
            VStack(alignment: .leading, spacing: 0) {
                // Where you are shown: the very top, above requests and captions (people-location.md).
                if let locationFilter {
                    MapLocationFilterChip(filter: locationFilter) { self.locationFilter = nil }
                        .padding(.top, TopBar.height)
                }
                // Check-ins: at the very top, above the location line (docs/specs/check-ins.md).
                if locationFilter == nil && !showsIntro && (model.searches[.people] ?? "").isEmpty {
                    PeopleCheckinsView(columns: columns, open: open)
                }
                if locationFilter == nil && !showsIntro && (model.searches[.people] ?? "").isEmpty && model.peopleFilter != .discover {
                    if RefinedDesign.isOn { PeopleWherePill() } else { PeopleLocationView(open: $locationOpen, pull: pull) }
                }
                // One request stack (docs/specs/message-requests.md "One request stack"): "Wants to
                // message you" (never for guests) and "Says you've met" (docs/specs/invite-links.md),
                // one card at a time with "1 of N" (web PeopleRequests).
                if locationFilter == nil {
                    PeopleRequestsView(messages: showsIntro ? [] : model.messageRequestCards, meet: model.requestCards,
                                       availableWidth: metrics.contentWidth)
                }
                if groups.isEmpty && (locationFilter != nil || !model.directoryShowsMore) {
                    Text((model.searches[.people] ?? "").isEmpty && model.peopleFilter == .all && model.activePeopleInterests.isEmpty && locationFilter == nil
                         ? L10n.People.emptyNone : L10n.People.noMatch)
                        .font(.lexend(14))
                        .foregroundStyle(theme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 22)
                        .accessibilityIdentifier("people-empty")
                } else {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(groups) { group in
                            groupView(group, first: group.key == groups.first?.key)
                        }
                        // The directory's next page loads as this comes near the screen.
                        if locationFilter == nil && model.directoryShowsMore {
                            DirectoryMoreView(loading: model.directory.loading, failed: model.directory.failed,
                                              empty: model.directory.people.isEmpty, columns: columns) {
                                Task { await model.loadDirectory(more: !model.directory.people.isEmpty && !model.directory.failed) }
                            }
                            .padding(.top, 8)
                        }
                    }
                }
            }
        }

    }

    @ViewBuilder private func groupView(_ group: ListGroup<PeopleEntry>, first: Bool) -> some View {
        if RefinedDesign.isOn { refinedGroup(group, first: first) } else { currentGroup(group, first: first) }
    }

    /// Icon, kicker and name above the cards; what a search finds is one group of its own.
    private func refinedGroup(_ group: ListGroup<PeopleEntry>, first: Bool) -> some View {
        let query = (model.searches[.people] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let results = group.key == "discover" && !query.isEmpty
        let large = metrics.contentWidth >= 700
        let gap: CGFloat = large ? 14 : CollectionLayout.gap
        let grid = columns.map { _ in GridItem(.flexible(), spacing: gap, alignment: .top) }
        return VStack(alignment: .leading, spacing: 0) {
            if let heading = group.heading {
                RefinedSectionHeader(icon: RefinedIcons.groupIcon(key: results ? "results" : group.key),
                                     title: results ? L10n.People.resultsQuery(query: query) : heading.title,
                                     kicker: results ? L10n.People.resultsFor : heading.kicker)
                    .padding(.bottom, large ? 14 : 12)
            }
            LazyVGrid(columns: grid, alignment: .leading, spacing: gap) { cards(group) }
        }
        .padding(.top, first ? 0 : large ? 30 : 24)
        .accessibilityElement(children: .contain)
    }

    private func cards(_ group: ListGroup<PeopleEntry>) -> some View {
        ForEach(group.items) { entry in
            ProfileCardButton(person: entry.person, portraitReveal: model.settings.profileCards == .portrait, firstNameOnly: true,
                              compact: compactCards, note: model.scanNote(cardId: entry.person.id)) { open(entry.person.id) }
        }
    }

    private func currentGroup(_ group: ListGroup<PeopleEntry>, first: Bool) -> some View {
        let top: CGFloat = largeScreen ? (first ? 30 : 46) : (first ? 22 : 34)
        let bottom: CGFloat = largeScreen ? 24 : 18
        return VStack(alignment: .leading, spacing: 0) {
            if let heading = group.heading {
                GroupHeadingView(heading: heading)
                    .padding(.top, top)
                    .padding(.bottom, bottom)
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: CollectionLayout.gap) { cards(group) }
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: Actions

    private func open(_ id: String) {
        let replacesPane = metrics.wide || paneOpen
        animate(reduced, Motion.page(reduced:)) { model.openPeopleCard(id, replacesPane: replacesPane) }
    }

}
