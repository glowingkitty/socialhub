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
    @Environment(\.reducedMotion) private var reduced
    let spaceId: String

    private var query: String { model.searches[.spaces] ?? "" }

    @State private var websiteInfo = false
    private enum Tab: String, CaseIterable {
        case about, events, communities
        var title: String {
            switch self {
            case .about: L10n.Profile.tabAbout
            case .events: L10n.Common.events
            case .communities: L10n.Groups.communityTab
            }
        }
    }
    @State private var tab: Tab = .about
    @State private var newCommunity = false
    @State private var editingSpace = false
    @State private var selectedCommunity: String?
    @State private var communitiesRevision = 0

    var body: some View {
        ScrollViewReader { reader in
            GatheringDetailPage(identifier: "space-detail") {
                if let space = model.space(spaceId) {
                    content(space, reader: reader)
                } else {
                    GatheringUnavailable(kind: .space)
                }
            }
        }
        .overlay {
            if newCommunity {
                CommunityCreateView(initialSpace: spaceId, close: { newCommunity = false }, created: {
                    newCommunity = false
                    selectedCommunity = $0
                    communitiesRevision += 1
                })
            } else if editingSpace, let space = model.space(spaceId) {
                SpaceEditView(space: space, close: { editingSpace = false })
            } else if let selectedCommunity {
                CommunityDetailView(id: selectedCommunity, close: { self.selectedCommunity = nil })
            }
        }
    }

    private func content(_ space: SpaceItem, reader: ScrollViewProxy) -> some View {
        VStack(spacing: 0) {
            if space.listingSource == nil || !space.image.isEmpty {
                GatheringHero(image: space.image, title: space.title, placeholderKey: "space/\(space.id)") // i18n-ignore: no words (ids, values or translated parts)
            }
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
            Text(space.rating)
                .font(.lexend(16))
                .foregroundStyle(theme.ink)
                .frame(minHeight: 24.8)
            FamiliarRow(personIds: space.visitors,
                        text: Gatherings.detailLabel(kind: .space, names: model.names(space.visitors), going: false))
                .padding(.top, 19.2)
                .padding(.bottom, 27.2)
            actions(space, reader: reader)
                .padding(.bottom, websiteInfo || model.isFiller(space: space) ? 16 : 32)
            if space.owned == true {
                Button(L10n.Spaces.editSpace) { editingSpace = true }
                    .buttonStyle(.pressable)
                    .accessibilityIdentifier("space-edit")
            }
            if !model.isFiller(space: space) { GatheringShareButton(kind: "space", id: space.id) }
            if model.isFiller(space: space) {
                DummyHint(DemoFiller.Hint.space).padding(.bottom, websiteInfo ? 16 : 32)
            }
            if websiteInfo && space.listingSource == nil {
                Text(L10n.Spaces.noWebsiteSample)
                    .font(.lexend(12))
                    .foregroundStyle(theme.muted)
                    .padding(.bottom, 16)
                    .accessibilityAddTraits(.updatesFrequently)
                    .accessibilityIdentifier("website-note")
            }
            HStack(spacing: 8) {
                ForEach(Tab.allCases, id: \.self) { item in
                    Button { tab = item } label: {
                        Text(item.title).font(.lexend(14, .medium))
                            .foregroundStyle(theme.ink)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(theme.surfaceSoft, in: Capsule())
                            .overlay(Capsule().strokeBorder(tab == item ? theme.ink : theme.line))
                    }
                    .buttonStyle(.pressable)
                    .accessibilityAddTraits(tab == item ? .isSelected : [])
                    .accessibilityIdentifier("space-tab-" + item.rawValue)
                }
            }
            .padding(.bottom, 12)
            switch tab {
            case .about:
                information(space)
            case .events:
                let events = model.catalogEvents.filter { $0.spaceId == space.id }
                VStack(alignment: .leading, spacing: 12) {
                    if events.isEmpty { Text(L10n.Spaces.noLinkedEvents).font(.lexend(14)) }
                    ForEach(events) { event in
                        Button(event.title) { model.openEvent(event.id) }
                            .buttonStyle(.pressable)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            case .communities:
                SpaceCommunitiesView(space: space.id, create: { newCommunity = true }, open: { selectedCommunity = $0 })
                    .id(communitiesRevision)
            }
        }
    }

    private func actions(_ space: SpaceItem, reader: ScrollViewProxy) -> some View {
        HStack(spacing: 11) {
            if space.listingSource == nil {
                roundAction(L10n.Spaces.website, on: false, identifier: "space-website") {
                    animate(reduced, Motion.small(reduced:)) { websiteInfo.toggle() }
                }
                .accessibilityValue(websiteInfo ? L10n.Spaces.a11yExpanded : L10n.Spaces.a11yCollapsed)
            }
            roundAction(L10n.Spaces.navigate, on: false, identifier: "space-navigate") {
                tab = .about
                Task { @MainActor in
                    await Task.yield()
                    animate(reduced, Motion.page(reduced:)) { reader.scrollTo("space-location", anchor: .center) }
                }
            }
            .accessibilityHint(L10n.Spaces.a11yShowsMap)
            roundAction(space.saved ? L10n.Spaces.saved : L10n.Spaces.save, on: space.saved, identifier: "space-save") {
                model.toggleSaved(space.id)
            }
            .disabled(model.isFiller(space: space) || (space.listingSource != nil && model.guest.active))
            .accessibilityAddTraits(space.saved ? .isSelected : [])
        }
    }

    private func roundAction(_ title: String, on: Bool, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.lexend(14, .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(on ? theme.inverse : theme.ink)
                .frame(width: 58, height: 58)
                .background(Circle().fill(on ? theme.accent : theme.surfaceStrong))
                .shadow(color: on ? theme.shadow : .clear, radius: 9, x: 0, y: 5)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(title)
        .accessibilityIdentifier(identifier)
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
            if let source = space.listingSource { CommunityListingSource(source: source, website: space.website, space: true) }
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
                    let others = model.catalogSpaces.filter { other in
                        other.id != space.id && other.communityPlaces.contains { $0.id == place.id }
                    }
                    if !others.isEmpty {
                        GatheringInfoLine(text: L10n.Spaces.alsoMeetsHere, paragraph: false)
                        ForEach(others) { community in
                            ItemButton(title: community.title, identifier: "community-at-place-\(community.id)") {
                                model.push(.space(community.id))
                            }
                        }
                    }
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
