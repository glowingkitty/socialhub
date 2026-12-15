// The shared Events/Spaces overview: the mini map at the top of the list (under the top bar,
// full bleed), grouped cards below ("Events nearby · Berlin"), the full-screen map when the
// map/list button (or a tap on the mini map) expands it, and the section's filter panel.
//
// Web counterparts: frontend/src/lib/components/SectionOverview.tsx, SectionOverview.css,
// SectionList.tsx, SectionList.css, frontend/src/lib/map-expand.ts (slot → full screen reveal),
// frontend/src/lib/pages/EventsPage.tsx/.css and SpacesPage.tsx/.css (list, cards, filters),
// frontend/src/lib/components/InterestFilter.tsx (the Interests group of the filter panel)
import SwiftUI
import SocialHubKit

/// One card of a list. It is built only when its row comes on screen.
struct GatheringEntry: Identifiable {
    let id: String
    let card: () -> GatheringCardModel
}

/// One list section: an optional two-line heading and its cards.
struct GatheringGroup: Identifiable {
    let id: String
    let heading: ListHeading?
    let cards: [GatheringEntry]
}

/// Kit groups → view groups (cards built by the screen).
func makeGatheringGroups<T: Identifiable>(_ groups: [ListGroup<T>], card: @escaping (T) -> GatheringCardModel) -> [GatheringGroup]
    where T.ID == String {
    groups.map { group in
        GatheringGroup(id: group.key, heading: group.heading,
                       cards: group.items.map { item in GatheringEntry(id: item.id) { card(item) } })
    }
}

struct GatheringOverview: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.shellMetrics) private var metrics
    @Environment(\.sectionViewOptionsScroll) private var collapseViewOptions

    let section: AppSection
    let kind: GatheringKind
    /// The map shows the filtered places, like the list.
    let places: [MapPlace]
    let groups: [GatheringGroup]
    let emptyText: String
    /// Filter panel: the "only mine" chip labels ("All events"/"Going", "All spaces"/"Saved").
    let filterLabels: (all: String, mine: String)
    @Binding var onlyMine: Bool
    @Binding var sort: ListSort
    /// The Interests group: every tag the section's items carry, and the selection.
    var interestOptions: [String] = []
    var interests: Binding<[String]> = .constant([])
    /// Events: the third filter "Interested" (web EventsPage filters).
    var interested: Binding<Bool>? = nil
    /// Shown above the list (event notices).
    var banner: AnyView? = nil
    var locationFilter: Binding<MapLocationFilter?> = .constant(nil)

    private var expanded: Bool { model.hasSectionItems(section) && model.mapMode.contains(section) }
    /// The detail open in the context pane stays highlighted on the map.
    private var openId: String {
        switch model.topRoute {
        case .event(let id)?: return kind == .event ? id : ""
        case .space(let id)?: return kind == .space ? id : ""
        default: return ""
        }
    }
    private var large: Bool { metrics.wide }
    private var mapHeight: CGFloat { large ? CommunityMap.wideMiniHeight : CommunityMap.miniHeight }
    private var search: Binding<String> {
        Binding(get: { model.searches[section] ?? "" }, set: { model.searches[section] = $0 })
    }

    private var results: GatheringResults {
        GatheringResults(kind: kind, places: places, groups: groups,
                         emptyText: emptyText, selectedId: openId, center: model.hereCenter,
                         large: large, horizontalInset: metrics.split ? CollectionLayout.splitGutter : CollectionLayout.gutter, banner: banner, onSelect: openDetail, onExpand: expand,
                         locationFilter: locationFilter.wrappedValue,
                         onClearLocation: { locationFilter.wrappedValue = nil },
                         onOpenCluster: { filter in
                             locationFilter.wrappedValue = filter
                             model.mapMode.remove(section)
                         })
    }

    var body: some View {
        GeometryReader { proxy in
            let safeTop = proxy.safeAreaInsets.top
            ZStack(alignment: .top) {
                ScrollViewReader { reader in
                    ScrollView {
                        results.list(topInset: safeTop, expanded: expanded, showMap: locationFilter.wrappedValue == nil)
                            .padding(.bottom, metrics.bottomInset)
                            .id("gathering-list-top")
                    }
                    .onChange(of: locationFilter.wrappedValue) { _, filter in
                        if filter != nil { reader.scrollTo("gathering-list-top", anchor: .top) }
                    }
                }
                .scrollsToTopOnTabReselection()
                .collapsesViewOptions(onCollapse: collapseViewOptions)
                .scrollIndicators(.hidden)
                .ignoresSafeArea(edges: .top)
                .accessibilityIdentifier("\(section.rawValue)-list")
                if expanded {
                    results.fullMap
                        .ignoresSafeArea()
                        .transition(revealTransition(slot: mapHeight + safeTop, total: proxy.size.height + safeTop + proxy.safeAreaInsets.bottom))
                        .zIndex(1)
                }
                if model.overlay == .filter {
                    GatheringFilterPanel(section: section, labels: filterLabels, onlyMine: $onlyMine,
                                         sort: $sort, searchText: search, interested: interested,
                                         interestOptions: interestOptions, interests: interests, onClose: { model.overlay = .none })
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomLeading)))
                        .zIndex(2)
                }
            }
            .animation(Motion.page(reduced: reduced), value: expanded)
        }
    }

    private func openDetail(_ id: String) {
        let route: Route = kind == .event ? .event(id) : .space(id)
        animate(reduced, Motion.page(reduced:)) {
            // A tap on the full map opens the detail over it; the map stays for the way back.
            if model.topRoute != nil { model.show(route) } else { model.push(route) }
        }
    }

    private func expand() {
        animate(reduced, Motion.page(reduced:)) { _ = model.mapMode.insert(section) }
    }

    /// The map grows from its slot at the top of the list to the whole screen.
    private func revealTransition(slot: CGFloat, total: CGFloat) -> AnyTransition {
        if reduced { return .opacity }
        let fraction = min(max(slot / max(total, 1), 0), 1)
        return .modifier(active: MapRevealClip(progress: fraction), identity: MapRevealClip(progress: 1))
    }
}

