// Space detail: photo, name, rating, "Christopher and 2 others were here", the round
// website / navigate / Save actions, description, "Come say hello" (category, address,
// hours, distance), a still map (tap opens Maps; "navigate" scrolls to it) and "Familiar
// faces". Phone: full screen under the top bar; large screens: inside the context pane.
//
// Web counterparts: frontend/src/lib/pages/SpacesPage.tsx (selected / panel-only), SpacesPage.css, frontend/src/lib/components/InterestChips.tsx,
// frontend/src/lib/components/CommunityMap.tsx (single place), frontend/src/lib/demo.ts (toggleSpace)
// Web counterparts: frontend/src/lib/pages/SpacesPage.tsx (space detail, tabs About, Events,
// Communities, People met here), SpaceCommunities.tsx, GatheringShare.tsx (share sheet); refined:
// SpaceOpen.tsx (RefinedSpacePage.swift).
import SwiftUI
import SocialHubKit

struct SpaceDetailScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    let spaceId: String

    private var query: String { model.searches[.spaces] ?? "" }

    @State private var removal: CatalogRemovalPresentation?
    @State private var sectionWidth: CGFloat = 340
    private enum Tab: String, CaseIterable {
        case about, events, communities, met
        var title: String {
            switch self {
            case .about: L10n.Spaces.tabAbout
            case .events: L10n.Common.events
            case .communities: L10n.Groups.communityTab
            case .met: L10n.Spaces.tabMet
            }
        }
    }
    @State private var tab: Tab = .about

    var body: some View {
        page
        .overlay { CatalogRemovalView(presentation: $removal) }
    }

    @ViewBuilder private var page: some View {
        if RefinedDesign.isOn, let space = model.space(spaceId) {
            RefinedSpacePage(space: space, query: query, removal: $removal).id(spaceId)
        } else {
            GatheringDetailPage(identifier: "space-detail") {
                if let space = model.space(spaceId) { content(space) }
                else { GatheringUnavailable(kind: .space) }
            }
        }
    }

    private func content(_ space: SpaceItem) -> some View {
        VStack(spacing: 0) {
            SpacePhotoGallery(title: space.title, photos: space.photos ?? [], api: model.publicAPI,
                              requestRemoval: { removal = .form($0) }) {
                GatheringHero(image: space.image, title: space.title, placeholderKey: "space/\(space.id)")
            }
            .id(space.id)
            if GuestPreviewLabel.enabled, model.fixtures.spaces.contains(where: { $0.id == space.id }) {
                GuestPreviewLabel()
            }
            Text(SearchHighlight.text(space.title, query: query, theme: theme))
                .font(.lexend(24, .bold))
                .multilineTextAlignment(.center)
                .foregroundStyle(theme.ink)
                .padding(.horizontal, 8)
                .padding(.vertical, 16)
                .accessibilityAddTraits(.isHeader)
            Text([space.category, space.city ?? ""].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.lexend(16)).foregroundStyle(theme.muted).multilineTextAlignment(.center)
            if !space.visitors.isEmpty {
                FamiliarRow(personIds: space.visitors,
                            text: Gatherings.detailLabel(kind: .space, names: model.names(space.visitors), going: false))
                    .padding(.top, 19.2)
            }
            actions(space)
                .padding(.vertical, 16)
            if model.isFiller(space: space) { DummyHint(DemoFiller.Hint.space).padding(.bottom, 16) }
            ProfileSections(tabs: Tab.allCases, selected: tab, barWidth: sectionWidth, width: sectionWidth, fitTabs: true,
                            title: { $0.title }, identifier: { "space-tab-" + $0.rawValue }, select: { tab = $0 }) { section, _ in
                switch section {
                case .about:
                    information(space)
                case .events:
                    VStack(alignment: .leading, spacing: 16) {
                        SpaceExplainer(icon: .events, title: L10n.Spaces.eventsTitle,
                                       text: L10n.Spaces.eventsExplainer, identifier: "space-events-explainer") {
                            ItemButton(title: L10n.Spaces.createEventHere, kind: .primary, identifier: "space-create-event") {
                                guard model.mayPublish(.event) else { return }
                                model.eventPresetSpace = space
                                model.itemSheet = .event(nil)
                            }
                        }
                        .padding(.horizontal, 16).padding(.top, 16)
                        SpaceEventCards(space: space.id)
                            .id(space.id)
                    }
                case .met:
                    SpacePeopleMetView(space: space.id)
                case .communities:
                    VStack(alignment: .leading, spacing: 16) {
                        SpaceExplainer(icon: .people, title: L10n.Spaces.communitiesTitle,
                                       text: L10n.Spaces.communitiesExplainer, identifier: "space-communities-explainer") { EmptyView() }
                            .padding(.horizontal, 16).padding(.top, 16)
                        SpaceCommunitiesView(space: space.id, create: {
                            if model.mayPublish(.community) { model.communitySheet = .create(space: space.id) }
                        }, open: { model.communitySheet = .detail($0) })
                        .id(model.communityRevision)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { sectionWidth = $0 }
    }

    private func actions(_ space: SpaceItem) -> some View {
        FlowLayout(spacing: 12, alignCenter: true) {
            NavigateAction(place: MapDestination(name: space.title, address: space.address,
                                                 latitude: space.latitude, longitude: space.longitude),
                           identifier: "space-navigate")
            GatheringRoundAction(title: space.saved ? L10n.Spaces.saved : L10n.Spaces.save,
                                 symbol: "bookmark", identifier: "space-save", selected: space.saved) {
                model.toggleSaved(space.id)
            }
            .disabled(model.isFiller(space: space) || (space.listingSource != nil && model.guest.active))
            if !model.isFiller(space: space) {
                GatheringShareButton(kind: "space", id: space.id, round: true)
            }
            if let website = space.website, let url = URL(string: website) {
                GatheringRoundAction(title: L10n.Spaces.website, symbol: "globe", identifier: "space-website") { openURL(url) }
            }
            if space.own == true && model.liveItems != nil {
                GatheringRoundAction(title: L10n.Spaces.editSpace, symbol: "pencil", identifier: "space-edit") {
                    model.itemSheet = .space(space)
                }
            }
        }
    }

    private func information(_ space: SpaceItem) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            Text(SearchHighlight.text(space.description, query: query, theme: theme))
                .font(.lexend(16))
                .lineSpacing(4.8)
                .padding(.vertical, 2.4) // half of the web's 24.8pt line height above and below
                .foregroundStyle(theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            // Its curated interest tags; yours are highlighted (compared on this device).
            InterestChipsView(items: (space.interests ?? []).map { VisibleInterest(key: $0, isPrivate: false) },
                              mine: model.myInterestKeys)
            if let source = space.listingSource {
                HStack(spacing: 5) {
                    if let url = URL(string: source.url) {
                        Link(destination: url) { Text(source.name).underline() }
                            .accessibilityLabel(L10n.Places.sourceName(name: source.name))
                            .accessibilityIdentifier("community-listing-source")
                    }
                    let credit = ListingAttribution.text(source)
                    if !credit.isEmpty {
                        Text(credit).accessibilityIdentifier("community-listing-attribution")
                    }
                }
                .font(.lexend(13)).foregroundStyle(theme.muted)
            }
            if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let hosts = [space.host, space.hostId.flatMap { model.person($0)?.name }].compactMap { $0 }
                ForEach(Array(Set(hosts)).sorted().filter { SearchText.matches(query, $0) }, id: \.self) { host in
                    Text(SearchHighlight.text(host, query: query, theme: theme))
                        .font(.lexend(16)).foregroundStyle(theme.ink)
                }
            }
            GatheringInfoBox {
                GatheringInfoLine(text: L10n.Spaces.comeSayHello, paragraph: false)
                Text(SearchHighlight.text(space.category, query: query, theme: theme))
                    .font(.lexend(16, .bold))
                    .foregroundStyle(theme.ink)
                ForEach(space.communityPlaces) { place in
                    GatheringInfoLine(text: place.address, query: query)
                }
                if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   let city = space.city, SearchText.matches(query, city), !SearchText.matches(query, space.address) {
                    GatheringInfoLine(text: city, query: query)
                }
                GatheringInfoLine(text: space.hours)
                Text(space.distance).font(.lexend(12.8)).foregroundStyle(theme.muted)
            }
            FamiliarPeople(title: L10n.Spaces.familiarFaces, personIds: space.visitors,
                           empty: L10n.Spaces.noFamiliarVisits)
            CommunityMap(kind: .space, places: model.mapPlaces([space]), selectedId: space.id, mode: .still)
                .frame(height: CommunityMap.miniHeight)
                .id("space-location")
            // The very end of About: a small muted link, not part of the page's first screen.
            if !model.isFiller(space: space) {
                CatalogRemovalButton(target: CatalogRemovalTarget(kind: .space, id: space.id), identifier: "catalog-request-removal", subtle: true) {
                    removal = .form(CatalogRemovalTarget(kind: .space, id: space.id))
                }
                .frame(maxWidth: .infinity, alignment: .center)
            }
        }
    }
}


private struct SpaceEventCards: View {
    @Environment(AppModel.self) private var model
    let space: String
    @State private var events: [EventItem]?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let error { Text(error).font(.lexend(14)) }
            if let events {
                if events.isEmpty { Text(L10n.Spaces.noLinkedEvents).font(.lexend(14)) }
                ForEach(events) { event in
                    Button { model.openSimilarEvent(event) } label: {
                        GatheringCard(card: model.gatheringCard(event))
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(L10n.Events.viewTitle(title: event.title))
                    .accessibilityIdentifier("space-event-" + event.id)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: space) {
            do {
                let found = try await model.events(at: space)
                if !Task.isCancelled { events = found }
            } catch {
                if !Task.isCancelled { self.error = CoreErrors.message(error) }
            }
        }
    }
}

/// An explainer card with an icon heading (web SpacesPage `.space-explainer`): what the tab is
/// for, and the one button that starts it.
private struct SpaceExplainer<Action: View>: View {
    @Environment(\.theme) private var theme
    let icon: ShIcon
    let title: String
    let text: String
    let identifier: String
    @ViewBuilder var action: () -> Action

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                IconView(icon, size: 20).foregroundStyle(theme.ink).accessibilityHidden(true)
                Text(title).font(.lexend(16, .bold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
            }
            Text(text).font(.lexend(14.4)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            action()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }
}

/// "People met here": everyone you met at this space, read from this device's encrypted contacts
/// and meeting records and filtered here; only you see it and nothing is sent anywhere.
struct SpacePeopleMetView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let space: String
    /// Inside a section of the refined page.
    var opened = false

    var body: some View {
        let eventSpaces = Dictionary(model.catalogEvents.map { ($0.id, $0.spaceId) }, uniquingKeysWith: { first, _ in first })
        let met = PeopleMetHere.entries(space: space, eventSpaces: eventSpaces,
                                        people: model.shownPeople, contacts: model.state.contacts)
        VStack(alignment: .leading, spacing: 12) {
            if opened {
                RefinedSectionHeader(icon: .mapPinned, title: L10n.Spaces.metTitle)
            } else {
                HStack(spacing: 8) {
                    IconView(.people, size: 20).foregroundStyle(theme.ink).accessibilityHidden(true)
                    Text(L10n.Spaces.metTitle).font(.lexend(16, .bold)).foregroundStyle(theme.ink)
                        .accessibilityAddTraits(.isHeader)
                }
            }
            if met.isEmpty {
                Text(L10n.Spaces.metEmpty).font(.lexend(14.4)).foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("space-met-empty")
            } else {
                Text(L10n.Spaces.metNote).font(.lexend(14.4)).foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("space-met-note")
                VStack(spacing: 8) {
                    ForEach(met) { entry in row(entry) }
                }
            }
        }
        .padding(opened ? 0 : 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("space-met")
    }

    private func row(_ entry: PeopleMetHere.Entry) -> some View {
        Button {
            animate(reduced, Motion.page(reduced:)) { model.push(.person(entry.id)) }
        } label: {
            HStack(spacing: 12) {
                Avatar(path: entry.avatar, size: 40, id: entry.id, name: entry.name)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.name).font(.lexend(16, .semibold)).foregroundStyle(theme.ink)
                    if !entry.when.isEmpty {
                        Text(entry.when).font(.lexend(12.8)).foregroundStyle(theme.muted)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: opened ? 30 : 14, style: .continuous).fill(theme.surfaceSoft))
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("space-met-" + entry.id)
    }
}
