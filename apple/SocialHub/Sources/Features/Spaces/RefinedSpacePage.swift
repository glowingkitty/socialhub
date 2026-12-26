// An opened space in the refined design: its pictures reach the edges of the page and fade into their
// colour, then name, stars, opening hours and three buttons, then the sections one can swipe through.
//
// Web counterparts: frontend/src/lib/components/SpaceOpen.tsx, frontend/src/lib/pages/SpacesPage.tsx (`eventsSection`)
import SwiftUI
import SocialHubKit

struct RefinedSpacePage: View {
    @Environment(AppModel.self) private var model
    let space: SpaceItem
    let query: String
    @Binding var removal: CatalogRemovalPresentation?
    @State private var look: PictureLook?
    @State private var section = SpaceSection.events

    private var photos: [SpacePhoto] { DemoMediaMode.catalogPhotosOff ? [] : space.photos ?? [] }

    var body: some View {
        let pictures = model.gatheringPictures(space)
        let sections = SpaceSection.of(photos: !photos.isEmpty)
        OpenedPage(identifier: "space-detail", tint: look?.tint ?? pictures.type.colour) { frame, colours in
            VStack(spacing: 0) {
                SpacePictures(space: space, photos: photos, pictures: pictures, layout: frame,
                              look: { look = $0 }, open: { section = .pictures })
                SpaceHead(space: space, query: query, colours: colours, openHours: { section = .about })
                    .frame(width: frame.width)
                ProfileSections(tabs: sections, selected: section, barWidth: frame.width, width: frame.width,
                                icon: { $0.icon }, title: { $0.title }, identifier: { "space-tab-" + $0.rawValue },
                                select: { section = $0 }) { shown, _ in
                    OpenedSection(layout: frame) { content(shown, frame: frame) }
                }
            }
        }
    }

    @ViewBuilder private func content(_ shown: SpaceSection, frame: OpenedFrame) -> some View {
        switch shown {
        case .events:
            SpaceEvents(space: space, wide: frame.wide)
        case .about:
            SpaceAbout(space: space, query: query, removal: $removal)
        case .people:
            OpenedBlock(icon: .users, title: L10n.Spaces.familiarFaces) {
                if space.visitors.isEmpty { OpenedNote(text: L10n.Spaces.noFamiliarVisits) } else { OpenedPeople(ids: space.visitors) }
            }
            SpacePeopleMetView(space: space.id, opened: true)
        case .pictures:
            PictureMosaic(photos: photos, title: space.title)
            PictureCredits(photos: photos) { removal = .form($0) }
        case .communities:
            SpaceCommunitiesView(space: space.id, create: {
                if model.mayPublish(.community) { model.communitySheet = .create(space: space.id) }
            }, open: { model.communitySheet = .detail($0) }, inset: 0)
            .id(model.communityRevision)
            OpenedExplainer(text: L10n.Spaces.communitiesExplainer, identifier: "space-communities-explainer") { EmptyView() }
        }
    }
}

/// Edge to edge, up behind the status bar. Several pictures open the section with all of them.
private struct SpacePictures: View {
    @Environment(AppModel.self) private var model
    let space: SpaceItem
    let photos: [SpacePhoto]
    let pictures: GatheringPictures
    let layout: OpenedFrame
    let look: (PictureLook?) -> Void
    let open: () -> Void