/// Maps and grouped cards shared by section screens and the Events tab in profiles.
struct GatheringResults {
    let kind: GatheringKind
    let places: [MapPlace]
    let groups: [GatheringGroup]
    let emptyText: String
    var selectedId = ""
    let center: GeoPoint?
    let large: Bool
    var cardColumns: Int? = nil
    var horizontalInset = CollectionLayout.gutter
    var banner: AnyView? = nil
    let onSelect: (String) -> Void
    let onExpand: () -> Void
    var locationFilter: MapLocationFilter? = nil
    var onClearLocation: () -> Void = {}
    var onOpenCluster: ((MapLocationFilter) -> Void)? = nil


    var fullMap: some View {
        CommunityMap(kind: kind, places: places, selectedId: selectedId, mode: .full,
                     center: center, onSelect: onSelect, onOpenCluster: onOpenCluster)
    }

    func list(topInset: CGFloat = 0, expanded: Bool = false, embedded: Bool = false, showMap: Bool = true) -> some View {
        let mapHeight = large && !embedded ? CommunityMap.wideMiniHeight : CommunityMap.miniHeight
        return VStack(spacing: 0) {
            if showMap && !expanded {
                CommunityMap(kind: kind, places: places, selectedId: selectedId, mode: .mini,
                             center: center, topInset: topInset, onSelect: onSelect, onExpand: onExpand, onOpenCluster: onOpenCluster)
                    .onPinchOpen { if !expanded { onExpand() } }
                    .frame(height: mapHeight + topInset)
                    .clipShape(RoundedRectangle(cornerRadius: embedded ? 16 : 0))
                    .transition(.identity)
            } else {
                Color.clear.frame(height: (showMap ? mapHeight : 0) + topInset)
            }
            if let locationFilter, !expanded {
                MapLocationFilterChip(filter: locationFilter, clear: onClearLocation)
                    .padding(.top, embedded ? 10 : TopBar.height)
                    .padding(.horizontal, embedded ? 0 : horizontalInset)
                    .frame(maxWidth: CollectionLayout.maxWidth, alignment: .leading)
                    .frame(maxWidth: .infinity)
            }
            if let banner {
                banner
                    .padding(.top, 14)
                    .frame(maxWidth: CollectionLayout.maxWidth)
                    .padding(.horizontal, embedded ? 0 : horizontalInset)
                    .frame(maxWidth: .infinity)
            }
            GatheringGroupList(groups: groups, emptyText: emptyText, large: large,
                               columns: cardColumns ?? (large ? 2 : 1), onSelect: onSelect)
                .padding(.top, large ? 39 : 16)
                .frame(maxWidth: CollectionLayout.maxWidth)
                .padding(.horizontal, embedded ? 0 : horizontalInset)
                .frame(maxWidth: .infinity)
        }
    }
}

