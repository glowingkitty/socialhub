// The floating view options collapse on content scroll. The add button stays opposite them.
//
// An active filter rings the filter button and marks it with a dot, or with the number of
// active filters where the section counts them (Chats: who ≠ All, Unread only; People, Events
// and Spaces: their own filter ≠ All plus each selected interest).
//
// Web counterparts: frontend/src/lib/components/AppShell.tsx (.view-fab, .filter-fab, .add-fab),
// AppShell.css, frontend/src/lib/components/ViewControls.tsx (filter-indicator, filter-count),
// frontend/src/lib/components/FilterPanel.css (positions, .filter-fab[data-active], .filter-count),
// frontend/src/lib/floating.ts (filters[].count)
import SwiftUI
import SocialHubKit

struct FloatingButtons: View {
    @Environment(\.reducedMotion) private var reduced
    @Environment(AppModel.self) private var model
    let section: AppSection
    let visible: Bool
    let collapsed: Bool
    let wide: Bool
    /// The buttons share the tab bar's row, left and right of it (BottomNav.fitsButtonsBeside).
    let besideNav: Bool
    let split: Bool
    let expand: () -> Void
    var addVisible = true
    var sectionControlsVisible = true
    var onAdd: () -> Void
    var onAddFrame: ((CGRect) -> Void)? = nil
    @State private var rowWidth: CGFloat = 390
    /// Room for the People tip: from beside the filter button to short of the add button.
    private var tipWidth: CGFloat {
        let side: CGFloat = wide ? 24 : 10
        return max(150, min(240, rowWidth - side - SectionViewButtons.buttonSize - 6 - 8 - 12 - SectionViewButtons.buttonSize - 8))
    }

    private var showsMapToggle: Bool { [.people, .posts, .events, .spaces].contains(section) }
    private var mapOn: Bool { model.mapMode.contains(section) }
    private var filterActive: Bool {
        !(model.searches[section] ?? "").trimmingCharacters(in: .whitespaces).isEmpty || (model.sorts[section] ?? .nearby) != .nearby
            || filterCount > 0 || (section == .posts && model.hideAiMedia)
    }
    /// The number on the filter button (web `floating.filters[id].count`); 0 shows the dot.
    private var filterCount: Int { model.filterCount(for: section) }

    var body: some View {
        HStack(alignment: .bottom) {
            SectionViewButtons(
                visible: visible && sectionControlsVisible && model.hasSectionItems(section), collapsed: collapsed, horizontal: besideNav && !split, column: split, tipAbove: besideNav && !wide, expand: expand,
                filterOpen: model.overlay == .filter, filterActive: filterActive, filterCount: filterCount,
                mapOn: mapOn, gridOn: model.postsGrid,
                toggleMap: showsMapToggle ? toggleMap : nil, toggleGrid: section == .posts ? toggleGrid : nil,
                tipVisible: section == .people && !mapOn && model.overlay != .filter
                    && model.peopleDiscovery.tipVisible(filtering: filterCount > 0),
                dismissTip: { model.peopleDiscovery.dismissTip() },
                tipWidth: tipWidth,
                toggleFilter: {
                    if section == .people { model.peopleDiscovery.dismissTip() }
                    model.overlay = model.overlay == .filter ? .none : .filter
                }
            )
            .viewControlsDock(wide: wide)
            .padding(.bottom, besideNav ? (BottomNav.height - SectionViewButtons.buttonSize) / 2 + 4 : 0)
            Spacer(minLength: 0)
            FloatingAddButton(label: addLabel, action: onAdd)
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { onAddFrame?($0) }
                .padding(.trailing, wide ? 24 : RefinedDesign.isOn ? RefinedTokens.gutter : 12)
                .padding(.bottom, RefinedDesign.isOn && besideNav ? (BottomNav.height - RefinedTokens.addButton) / 2 + 4 : 0)
                .fabVisibility(visible && addVisible)
        }
        .animation(Motion.small(reduced: reduced), value: visible)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { rowWidth = $0 }
    }

    private func toggleMap() {
        if mapOn { model.mapMode.remove(section) } else { model.mapMode.insert(section) }
    }

    private func toggleGrid() {
        model.postsGrid.toggle()
        model.mapMode.remove(.posts)
    }

    private var addLabel: String {
        switch section {
        case .people, .home: L10n.Settings.addContact
        case .posts: L10n.Shell.writePost
        case .events: L10n.Shell.addEvent
        case .spaces: L10n.Shell.addSpace
        case .chats: L10n.Shell.startChat
        default: L10n.Common.add
        }
    }
}