    private var height: CGFloat { (layout.wide ? 300 : 256) + layout.safeTop }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if photos.count > 1 {
                Button(action: open) {
                    PictureMosaic(photos: Array(photos.prefix(3)), title: space.title, height: height, spacing: 4, radius: 0).mask { fade }
                }
                .buttonStyle(.pressableFlat)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(L10n.Events.sectionPictures), \(photos.count)") // i18n-ignore: translated parts
                .accessibilityAddTraits(.isButton)
                .accessibilityAction(.default, open)
                .accessibilityIdentifier("space-pictures")
                count
                // The page takes its colour from the first one.
                GatheringPicture(pictures: pictures, thumbnail: false, onLook: look)
                    .frame(width: 1, height: 1).opacity(0.01).accessibilityHidden(true).allowsHitTesting(false)
            } else {
                GatheringPicture(pictures: pictures, thumbnail: false, creditCorner: .bottomTrailing, onLook: look).mask { fade }
            }
        }
        .frame(width: layout.width, height: height)
        .padding(.top, -layout.safeTop)
    }

    private var count: some View {
        HStack(spacing: 6) {
            RefinedIcon(.image, size: 16)
            Text(verbatim: "\(photos.count)").font(.lexend(14, .semibold))
        }
        .foregroundStyle(.white)
        .padding(.leading, 10)
        .padding(.trailing, 13)
        .frame(minHeight: 34)
        .background(Color.rgba(0x100e0e99), in: Capsule())
        .padding(.trailing, 14)
        .padding(.bottom, 30)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var fade: some View {
        VStack(spacing: 0) {
            Color.black
            LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 100)
        }
    }
}