private struct GatheringGroupList: View {
    @Environment(\.theme) private var theme
    let groups: [GatheringGroup]
    let emptyText: String
    let large: Bool
    let columns: Int
    let onSelect: (String) -> Void

    /// Headings and rows of cards are direct children of one lazy stack, so only what is on
    /// screen is built (a grid per group built whole cities at once).
    private enum Row: Identifiable {
        case heading(String, ListHeading, index: Int)
        case cards(String, [GatheringEntry], last: Bool)

        var id: String {
            switch self {
            case .heading(let id, _, _), .cards(let id, _, _): id
            }
        }
    }

    private var rows: [Row] {
        var rows: [Row] = []
        let size = max(columns, 1)
        for (index, group) in groups.enumerated() {
            if let heading = group.heading { rows.append(.heading("heading:\(group.id)", heading, index: index)) } // i18n-ignore: no words (ids, values or translated parts)
            for start in stride(from: 0, to: group.cards.count, by: size) {
                let slice = Array(group.cards[start..<min(start + size, group.cards.count)])
                rows.append(.cards("row:\(group.id):\(slice[0].id)", slice, last: start + size >= group.cards.count)) // i18n-ignore: no words (ids, values or translated parts)
            }
        }
        return rows
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            if groups.isEmpty {
                Text(emptyText)
                    .font(.lexend(16))
                    .foregroundStyle(theme.muted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 20).padding(.vertical, 44)
            }
            ForEach(rows) { row in
                switch row {
                case .heading(_, let heading, let index):
                    GroupHeadingView(heading: heading)
                        .padding(.top, headingTop(index))
                        .padding(.bottom, large ? 24 : 18)
                case .cards(_, let entries, let last):
                    cardRow(entries).padding(.bottom, last ? 0 : CollectionLayout.gap)
                }
            }
        }
    }

    private func headingTop(_ index: Int) -> CGFloat {
        if large { return index > 0 ? 46 : 30 }
        return index > 0 ? 34 : 22
    }

    private func cardRow(_ entries: [GatheringEntry]) -> some View {
        LazyVGrid(columns: CollectionLayout.tracks(columns), alignment: .leading, spacing: CollectionLayout.gap) {
            ForEach(entries) { entry in cardButton(entry.card()) }
        }
    }

    private func cardButton(_ card: GatheringCardModel) -> some View {
        Button { onSelect(card.id) } label: {
            GatheringCard(card: card, large: large)
        }
        .buttonStyle(.pressable)
        .onPinchOpen { onSelect(card.id) }
        .accessibilityLabel(L10n.Events.viewTitle(title: card.title))
        .accessibilityHint("\(card.line1), \(card.line2). \(card.label)") // i18n-ignore: card fields (translated or content)
        .accessibilityIdentifier("\(card.kind.rawValue)-\(card.id)")
    }

}

/// Clips a view to its top `progress` fraction (animatable).
struct MapRevealClip: ViewModifier, Animatable {
    var progress: CGFloat
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }
    func body(content: Content) -> some View {
        content.clipShape(MapRevealShape(fraction: progress))
    }
}

struct MapRevealShape: Shape {
    var fraction: CGFloat
    var animatableData: CGFloat {
        get { fraction }
        set { fraction = newValue }
    }
    func path(in rect: CGRect) -> Path {
        Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * fraction))
    }
}

// MARK: - Filter panel