/// The one place the floating view controls (grid/list, map, filter) are docked: the bottom left,
/// in every section and every profile tab (owner rule, 20 Dec 2026; AGENTS.md "App-wide
/// presentation rules"). Screens never place `SectionViewButtons` themselves: they put it in a
/// bottom-leading overlay and apply this, so the controls cannot drift to the top of a page.
/// Web counterpart: `ViewControls` (frontend/src/lib/components/ViewControls.tsx).
enum ViewControlsDock {
    static let leading: CGFloat = RefinedDesign.isOn ? RefinedTokens.gutter : 10
    static let wideLeading: CGFloat = 24
}

private struct ViewControlsLeadingKey: EnvironmentKey {
    static let defaultValue = ViewControlsDock.leading
}

extension EnvironmentValues {
    /// How far the docked controls sit from the edge; the refined pill folds away to it.
    var viewControlsLeading: CGFloat {
        get { self[ViewControlsLeadingKey.self] }
        set { self[ViewControlsLeadingKey.self] = newValue }
    }
}

extension View {
    func viewControlsDock(wide: Bool = false) -> some View {
        let leading = wide ? ViewControlsDock.wideLeading : ViewControlsDock.leading
        return environment(\.viewControlsLeading, leading).padding(.leading, leading)
    }
}

/// The icon-only view controls shared by sections and the corresponding profile tabs.
struct FloatingAddButton: View {
    @Environment(\.theme) private var theme
    let label: String
    var identifier = "add-fab"
    let action: () -> Void

    var body: some View {
        if RefinedDesign.isOn { refined } else { current }
    }

    private var refined: some View {
        RefinedAddButton(label: label, identifier: identifier, action: action)
            .shellControlFocus(identifier)
            .shellControlHover(identifier)
    }

