// The shared Events/Spaces overview: the mini map at the top of the list (under the top bar,
// full bleed), grouped cards below ("Events nearby · Berlin"), the full-screen map when the
// map/list button (or a tap on the mini map) expands it, and the section's filter panel.
//
// Web counterparts: frontend/src/lib/components/SectionOverview.tsx, SectionOverview.css,
// SectionList.tsx, SectionList.css, frontend/src/lib/map-expand.ts (slot → full screen reveal),
// frontend/src/lib/pages/EventsPage.tsx/.css and SpacesPage.tsx/.css (list, cards, filters)
import SwiftUI
import SocialHubKit

/// One list section: an optional two-line heading and its cards.
struct GatheringGroup: Identifiable {
    let id: String
    let heading: ListHeading?
    let cards: [GatheringCardModel]
}

/// Kit groups → view groups (cards built by the screen).
func makeGatheringGroups<T>(_ groups: [ListGroup<T>], card: (T) -> GatheringCardModel) -> [GatheringGroup] {
    groups.map { GatheringGroup(id: $0.key, heading: $0.heading, cards: $0.items.map(card)) }
}

struct GatheringOverview: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.shellMetrics) private var metrics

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

    private var expanded: Bool { model.mapMode.contains(section) }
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

    var body: some View {
        GeometryReader { proxy in
            let safeTop = proxy.safeAreaInsets.top
            ZStack(alignment: .top) {
                list(safeTop: safeTop)
                if expanded {
                    CommunityMap(kind: kind, places: places, selectedId: openId, mode: .full, center: model.hereCenter,
                                 onSelect: openDetail)
                        .ignoresSafeArea()
                        .transition(revealTransition(slot: mapHeight + safeTop, total: proxy.size.height + safeTop + proxy.safeAreaInsets.bottom))
                        .zIndex(1)
                }
                if model.overlay == .filter {
                    GatheringFilterPanel(section: section, labels: filterLabels, onlyMine: $onlyMine, sort: $sort)
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomLeading)))
                        .zIndex(2)
                }
            }
            .animation(Motion.page(reduced: reduced), value: expanded)
        }
    }

    // MARK: List

    private func list(safeTop: CGFloat) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                CommunityMap(kind: kind, places: places, selectedId: openId, mode: .mini, center: model.hereCenter,
                             topInset: safeTop, onSelect: openDetail, onExpand: expand)
                    .frame(height: mapHeight + safeTop)
                    .opacity(expanded ? 0 : 1)
                VStack(alignment: .leading, spacing: 0) {
                    if groups.isEmpty {
                        Text(emptyText)
                            .font(.lexend(16))
                            .foregroundStyle(theme.muted)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, 20).padding(.vertical, 44)
                    }
                    ForEach(groups.indices, id: \.self) { index in
                        groupView(groups[index], index: index)
                    }
                }
                .padding(.top, large ? 39 : 16)
                .padding(.horizontal, 14)
                .frame(maxWidth: large ? 1128 : .infinity)
                .frame(maxWidth: .infinity)
            }
            .padding(.bottom, metrics.bottomInset)
        }
        .scrollIndicators(.hidden)
        .ignoresSafeArea(edges: .top)
        .accessibilityIdentifier("\(section.rawValue)-list")
    }

    private func groupView(_ group: GatheringGroup, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let heading = group.heading {
                GroupHeadingView(heading: heading)
                    .padding(.top, headingTop(index))
                    .padding(.bottom, large ? 24 : 18)
            }
            cards(group.cards)
        }
    }

    private func headingTop(_ index: Int) -> CGFloat {
        if large { return index > 0 ? 46 : 30 }
        return index > 0 ? 34 : 22
    }

    @ViewBuilder
    private func cards(_ cards: [GatheringCardModel]) -> some View {
        if large {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 20), GridItem(.flexible(), spacing: 20)], spacing: 20) {
                ForEach(cards) { card in cardButton(card) }
            }
        } else {
            LazyVStack(spacing: 16) {
                ForEach(cards) { card in cardButton(card) }
            }
        }
    }

    private func cardButton(_ card: GatheringCardModel) -> some View {
        Button { openDetail(card.id) } label: {
            GatheringCard(card: card, large: large)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("View \(card.title)")
        .accessibilityHint("\(card.line1), \(card.line2). \(card.label)")
        .accessibilityIdentifier("\(card.kind.rawValue)-\(card.id)")
    }

    // MARK: Actions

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

    /// The map grows from its slot at the top of the list to the whole screen (web clip-path
    /// reveal, 360 ms); a crossfade with Reduce Motion.
    private func revealTransition(slot: CGFloat, total: CGFloat) -> AnyTransition {
        if reduced { return .opacity }
        let fraction = min(max(slot / max(total, 1), 0), 1)
        return .modifier(active: MapRevealClip(progress: fraction), identity: MapRevealClip(progress: 1))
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

    private var name: String { section.rawValue }
    private var listSection: ListSection { section == .events ? .events : .spaces }

    private var searchText: Binding<String> {
        Binding(get: { model.searches[section] ?? "" }, set: { model.searches[section] = $0 })
    }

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
                    .padding(.bottom, BottomNav.height + 12 + 60)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
        }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 10) {
                Text("Filter \(name)").font(.lexend(17.6, .bold)).foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button(action: close) {
                    Text("×").font(.lexend(24)).foregroundStyle(theme.accent)
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(theme.surfaceSoft))
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("Close filters")
                .accessibilityIdentifier("close-filter")
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Search \(name)").font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
                TextField("", text: searchText, prompt: Text("Search \(name)…").foregroundStyle(theme.muted))
                    .font(.lexend(16))
                    .foregroundStyle(theme.ink)
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.page))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                    .accessibilityLabel("Search \(name)")
                    .accessibilityIdentifier("\(name)-search")
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Sort").font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
                FlowLayout(spacing: 8) {
                    ForEach(Sorts.options(for: listSection), id: \.id) { option in
                        chip(option.label, on: sort == option.id, identifier: "sort-\(option.id.rawValue)") { sort = option.id }
                    }
                }
            }
            FlowLayout(spacing: 8) {
                chip(labels.all, on: !onlyMine, identifier: "filter-all") { onlyMine = false }
                chip(labels.mine, on: onlyMine, identifier: "filter-mine") { onlyMine = true }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Filter \(name)")
            HStack(spacing: 10) {
                Button(action: reset) {
                    Text("Reset filters").font(.lexend(12.8, .medium)).foregroundStyle(theme.ink)
                        .padding(.horizontal, 14).frame(minHeight: 44)
                        .background(Capsule().fill(theme.page))
                        .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("reset-filter")
                Spacer(minLength: 0)
                Button(action: close) {
                    Text("Show results").font(.lexend(12.8, .medium)).foregroundStyle(theme.inverse)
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
        .accessibilityLabel("Filter \(name)")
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
        model.searches[section] = ""
        sort = .nearby
        onlyMine = false
    }

    private func close() {
        animate(reduced, Motion.small(reduced:)) { model.overlay = .none }
    }
}