/// "Filter events"/"Filter spaces": search, sort, the only-mine chips, reset and show results
/// (web FilterPanel popover above the filter button).
struct GatheringFilterPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let section: AppSection
    let labels: (all: String, mine: String)
    @Binding var onlyMine: Bool
    @Binding var sort: ListSort
    @Binding var searchText: String
    var interested: Binding<Bool>? = nil
    var bottomInset: CGFloat = BottomNav.height + 12 + 60
    /// The Interests group (web InterestFilter); none in a profile's Events tab.
    var interestOptions: [String] = []
    var interests: Binding<[String]> = .constant([])
    let onClose: () -> Void

    private var name: String { section.rawValue }
    private var isEvents: Bool { section == .events }
    private var filterTitle: String { isEvents ? L10n.Events.filterEvents : L10n.Spaces.filterSpaces }
    private var searchLabel: String { isEvents ? L10n.Events.searchEvents : L10n.Spaces.searchSpaces }
    private var searchPrompt: String { isEvents ? L10n.Events.searchEventsPrompt : L10n.Spaces.searchSpacesPrompt }
    private var listSection: ListSection { section == .events ? .events : .spaces }

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(perform: close)
                .accessibilityHidden(true)
            GeometryReader { proxy in
                panel
                    .frame(width: min(360, proxy.size.width - 22))
                    .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(theme.surface))
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                    .shadow(color: theme.ink.opacity(0.2), radius: 24, x: 0, y: 12)
                    .padding(.leading, 10)
                    .padding(.top, 90)
                    .padding(.bottom, bottomInset)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
        }
    }

    /// Scrolls when the options (interests) don't fit above the filter button.
    private var panel: some View {
        ViewThatFits(in: .vertical) {
            panelContent
            ScrollView { panelContent }
                .scrollIndicators(.automatic)
        }
    }

    private var panelContent: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 10) {
                Text(filterTitle).font(.lexend(17.6, .bold)).foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button(action: close) {
                    Text("×").font(.lexend(24)).foregroundStyle(theme.accent)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(theme.surfaceSoft))
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(L10n.Places.closeFilters)
                .accessibilityIdentifier("close-filter")
            }
            VStack(alignment: .leading, spacing: 8) {
                Text(searchLabel).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
                TextField("", text: $searchText, prompt: Text(searchPrompt).foregroundStyle(theme.muted))
                    .font(.lexend(16))
                    .foregroundStyle(theme.ink)
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.page))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                    .accessibilityLabel(searchLabel)
                    .accessibilityIdentifier("\(name)-search")
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(L10n.Places.sort).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
                FlowLayout(spacing: 8) {
                    ForEach(Sorts.options(for: listSection), id: \.id) { option in
                        chip(option.label, on: sort == option.id, identifier: "sort-\(option.id.rawValue)") { sort = option.id }
                    }
                }
            }
            FlowLayout(spacing: 8) {
                let interestedOn = interested?.wrappedValue ?? false
                chip(labels.all, on: !onlyMine && !interestedOn, identifier: "filter-all") { onlyMine = false; clearInterested() }
                chip(labels.mine, on: onlyMine, identifier: "filter-mine") { onlyMine = true; clearInterested() }
                if let interested {
                    chip(ItemCopy.interested, on: interested.wrappedValue, identifier: "filter-interested") { interested.wrappedValue = true; onlyMine = false }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(filterTitle)
            InterestFilterGroup(options: interestOptions, selected: interests, mine: model.myInterestKeys)
            HStack(spacing: 10) {
                Button(action: reset) {
                    Text(L10n.Places.resetFilters).font(.lexend(12.8, .medium)).foregroundStyle(theme.ink)
                        .padding(.horizontal, 14).frame(minHeight: 44)
                        .background(Capsule().fill(theme.page))
                        .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("reset-filter")
                Spacer(minLength: 0)
                Button(action: close) {
                    Text(L10n.Places.showResults).font(.lexend(12.8, .medium)).foregroundStyle(theme.inverse)
                        .padding(.horizontal, 14).frame(minHeight: 44)
                        .background(Capsule().fill(theme.accent))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("show-results")
            }
            .padding(.top, 16)
            .overlay(alignment: .top) { Rectangle().fill(theme.line).frame(height: 1) }
        }
        .padding(20)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(filterTitle)
        .accessibilityIdentifier("filter-panel")
    }

    private func chip(_ title: String, on: Bool, identifier: String, action: @escaping () -> Void) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return Button(action: action) {
            Text(title)
                .font(.lexend(12.8))
                .foregroundStyle(on ? theme.accent : theme.ink)
                .padding(.horizontal, 12).padding(.vertical, 10)
                .frame(minHeight: 44)
                .background(shape.fill(on ? theme.accentSoft : theme.surfaceSoft))
                .overlay(shape.strokeBorder(on ? theme.accent : Color.clear, lineWidth: 1))
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    private func reset() {
        searchText = ""
        sort = .nearby
        onlyMine = false
        interests.wrappedValue = []
        clearInterested()
    }

    private func clearInterested() {
        if let interested { interested.wrappedValue = false }
    }

    private func close() {
        animate(reduced, Motion.small(reduced:), onClose)
    }
}
