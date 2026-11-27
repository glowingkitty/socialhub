// People: square profile cards grouped by city and relationship ("Close friends nearby ·
// Berlin", "People you've met nearby · Berlin", … "around" for other cities, then
// "Location not shared" and "Following"). Tiles share the Posts grid dimensions.
// Tiles open the person or saved contact.
//
// Web counterparts: frontend/src/lib/pages/PeoplePage.tsx, PeoplePage.css,
// frontend/src/lib/components/SectionList.tsx, SectionList.css, SectionOverview.tsx,
// PeopleGroup.tsx, ProfileCard.tsx, FilterPanel.tsx, PendingRequests.tsx, frontend/src/lib/circles.ts,
// list-groups.ts, contact-cards.ts, people-map.ts, demo-settings.ts
import SwiftUI
import SocialHubKit

struct PeopleScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.shellMetrics) private var metrics

    /// Relationship tab and interest chips of the filter panel (web page state).
    @State private var filter: CircleFilter = .all
    @State private var interests: [String] = []
    @State private var guestSignupOpen = false
    private let guestDataPreview = ProcessInfo.processInfo.arguments.contains("-SHGuestDataPreview")
    /// The guest intro (fixture guest preview, or a live guest without an account).
    private var showsIntro: Bool { GuestPreviewLabel.fixtureGuest || (model.guest.isLive && model.guest.active) }
    /// Live connections ("Your people", web PeoplePage guestContacts), matching the search.
    private var livePeople: [Person] {
        guard model.guest.isLive else { return [] }
        let query = model.searches[.people] ?? ""
        return model.state.people.filter {
            $0.id.hasPrefix(LiveMirror.personPrefix) && $0.connected && (query.isEmpty || SearchText.matches(query, $0.name, $0.handle))
        }
    }

    var body: some View {
        let result = model.peopleListing(filter: filter, interests: interests)
        let mapOn = model.hasSectionItems(.people) && model.mapMode.contains(.people)
        ZStack {
            if mapOn {
                PeopleMapView(pins: result.pins, center: model.grouper.knownCity(model.here), open: open)
                    .transition(.opacity)
            } else {
                grid(result.groups)
                    .transition(.opacity)
            }
            if model.overlay == .filter {
                filterPanel(interestOptions: result.interests, mapOn: mapOn)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomLeading)))
                    .zIndex(5)
            }
        }
        .animation(Motion.small(reduced: reduced), value: mapOn)
        .animation(Motion.small(reduced: reduced), value: model.overlay == .filter)
        .task { try? await model.guest.live?.refreshConnections() }
    }

    // MARK: Layout

    /// The list column beside an open detail pane on large screens.
    private var paneOpen: Bool { metrics.split }
    /// Web ≥ 900px: larger heading margins.
    private var largeScreen: Bool { metrics.wide || paneOpen }

    private var columns: [GridItem] {
        let inset = paneOpen ? CollectionLayout.splitGutter : CollectionLayout.gutter
        let width = CollectionLayout.width(in: metrics.contentWidth, inset: inset)
        return CollectionLayout.tracks(CollectionLayout.columns(for: width))
    }

    private func grid(_ groups: [ListGroup<PeopleEntry>]) -> some View {
        let hasGuestData = guestDataPreview || (model.guest.isLive && (!livePeople.isEmpty || !model.state.conversations.isEmpty))
        let header = showsIntro ? AnyView(GuestIntro(hasGuestData: hasGuestData) { guestSignupOpen = true }) : nil
        let yourPeople = livePeople
        return SectionScroll(identifier: "people-list", topGap: 0,
                             collectionMaxWidth: CollectionLayout.maxWidth, fullWidthHeader: header) {
            VStack(alignment: .leading, spacing: 0) {
                // One slim row; the grid starts right below it (web PendingRequests).
                if (GuestPreviewLabel.fixtureGuest || model.guest.isLive) && !model.guest.requests.isEmpty {
                    PendingRequestsRow()
                        .padding(.top, 12)
                        .padding(.bottom, -12)
                }
                if !yourPeople.isEmpty {
                    livePeopleGroup(yourPeople, first: true)
                }
                if groups.isEmpty && yourPeople.isEmpty {
                    Text("No people match. Try another name or explore Discover.")
                        .font(.lexend(14))
                        .foregroundStyle(theme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 22)
                        .accessibilityIdentifier("people-empty")
                } else {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(groups) { group in
                            groupView(group, first: yourPeople.isEmpty && group.key == groups.first?.key)
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $guestSignupOpen) {
            GuestSignupPreview { guestSignupOpen = false }
                .environment(model)
                #if os(iOS)
                .presentationDetents([.medium])
                #endif
        }
    }

    private func groupView(_ group: ListGroup<PeopleEntry>, first: Bool) -> some View {
        let top: CGFloat = largeScreen ? (first ? 30 : 46) : (first ? 22 : 34)
        let bottom: CGFloat = largeScreen ? 24 : 18
        let portrait = model.settings.profileCards == .portrait
        return VStack(alignment: .leading, spacing: 0) {
            if let heading = group.heading {
                GroupHeadingView(heading: heading)
                    .padding(.top, top)
                    .padding(.bottom, bottom)
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: CollectionLayout.gap) {
                ForEach(group.items) { entry in
                    ProfileCardButton(person: entry.person, portraitReveal: portrait) { open(entry.person.id) }
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// "Your people": live connections by username (web PeoplePage "guest-contacts").
    private func livePeopleGroup(_ people: [Person], first: Bool) -> some View {
        let portrait = model.settings.profileCards == .portrait
        return VStack(alignment: .leading, spacing: 0) {
            GroupHeadingView(heading: ListHeading(title: "Your people"))
                .padding(.top, largeScreen ? 30 : 22)
                .padding(.bottom, largeScreen ? 24 : 18)
            LazyVGrid(columns: columns, alignment: .leading, spacing: CollectionLayout.gap) {
                ForEach(people) { person in
                    ProfileCardButton(person: person, portraitReveal: portrait) { open(person.id) }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("your-people")
    }

    // MARK: Filter panel

    private func filterPanel(interestOptions: [String], mapOn: Bool) -> some View {
        FilterPanel(section: .people, sort: model.listSortBinding(for: .people), onReset: resetFilters) {
            FilterOptionGroup(hint: "View") {
                FilterChip(title: "Grid", selected: !mapOn, identifier: "people-view-grid") { setMap(false) }
                FilterChip(title: "Map", selected: mapOn, identifier: "people-view-map") { setMap(true) }
            }
            .padding(.bottom, 20)
            FilterOptionGroup(hint: "Connections") {
                ForEach(CircleFilter.allCases, id: \.self) { value in
                    FilterChip(title: value.label, selected: filter == value, identifier: "people-filter-\(value.rawValue)") {
                        filter = value
                    }
                }
            }
            .padding(.bottom, 20)
            FilterOptionGroup(legend: "Interests", note: "Match any selected interest.") {
                ForEach(interestOptions, id: \.self) { interest in
                    FilterTag(title: interest, selected: interests.contains(interest), identifier: "interest-\(interest)") {
                        toggle(interest)
                    }
                }
            }
        }
    }

    // MARK: Actions

    private func open(_ id: String) {
        let replacesPane = metrics.wide || paneOpen
        animate(reduced, Motion.page(reduced:)) { model.openPeopleCard(id, replacesPane: replacesPane) }
    }

    private func setMap(_ on: Bool) {
        animate(reduced, Motion.small(reduced:)) { model.setPeopleMap(on) }
    }

    private func toggle(_ interest: String) {
        if let index = interests.firstIndex(of: interest) {
            interests.remove(at: index)
        } else {
            interests.append(interest)
        }
    }

    private func resetFilters() {
        filter = .all
        interests = []
    }
}
