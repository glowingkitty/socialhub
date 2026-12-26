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
    /// A button under the group ("Show all").
    var more: (title: String, action: () -> Void)? = nil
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
    /// The refined design's own filter sheet instead of today's panel.
    var filters: (() -> AnyView)? = nil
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
    private var layout: RefinedListLayout? {
        RefinedDesign.isOn ? RefinedListLayout(width: metrics.contentWidth, beside: metrics.split) : nil
    }
    private var mapHeight: CGFloat {
        if let layout { return layout.mapHeight }
        return large ? CommunityMap.wideMiniHeight : CommunityMap.miniHeight
    }
    private var inset: CGFloat {
        if let layout { return layout.gutter }
        return metrics.split ? CollectionLayout.splitGutter : CollectionLayout.gutter
    }
    private var search: Binding<String> {
        Binding(get: { model.searches[section] ?? "" }, set: { model.searches[section] = $0 })
    }

    private var results: GatheringResults {
        GatheringResults(kind: kind, places: places, groups: groups,
                         emptyText: emptyText, selectedId: openId, center: model.hereCenter,
                         large: large, horizontalInset: inset, layout: layout, banner: banner, onSelect: openDetail, onExpand: expand,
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
                if RefinedMapPage.presentsSheets, let filters {
                    Color.clear.frame(width: 0, height: 0)
                        .refinedSheet(isPresented: filterOpen) { filters() }
                } else if model.overlay == .filter, let filters {
                    filters()
                        .holdsSectionModal()
                        .zIndex(2)
                } else if model.overlay == .filter {
                    GatheringFilterPanel(section: section, labels: filterLabels, onlyMine: $onlyMine,
                                         sort: $sort, searchText: search, interested: interested,
                                         interestOptions: interestOptions, interests: interests, onClose: { model.overlay = .none })
                        .holdsSectionModal()
                        .zIndex(2)
                }
            }
            .animation(Motion.page(reduced: reduced), value: expanded)
        }
    }

    private var filterOpen: Binding<Bool> {
        Binding(get: { model.overlay == .filter }, set: { if !$0, model.overlay == .filter { model.overlay = .none } })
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
    /// The refined list's own columns and map height; nil in a profile and in today's design.
    var layout: RefinedListLayout? = nil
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

    private func listTop(fades: Bool) -> CGFloat {
        if layout == nil { return large ? 39 : 16 }
        return fades && banner == nil ? 0 : 16
    }

    func list(topInset: CGFloat = 0, expanded: Bool = false, embedded: Bool = false, showMap: Bool = true) -> some View {
        let current = large && !embedded ? CommunityMap.wideMiniHeight : CommunityMap.miniHeight
        let mapHeight = layout?.mapHeight ?? current
        // Refined: the map fades into the page and the first heading stands on the fade.
        let fades = layout != nil && showMap && !expanded
        return VStack(spacing: 0) {
            if showMap && !expanded {
                CommunityMap(kind: kind, places: places, selectedId: selectedId, mode: .mini,
                             center: center, topInset: topInset, bottomFade: fades ? RefinedListLayout.fade : 0,
                             onSelect: onSelect, onExpand: onExpand, onOpenCluster: onOpenCluster)
                    .onPinchOpen { if !expanded { onExpand() } }
                    .frame(height: mapHeight + topInset)
                    .overlay(alignment: .bottom) { if fades { MapPageFade() } }
                    .clipShape(RoundedRectangle(cornerRadius: embedded ? 16 : 0))
                    // The first heading stands on the map's fade. The map gives way, not the list: a lazy
                    // stack moved up with negative padding laid itself out forever while scrolling (iOS 26).
                    .padding(.bottom, fades && banner == nil ? -RefinedListLayout.overlap : 0)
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
                               columns: layout?.columns ?? cardColumns ?? (large ? 2 : 1), layout: layout, onSelect: onSelect)
                .padding(.top, listTop(fades: fades))
                .frame(maxWidth: CollectionLayout.maxWidth)
                .padding(.horizontal, embedded ? 0 : horizontalInset)
                .frame(maxWidth: .infinity)
        }
    }
}