    private var current: some View {
        Button(action: action) {
            Path { path in
                path.move(to: CGPoint(x: 15, y: 5))
                path.addLine(to: CGPoint(x: 15, y: 25))
                path.move(to: CGPoint(x: 5, y: 15))
                path.addLine(to: CGPoint(x: 25, y: 15))
            }
                .stroke(theme.inverse, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .frame(width: 30, height: 30)
                .frame(width: 67, height: 67)
                .background(Circle().fill(theme.accent))
                .shadow(color: theme.accent.opacity(0.26), radius: 9, x: 0, y: 5)
        }
        .buttonStyle(.pressable)
        .shellControlFocus(identifier)
        .shellControlHover(identifier)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}

struct SectionViewButtons: View {
    @Environment(\.theme) private var theme
    @Environment(\.viewControlsLeading) private var leading
    @Environment(\.reducedMotion) private var reduced
    var visible = true
    var collapsed = false
    var horizontal = false
    /// Refined design: one upright pill, where the list column has no room for a row.
    var column = false
    /// The People tip sits above the row, not over the tab bar beside it.
    var tipAbove = false
    var expand: (() -> Void)?
    let filterOpen: Bool
    let filterActive: Bool
    /// Active filters to show as a number on the filter button (else a dot).
    var filterCount = 0
    let mapOn: Bool
    var gridOn = false
    var toggleMap: (() -> Void)?
    var toggleGrid: (() -> Void)?
    /// The one-time People tip beside the filter button (PeopleFilterTipView).
    var tipVisible = false
    var dismissTip: (() -> Void)?
    var tipWidth: CGFloat = 240
    let toggleFilter: () -> Void

    static let spacing: CGFloat = 8
    static let buttonSize: CGFloat = 48
    static let twoButtons = buttonSize * 2 + spacing
    static let threeButtons = buttonSize * 3 + spacing * 2
    /// Folding fades every button in its own place; none slides over another (web `data-stack-hidden`).
    private var folded: Bool { collapsed && !filterOpen }

    var body: some View {
        if RefinedDesign.isOn { refined } else { current }
    }

    /// One pill in the web's order. Search stays in the filter panel until the search page is built.
    private var refined: some View {
        var buttons: [RefinedViewButton] = []
        if let toggleGrid {
            buttons.append(.init(id: "grid", icon: gridOn ? .text : .layoutGrid, label: gridOn ? L10n.A11y.showList : L10n.A11y.showGrid,
                                 identifier: "toggle-grid") { animate(reduced, Motion.page(reduced:), toggleGrid) })
        }
        if let toggleMap {
            buttons.append(.init(id: "map", icon: .map, label: mapOn ? L10n.A11y.hideMap : L10n.A11y.showMap, active: mapOn,
                                 identifier: "toggle-map") { animate(reduced, Motion.page(reduced:), toggleMap) })
        }
        buttons.append(.init(id: "filter", icon: .funnel, label: L10n.A11y.searchAndFilter,
                             value: filterCount > 0 ? L10n.A11y.activeFilters(count: filterCount) : "",
                             count: filterActive ? filterCount : 0, marked: filterActive,
                             identifier: "open-filter") { animate(reduced, Motion.small(reduced:), toggleFilter) })
        return RefinedViewButtons(buttons: buttons, collapsed: folded, column: column, edge: leading, expand: expand)
            .fabVisibility(visible, scales: !reduced)
            .overlay(alignment: .bottomLeading) {
                if tipVisible, visible, !folded, let dismissTip {
                    PeopleFilterTipView(dismiss: dismissTip, width: tipWidth)
                        .fixedSize()
                        .offset(x: column ? Self.buttonSize + 6 : 0, y: column ? 0 : -(Self.buttonSize + Self.spacing))
                }
            }
    }

    @ViewBuilder
    private var current: some View {
        let layout = horizontal ? AnyLayout(HStackLayout(spacing: Self.spacing))
            : AnyLayout(VStackLayout(spacing: Self.spacing))
        ZStack(alignment: horizontal ? .leading : .bottom) {
            layout {
                gridButton
                mapButton
                filterButton
            }
            if let expand {
                ShowControlsButton(filterActive: filterActive, action: expand)
                    .shellControlFocus("restore")
                    .shellControlHover("restore")
                    .fabVisibility(visible && folded, scales: !reduced)
                    .animation(Motion.small(reduced: reduced), value: folded)
            }
        }
    }

    private var filterButton: some View {
        Button { animate(reduced, Motion.small(reduced:), toggleFilter) } label: {
            UtilityCircle { IconView(.filter, size: 28) }
                .overlay {
                    // Web `.filter-fab[data-active]`: a 2pt accent outline around the circle.
                    if filterActive { Circle().inset(by: -2).strokeBorder(theme.accent, lineWidth: 2) }
                }
                .overlay(alignment: .topTrailing) { indicator }
        }
        .buttonStyle(.pressable)
        .shellControlFocus("filter")
        .shellControlHover("filter")
        .accessibilityLabel(L10n.A11y.searchAndFilter)
        .accessibilityValue(filterCount > 0 ? L10n.A11y.activeFilters(count: filterCount) : "")
        // Web `data-active`: a search, sort or filter (e.g. "Hide AI-generated media") is on.
        .accessibilityAddTraits(filterActive ? .isSelected : [])
        .accessibilityIdentifier("open-filter")
        .fabVisibility(visible && !folded, scales: !reduced)
        .animation(reveal(at: 0), value: folded)
        .overlay(alignment: .bottomLeading) {
            if tipVisible, visible, !folded, let dismissTip {
                PeopleFilterTipView(dismiss: dismissTip, width: tipWidth)
                    .fixedSize()
                    .offset(x: tipAbove ? 0 : Self.buttonSize + 6, y: tipAbove ? -(Self.buttonSize + Self.spacing) : 0)
            }
        }
    }

    @ViewBuilder private var mapButton: some View {
        if let toggleMap {
            Button { animate(reduced, Motion.page(reduced:), toggleMap) } label: {
                UtilityCircle(selected: mapOn) { MapGlyph() }
            }
            .buttonStyle(.pressable)
            .shellControlFocus("map")
            .shellControlHover("map")
            .accessibilityLabel(mapOn ? L10n.A11y.hideMap : L10n.A11y.showMap)
            .accessibilityAddTraits(mapOn ? .isSelected : [])
            .accessibilityIdentifier("toggle-map")
            .fabVisibility(visible && !filterOpen && !folded, scales: !reduced)
            .animation(reveal(at: 1), value: folded)
        }
    }

    @ViewBuilder private var gridButton: some View {
        if let toggleGrid {
            Button { animate(reduced, Motion.page(reduced:), toggleGrid) } label: {
                UtilityCircle {
                    if gridOn { ListGlyph() } else { GridGlyph() }
                }
            }
            .buttonStyle(.pressable)
            .shellControlFocus("grid")
            .shellControlHover("grid")
            .accessibilityLabel(gridOn ? L10n.A11y.showList : L10n.A11y.showGrid)
            .accessibilityIdentifier("toggle-grid")
            .fabVisibility(visible && !filterOpen && !folded, scales: !reduced)
            .animation(reveal(at: 2), value: folded)
        }
    }

    @ViewBuilder private var indicator: some View {
        if filterActive && filterCount > 0 {
            // Web `.filter-indicator.filter-count`: 18pt accent pill, 2pt surface ring, 11pt bold.
            Text("\(filterCount)")
                .font(.lexendFixed(11, .bold))
                .foregroundStyle(theme.inverse)
                .padding(.horizontal, 6)
                .frame(minWidth: 18, minHeight: 18, maxHeight: 18)
                .background(Capsule().fill(theme.accent))
                .overlay(Capsule().strokeBorder(theme.surface, lineWidth: 2))
                .offset(x: -1, y: 1)
                .accessibilityHidden(true)
        } else if filterActive {
            Circle().fill(theme.accent).frame(width: 10, height: 10).offset(x: -4, y: 4)
        }
    }

    private func reveal(at index: Int) -> Animation {
        Motion.small(reduced: reduced).delay(reduced || folded ? 0 : Double(index) * 0.035)
    }
}

private extension View {
    func fabVisibility(_ visible: Bool, scales: Bool = true) -> some View {
        self.opacity(visible ? 1 : 0)
            .scaleEffect(visible || !scales ? 1 : 0.6)
            .allowsHitTesting(visible)
            .accessibilityHidden(!visible)
            .disabled(!visible)
    }
}

struct ShowControlsButton: View {
    @Environment(\.theme) private var theme
    var filterActive = false
    let action: () -> Void

    var body: some View {
        if RefinedDesign.isOn {
            // The folded pill alone; it moves itself to the edge from the usual inset.
            RefinedViewButtons(buttons: [], collapsed: true, edge: ViewControlsDock.leading, expand: action)
        } else {
            current
        }
    }

    private var current: some View {
        Button(action: action) {
            UtilityCircle {
                Image(systemName: "chevron.up")
                    .font(.system(size: 19, weight: .semibold))
                    .accessibilityHidden(true)
            }
            .overlay(alignment: .topTrailing) {
                if filterActive { Circle().fill(theme.accent).frame(width: 10, height: 10).offset(x: -4, y: 4) }
            }
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(L10n.A11y.showControls)
        .accessibilityIdentifier("show-controls")
    }
}

/// Folded-map glyph (web inline SVG in AppShell.tsx `.map-icon`, 24×24, stroke 2.2).
struct MapGlyph: View {
    var body: some View {
        Canvas { context, size in
            let s = size.width / 24
            func p(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * s, y: y * s) }
            var path = Path()
            path.addLines([p(2.5, 5.5), p(8.5, 3), p(15.5, 5.5), p(21.5, 3), p(21.5, 18.5), p(15.5, 21), p(8.5, 18.5), p(2.5, 21)])
            path.closeSubpath()
            path.move(to: p(8.5, 3)); path.addLine(to: p(8.5, 18.5))
            path.move(to: p(15.5, 5.5)); path.addLine(to: p(15.5, 21))
            context.stroke(path, with: .foreground, style: StrokeStyle(lineWidth: 2.2 * s, lineJoin: .round))
        }
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }
}

/// List glyph with bullets (web `.list-icon`).
struct ListGlyph: View {
    var body: some View {
        Canvas { context, size in
            let s = size.width / 24
            var lines = Path()
            for y in [6.0, 12.0, 18.0] {
                lines.move(to: CGPoint(x: 8.5 * s, y: y * s))
                lines.addLine(to: CGPoint(x: 20.5 * s, y: y * s))
                context.fill(Path(ellipseIn: CGRect(x: (4 - 1.3) * s, y: (y - 1.3) * s, width: 2.6 * s, height: 2.6 * s)), with: .foreground)
            }
            context.stroke(lines, with: .foreground, style: StrokeStyle(lineWidth: 2.2 * s, lineCap: .round))
        }
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }
}

/// Four rounded square outlines, matching the web grid glyph.
struct GridGlyph: View {
    var body: some View {
        Canvas { context, _ in
            for x in [3.0, 15.0] {
                for y in [3.0, 15.0] {
                    let rect = CGRect(x: x, y: y, width: 6, height: 6)
                    context.stroke(Path(roundedRect: rect, cornerRadius: 1), with: .foreground, lineWidth: 2)
                }
            }
        }
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }
}
