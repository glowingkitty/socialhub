// Space detail: photo, name, rating, "Christopher and 2 others were here", the round
// website / navigate / Save actions, description, "Come say hello" (category, address,
// hours, distance), a still map (tap opens Maps; "navigate" scrolls to it) and "Familiar
// faces". Phone: full screen under the top bar; large screens: inside the context pane.
//
// Web counterparts: frontend/src/lib/pages/SpacesPage.tsx (selected / panel-only), SpacesPage.css, frontend/src/lib/components/InterestChips.tsx,
// frontend/src/lib/components/CommunityMap.tsx (single place), frontend/src/lib/demo.ts (toggleSpace)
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
        case about, events, communities
        var title: String {
            switch self {
            case .about: L10n.Spaces.tabAbout
            case .events: L10n.Common.events
            case .communities: L10n.Groups.communityTab
            }
        }
    }
    @State private var tab: Tab = .about

    var body: some View {
        GatheringDetailPage(identifier: "space-detail") {
            if let space = model.space(spaceId) { content(space) }
            else { GatheringUnavailable(kind: .space) }
        }
        .overlay { CatalogRemovalView(presentation: $removal) }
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
            if !model.isFiller(space: space) {
                CatalogRemovalButton(target: CatalogRemovalTarget(kind: .space, id: space.id), identifier: "catalog-request-removal") {
                    removal = .form(CatalogRemovalTarget(kind: .space, id: space.id))
                }
            }
            if model.isFiller(space: space) { DummyHint(DemoFiller.Hint.space).padding(.bottom, 16) }
            ProfileSections(tabs: Tab.allCases, selected: tab, barWidth: sectionWidth, width: sectionWidth, fitTabs: true,
                            title: { $0.title }, identifier: { "space-tab-" + $0.rawValue }, select: { tab = $0 }) { section, _ in
                switch section {
                case .about:
                    information(space)
                case .events:
                    SpaceEventCards(space: space.id)
                        .id(space.id)
                case .communities:
                    SpaceCommunitiesView(space: space.id, create: {
                        if model.mayPublish(.community) { model.communitySheet = .create(space: space.id) }
                    }, open: { model.communitySheet = .detail($0) })
                    .id(model.communityRevision)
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
            CommunityMap(kind: .space, places: model.mapPlaces([space]), selectedId: space.id, mode: .still)
                .frame(height: CommunityMap.miniHeight)
                .id("space-location")
            FamiliarPeople(title: L10n.Spaces.familiarFaces, personIds: space.visitors,
                           empty: L10n.Spaces.noFamiliarVisits)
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
