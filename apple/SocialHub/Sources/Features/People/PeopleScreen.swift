// People: square profile cards in the widening circles, one section per city ("Close friends
// nearby · Berlin", "People you've met nearby · Berlin", "Close friends in other cities ·
// Leipzig", "People you've met in other cities", then "Other people" for everyone you haven't
// met, demo filler last). Saved contacts and live connections join the same circles, then the
// public People directory (docs/specs/message-requests.md), loaded a page at a time near the end
// (DirectoryMoreView). "Wants to message you" and "These people say you've met" come first. Tiles
// share the Posts grid dimensions and open the person or saved contact.
//
// Web counterparts: frontend/src/lib/pages/PeoplePage.tsx, PeoplePage.css,
// frontend/src/lib/circle-order.ts, frontend/src/lib/demo-filler.ts,
// frontend/src/lib/components/SectionList.tsx, SectionList.css, SectionOverview.tsx,
// PeopleGroup.tsx, ProfileCard.tsx, FilterPanel.tsx, RequestCards.tsx, frontend/src/lib/circles.ts,
// list-groups.ts, contact-cards.ts, people-map.ts, demo-settings.ts, frontend/src/lib/interests.ts,
// frontend/src/lib/components/InterestFilter.tsx (the Interests group; sorting inside each circle),
// MessageRequestCards.tsx, DirectoryMore.tsx, DirectoryMore.css, frontend/src/lib/public-directory.ts
import SwiftUI
import SocialHubKit

struct PeopleScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.shellMetrics) private var metrics

    /// Relationship tab and interest chips of the filter panel (web page state), kept in the
    /// model so the filter button can count them.
    private var filter: CircleFilter { model.peopleFilter }
    private var interests: [String] { model.sectionInterests[.people] ?? [] }
    @State private var compactCards = false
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
        let result = model.peopleListing(filter: filter, interests: interests)
        let mapOn = model.hasSectionItems(.people) && model.mapMode.contains(.people)
        ZStack {
            if mapOn {
                PeopleMapView(pins: result.pins, center: model.grouper.knownCity(model.here), open: open)
                    .transition(.opacity)
            } else {
                grid(result.groups)
                    .onPeoplePinch { scale in
                        if scale <= 0.85 { compactCards = true }
                        if scale >= 1.15 && compactCards { compactCards = false }
                    }
                    .accessibilityAction(named: compactCards ? "Use larger cards" : "Use smaller cards") { compactCards.toggle() }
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
        .task(id: model.showsPublicPreview) { await model.loadPublicPreview() }
        // The public People directory for this viewer and city (a new key starts over).
        .task(id: "\(model.directoryMode?.rawValue ?? "-"):\(model.directoryNear ?? "")") { await model.loadDirectory() }
    }

    // MARK: Layout

    /// The list column beside an open detail pane on large screens.
    private var paneOpen: Bool { metrics.split }
    /// Web ≥ 900px: larger heading margins.
    private var largeScreen: Bool { metrics.wide || paneOpen }

    private var columns: [GridItem] {
        let inset = paneOpen ? CollectionLayout.splitGutter : CollectionLayout.gutter
        let width = CollectionLayout.width(in: metrics.contentWidth, inset: inset)
        return CollectionLayout.tracks(CollectionLayout.columns(for: width) * (compactCards ? 2 : 1))
    }

    private func grid(_ groups: [ListGroup<PeopleEntry>]) -> some View {
        let hasGuestData = guestDataPreview || (model.guest.isLive && (!livePeople.isEmpty || !model.state.conversations.isEmpty))
        let header = showsIntro ? AnyView(GuestIntro(hasGuestData: hasGuestData) { model.guest.signupOpen = true }) : nil
        return SectionScroll(identifier: "people-list", topGap: 0,
                             collectionMaxWidth: CollectionLayout.maxWidth, fullWidthHeader: header) {
            VStack(alignment: .leading, spacing: 0) {
                // "Wants to message you" first (docs/specs/message-requests.md; its own stack,
                // never for guests), then "These people say you've met" (docs/specs/invite-links.md):
                // one card at a time each (web MessageRequestCards, RequestCards).
                Button {
                    model.contactImportOpen = true
                } label: {
                    Text(L10n.AddContact.addYourPeople).font(.lexend(14))
                        .padding(.horizontal, 18).frame(minHeight: 44)
                        .background(theme.page, in: Capsule())
                        .overlay(Capsule().strokeBorder(theme.line))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("people-contact-import")
                .padding(.vertical, 12)
                if !showsIntro {
                    MessageRequestCardsView(requests: model.messageRequestCards, availableWidth: metrics.contentWidth)
                }
                RequestCardsView(requests: model.requestCards, availableWidth: metrics.contentWidth)
                if groups.isEmpty && !model.directoryShowsMore {
                    Text(L10n.People.noMatch)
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
                        if model.directoryShowsMore {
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
                    ProfileCardButton(person: entry.person, portraitReveal: portrait, firstNameOnly: true, compact: compactCards) { open(entry.person.id) }
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: Filter panel

    private func filterPanel(interestOptions: [String], mapOn: Bool) -> some View {
        FilterPanel(section: .people, sort: model.listSortBinding(for: .people), onReset: resetFilters) {
            FilterOptionGroup(hint: L10n.People.view) {
                FilterChip(title: L10n.People.viewGrid, selected: !mapOn, identifier: "people-view-grid") { setMap(false) }
                FilterChip(title: L10n.People.viewMap, selected: mapOn, identifier: "people-view-map") { setMap(true) }
            }
            .padding(.bottom, 20)
            FilterOptionGroup(hint: L10n.People.connections) {
                ForEach(CircleFilter.allCases, id: \.self) { value in
                    FilterChip(title: value.label, selected: filter == value, identifier: "people-filter-\(value.rawValue)",
                               audience: AudienceKind(circleFilter: value)) {
                        model.peopleFilter = value
                    }
                }
            }
            .padding(.bottom, 20)
            InterestFilterGroup(options: interestOptions, selected: model.interestsBinding(for: .people), mine: model.myInterestKeys)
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

    private func resetFilters() {
        model.resetSectionFilters(.people)
    }
}