/// The end of the refined mini map: it fades into the page.
private struct MapPageFade: View {
    @Environment(\.theme) private var theme
    var body: some View {
        LinearGradient(colors: [theme.page.opacity(0), theme.page], startPoint: .top, endPoint: .bottom)
            .frame(height: RefinedListLayout.fade)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct GatheringGroupList: View {
    @Environment(\.theme) private var theme
    let groups: [GatheringGroup]
    let emptyText: String
    let large: Bool
    let columns: Int
    var layout: RefinedListLayout? = nil
    let onSelect: (String) -> Void
    @State private var shown = GatheringGroupList.step

    /// Headings and rows of cards are direct children of one stack, so only what is near is built
    /// (a grid per group built whole cities at once).
    private enum Row: Identifiable {
        case heading(String, ListHeading, index: Int, key: String)
        case cards(String, [GatheringEntry], last: Bool)
        case more(String, title: String, action: () -> Void)

        var id: String {
            switch self {
            case .heading(let id, _, _, _), .cards(let id, _, _), .more(let id, _, _): id
            }
        }
    }

    private var rows: [Row] {
        var rows: [Row] = []
        let size = max(columns, 1)
        for (index, group) in groups.enumerated() {
            if let heading = group.heading { rows.append(.heading("heading:\(group.id)", heading, index: index, key: group.id)) } // i18n-ignore: no words (ids, values or translated parts)
            for start in stride(from: 0, to: group.cards.count, by: size) {
                let slice = Array(group.cards[start..<min(start + size, group.cards.count)])
                rows.append(.cards("row:\(group.id):\(slice[0].id)", slice, last: start + size >= group.cards.count)) // i18n-ignore: no words (ids, values or translated parts)
            }
            if let more = group.more { rows.append(.more("more:\(group.id)", title: more.title, action: more.action)) } // i18n-ignore: id
        }
        return rows
    }

    var body: some View {
        if RefinedDesign.isOn { growing } else { lazy }
    }

    /// The refined list adds cards as they come near. A lazy stack recalculated its own position forever, and
    /// the app froze, when a joined or saved card moved up and the list was scrolled back (iOS 26).
    private var growing: some View {
        let all = rows
        return VStack(alignment: .leading, spacing: 0) {
            empty
            ForEach(all.prefix(shown)) { row($0) }
            if all.count > shown {
                Color.clear.frame(height: 1)
                    .onGeometryChange(for: Bool.self) { $0.frame(in: .scrollView(axis: .vertical)).minY < Self.ahead } action: { near in
                        if near { shown += Self.step }
                    }
                    .id(shown)
            }
        }
    }

    private static let step = 16
    /// Two to three screens.
    private static let ahead: CGFloat = 2400

    private var lazy: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            empty
            ForEach(rows) { row($0) }
        }
    }

    @ViewBuilder private var empty: some View {
        if groups.isEmpty {
            Text(emptyText)
                .font(.lexend(16))
                .foregroundStyle(theme.muted)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20).padding(.vertical, 44)
        }
    }

    @ViewBuilder private func row(_ row: Row) -> some View {
        switch row {
        case .heading(_, let heading, let index, let key):
            if RefinedDesign.isOn {
                RefinedSectionHeader(icon: RefinedIcons.groupIcon(key: key), title: heading.title, kicker: heading.kicker)
                    .padding(.top, index > 0 ? 24 : 0)
                    .padding(.bottom, 12)
            } else {
                GroupHeadingView(heading: heading)
                    .padding(.top, headingTop(index))
                    .padding(.bottom, large ? 24 : 18)
            }
        case .cards(_, let entries, let last):
            cardRow(entries).padding(.bottom, last ? 0 : gap)
        case .more(_, let title, let action):
            ItemButton(title: title, identifier: "events-show-all", action: action)
                .frame(maxWidth: .infinity)
                .padding(.top, CollectionLayout.gap)
        }
    }

    private func headingTop(_ index: Int) -> CGFloat {
        if large { return index > 0 ? 46 : 30 }
        return index > 0 ? 34 : 22
    }

    private func cardRow(_ entries: [GatheringEntry]) -> some View {
        // A row holds at most three cards, so it needs no lazy grid of its own.
        HStack(alignment: .top, spacing: gap) {
            ForEach(entries) { entry in
                let card = entry.card()
                Group {
                    if RefinedDesign.isOn, let source = card.source {
                        RefinedGatheringCard(source: source, pictureHeight: layout?.pictureHeight ?? 168) { onSelect(card.id) }
                            .onPinchOpen { onSelect(card.id) }
                    } else {
                        cardButton(card)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            ForEach(0..<max(0, columns - entries.count), id: \.self) { _ in
                Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
            }
        }
    }

    private var gap: CGFloat { layout?.gap ?? CollectionLayout.gap }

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
        BottomSheet(title: filterTitle, closeIdentifier: "close-filter", closeLabel: L10n.Places.closeFilters,
                    identifier: "filter-panel", footer: AnyView(footer), close: close) { panelContent }
    }

    private var panelContent: some View {
        VStack(alignment: .leading, spacing: 20) {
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
        }
    }

    private var footer: some View {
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