/// Name, stars, opening hours, and navigate (or the pencil), save, share.
private struct SpaceHead: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let space: SpaceItem
    let query: String
    let colours: OpenedColours
    let openHours: () -> Void

    private var sample: Bool { model.isFiller(space: space) }
    private var distance: String? { SpaceFacts.distance(space.distance) }

    var body: some View {
        VStack(spacing: 20) {
            VStack(spacing: 12) {
                Text(SearchHighlight.text(space.title, query: query, theme: theme))
                    .font(.lexend(28, .semibold, relativeTo: .title))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("space-title")
                if GuestPreviewLabel.enabled, model.fixtures.spaces.contains(where: { $0.id == space.id }) { GuestPreviewLabel() }
                rating
            }
            .frame(maxWidth: 640)
            SpaceHoursCard(hours: space.hours, colours: colours, open: openHours)
            OpenedActions { leading } main: { save } trailing: {
                if !sample { GatheringShareButton(kind: "space", id: space.id, inRow: true) }
            }
            if sample { DummyHint(DemoFiller.Hint.space) }
        }
        .padding(.top, 6)
        .padding(.bottom, 14)
        .padding(.horizontal, RefinedTokens.gutter)
    }

    private var rating: some View {
        let stars = SpaceFacts.stars(space.rating)
        let about = OpenedFacts.about(space)
        let separator = stars != nil && !about.isEmpty ? "· " : ""
        return HStack(spacing: 6) {
            if let stars {
                RefinedIcon(.star, size: 16, filled: true).foregroundStyle(theme.accent)
                Text(stars).font(RefinedText.bodyStrong)
            }
            Text(SearchHighlight.text(separator + about, query: query, theme: theme))
                .font(RefinedText.body).foregroundStyle(colours.soft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("space-rating")
    }

    /// Your own space has its pencil where your own event has it; the map card in About still navigates.
    @ViewBuilder private var leading: some View {
        if space.own == true && model.liveItems != nil {
            RefinedRoundButton(icon: .pencil, label: L10n.Spaces.editSpace, tone: .soft, size: RefinedTokens.actionButton, iconSize: 26,
                               identifier: "space-edit") { model.itemSheet = .space(space) }
        } else {
            OpenedNavigateButton(place: space.destination, distance: distance, identifier: "space-navigate")
        }
    }

    private var save: some View {
        RefinedMainButton(title: space.saved ? L10n.Spaces.saved : L10n.Spaces.save, icon: .bookmark, iconFilled: space.saved,
                          chosen: space.saved, identifier: "space-save") { model.toggleSaved(space.id) }
            .disabled(sample || (space.listingSource != nil && model.guest.active))
    }
}

private extension SpaceItem {
    var destination: MapDestination {
        MapDestination(name: title, address: address.isEmpty ? title : address, latitude: latitude, longitude: longitude)
    }
}

/// What happens here: the events as cards, then how to add one.
private struct SpaceEvents: View {
    @Environment(AppModel.self) private var model
    let space: SpaceItem
    let wide: Bool
    @State private var events: [EventItem]?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let events, !events.isEmpty {
                OpenedCards(sources: events.map { .event($0) }, wide: wide) { source in
                    if case .event(let event) = source { model.openSimilarEvent(event) }
                }
            }
            if let error { OpenedNote(text: error) }
            if events?.isEmpty == true { OpenedNote(text: L10n.Spaces.noLinkedEvents) }
            OpenedExplainer(text: L10n.Spaces.eventsExplainer, identifier: "space-events-explainer") {
                if !model.isFiller(space: space) {
                    RefinedMainButton(title: L10n.Spaces.createEventHere, icon: .plus, maxWidth: 320, height: 52,
                                      identifier: "space-create-event", action: create)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: space.id) { await load() }
    }

    private func create() {
        guard model.mayPublish(.event) else { return }
        model.eventPresetSpace = space
        model.itemSheet = .event(nil)
    }

    private func load() async {
        do {
            let found = try await model.events(at: space.id)
            if !Task.isCancelled { events = found; error = nil }
        } catch {
            if !Task.isCancelled { self.error = CoreErrors.message(error) }
        }
    }
}

private struct SpaceAbout: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    let space: SpaceItem
    let query: String
    @Binding var removal: CatalogRemovalPresentation?

    var body: some View {
        if let interests = space.interests, !interests.isEmpty {
            OpenedBlock(icon: .tag, title: L10n.Interests.tags) {
                InterestChipsView(items: interests.map { VisibleInterest(key: $0, isPrivate: false) }, mine: model.myInterestKeys)
            }
        }
        if !space.description.isEmpty {
            OpenedBlock(icon: .text, title: L10n.Events.fieldDescription) {
                OpenedText(text: space.description, query: query, found: model.foundHosts(space.host, id: space.hostId, query: query))
            }
        }
        if !space.hours.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            OpenedBlock(icon: .clock, title: L10n.Spaces.openingHours) { SpaceHoursList(hours: space.hours) }
        }
        place
        if let website = space.website, let url = URL(string: website) {
            Button { openURL(url) } label: { OpenedPill(icon: .globe, title: L10n.Spaces.website) }
                .buttonStyle(.pressableFlat)
                .accessibilityAddTraits(.isLink)
                .accessibilityIdentifier("space-website")
        }
        if let source = space.listingSource { listing(source) }
        if !model.isFiller(space: space) {
            CatalogRemovalButton(target: CatalogRemovalTarget(kind: .space, id: space.id), identifier: "catalog-request-removal", subtle: true) {
                removal = .form(CatalogRemovalTarget(kind: .space, id: space.id))
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private var place: some View {
        let places = space.communityPlaces
        let address = places.first?.address ?? space.address
        if !address.isEmpty {
            OpenedBlock(icon: .mapPin, title: L10n.Places.kindPlace) {
                OpenedMapCard(kind: .space, places: mapped, address: address, distance: SpaceFacts.distance(space.distance), query: query,
                              fill: theme.surface, destination: space.destination, navigateIdentifier: "space-place-navigate")
                ForEach(Array(places.dropFirst())) { other in OpenedText(text: other.address, query: query) }
            }
        }
    }

    private var mapped: [MapPlace] {
        space.latitude != nil || space.live != true ? model.mapPlaces([space]) : []
    }

    private func listing(_ source: ListingSource) -> some View {
        let credit = ListingAttribution.text(source)
        return VStack(alignment: .leading, spacing: 4) {
            if let url = URL(string: source.url) {
                Link(destination: url) { Text(source.name).underline() }
                    .accessibilityLabel(L10n.Places.sourceName(name: source.name))
                    .accessibilityIdentifier("community-listing-source")
            }
            if !credit.isEmpty { Text(credit).accessibilityIdentifier("community-listing-attribution") }
        }
        .font(RefinedText.small)
        .foregroundStyle(theme.muted)
    }
}
