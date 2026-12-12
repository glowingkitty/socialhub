// A section's search and filter panel: "Filter <Section>" header with ×, the search field,
// the sort options of map sections, the section's own option rows, and Reset filters /
// Show results. It floats above the filter button (left 10pt, 60pt above the floating
// controls) and closes on a tap outside, like the web popover. Sections show it while
// `model.overlay == .filter`:
//
//     if model.overlay == .filter {
//         FilterPanel(section: .people, sort: model.listSortBinding(for: .people), onReset: { … }) {
//             FilterOptionGroup(title: "Connections") { FilterChip(…) }
//         }
//     }
//
// Web counterparts: frontend/src/lib/components/FilterPanel.tsx, FilterPanel.css,
// frontend/src/lib/floating.ts (per-section sort)
import SwiftUI
import Observation
import SocialHubKit

// MARK: Per-section sort

/// The list sort chosen per section in the filter panel ("Nearby first" by default). Kept for
/// the app session like the web `floating.sorts`; it belongs in AppModel once the shell owns it.
@MainActor
extension AppSection {
    /// The grouped list of a map section (People, Posts, Events, Spaces); nil for others.
    var listSection: ListSection? { ListSection(rawValue: rawValue) }
}

extension AppModel {
    func listSort(for section: AppSection) -> ListSort {
        section == .people ? peopleFilterPreferences.sort : sorts[section] ?? .nearby
    }

    func setListSort(_ sort: ListSort, for section: AppSection) {
        if section == .people { peopleFilterPreferences.sort = sort }
        else if sort == .nearby { sorts[section] = nil } else { sorts[section] = sort }
        #if os(iOS)
        WatchCompanion.shared.sendPreferences()
        #endif
    }

    func listSortBinding(for section: AppSection) -> Binding<ListSort> {
        Binding(get: { self.listSort(for: section) }, set: { self.setListSort($0, for: section) })
    }

    /// The section's search text (web `ui.search`), shared with the shell's filter indicator.
    func searchBinding(for section: AppSection) -> Binding<String> {
        Binding(get: { self.searches[section] ?? "" }, set: { self.searches[section] = $0 })
    }
}

// MARK: Panel

struct FilterPanel<Options: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced

    let section: AppSection
    var sort: Binding<ListSort>?
    var onReset: () -> Void
    let options: Options

    init(section: AppSection, sort: Binding<ListSort>? = nil, onReset: @escaping () -> Void = {},
         @ViewBuilder options: () -> Options) {
        self.section = section
        self.sort = sort
        self.onReset = onReset
        self.options = options()
    }

    /// "Search people" (web FilterPanel `SEARCH_KEYS`).
    private var searchLabel: String {
        switch section {
        case .people: L10n.Shell.searchPeople
        case .posts: L10n.Shell.searchPosts
        case .events: L10n.Shell.searchEvents
        case .spaces: L10n.Shell.searchSpaces
        case .chats: L10n.Shell.searchChats
        case .addContact: L10n.Shell.searchAddContact
        case .profile: L10n.Shell.searchProfile
        }
    }
    /// "Filter people" (web FilterPanel `FILTER_KEYS`).
    private var filterLabel: String {
        switch section {
        case .people: L10n.Shell.filterPeople
        case .posts: L10n.Shell.filterPosts
        case .events: L10n.Shell.filterEvents
        case .spaces: L10n.Shell.filterSpaces
        case .chats: L10n.Shell.filterChats
        case .addContact: L10n.Shell.filterAddContact
        case .profile: L10n.Shell.filterProfile
        }
    }

    var body: some View {
        GeometryReader { proxy in
            // Above the floating controls: nav (59) + 12 + 60, plus the nav's own bottom gap.
            let bottom: CGFloat = section == .people && proxy.size.height < 440 ? 10 :
                max(0, 10 - proxy.safeAreaInsets.bottom) + BottomNav.height + 12 + 60
            let maxHeight: CGFloat = max(0, min(620, proxy.size.height - bottom - 16))
            ZStack(alignment: .bottomLeading) {
                Rectangle().fill(.ultraThinMaterial)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: close)
                    .accessibilityHidden(true)
                panel
                    .frame(width: min(360, proxy.size.width - 22))
                    .frame(maxHeight: maxHeight, alignment: .bottom)
                    .padding(.leading, 10)
                    .padding(.bottom, bottom)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 20) {
            header
            if section == .people {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        search
                        if let sort {
                            FilterMenu(title: L10n.Shell.sort, identifier: "people-filter-sort",
                                       choices: Sorts.options(for: .people).map { ($0.id, $0.label) }, selection: sort)
                        }
                        optionStack
                    }
                    .padding(3)
                }
                .padding(-3)
                .scrollIndicators(.visible)
                .accessibilityIdentifier("people-filter-scroll")
            } else {
                search
                if let sort, let list = section.listSection {
                    sortOptions(Sorts.options(for: list), selection: sort)
                }
                ViewThatFits(in: .vertical) {
                    optionStack
                    ScrollView { optionStack.padding(3) }
                        .padding(-3)
                        .scrollIndicators(.automatic)
                }
            }
            footer
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .shadow(color: theme.ink.opacity(0.2), radius: 24, x: 0, y: 12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(filterLabel)
        .accessibilityIdentifier("filter-panel")
    }

    private var optionStack: some View {
        VStack(alignment: .leading, spacing: 20) { options }
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Text(filterLabel)
                .font(.lexend(17.6, .bold))
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Button(action: close) {
                Text("×")
                    .font(.lexend(24))
                    .foregroundStyle(theme.accent)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(theme.surfaceSoft))
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(L10n.Shell.closeFilters)
            .accessibilityIdentifier("filter-close")
        }
    }

    private var search: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(searchLabel)
                .font(.lexend(13.6, .semibold))
                .foregroundStyle(theme.ink)
                .accessibilityHidden(true)
            TextField("", text: model.searchBinding(for: section),
                      prompt: Text(verbatim: "\(searchLabel)…").foregroundStyle(theme.muted))
                .textFieldStyle(.plain)
                .font(.lexend(16, .semibold))
                .foregroundStyle(theme.ink)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .submitLabel(.search)
                .onSubmit(close)
                .padding(.horizontal, 12)
                .frame(height: 46)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.page))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                .accessibilityLabel(searchLabel)
                .accessibilityIdentifier("filter-search")
        }
    }

    private func sortOptions(_ options: [SortOption], selection: Binding<ListSort>) -> some View {
        FilterOptionGroup(legend: L10n.Shell.sort) {
            ForEach(options, id: \.id) { option in
                FilterChip(title: option.label, selected: selection.wrappedValue == option.id,
                           identifier: "sort-\(option.id.rawValue)") {
                    selection.wrappedValue = option.id
                }
            }
        }
    }

    private var footer: some View {
        VStack(spacing: 16) {
            Rectangle().fill(theme.line).frame(height: 1)
            HStack(spacing: 10) {
                Button(action: reset) {
                    Text(L10n.Shell.resetFilters)
                        .font(.lexend(12.8, .medium))
                        .foregroundStyle(theme.ink)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(theme.page))
                        .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("filter-reset")
                Spacer(minLength: 0)
                Button(action: close) {
                    Text(L10n.Shell.showResults)
                        .font(.lexend(12.8, .semibold))
                        .foregroundStyle(theme.inverse)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 44)
                        .background(Capsule().fill(theme.accent))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("filter-apply")
            }
        }
    }

    private func close() {
        animate(reduced, Motion.small(reduced:)) { model.overlay = .none }
    }

    private func reset() {
        model.searches[section] = nil
        if sort != nil { model.setListSort(.nearby, for: section) }
        onReset()
    }
}

/// A short dropdown button that expands its options inside the surrounding scroll view.
struct FilterMenu<Value: Hashable>: View {
    @Environment(\.theme) private var theme
    @State private var expanded = false
    let title: String
    let identifier: String
    let choices: [(Value, String)]
    @Binding var selection: Value

    private var selectedTitle: String { choices.first { $0.0 == selection }?.1 ?? L10n.People.filterAny }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
                .accessibilityHidden(true)
            Button {
                expanded.toggle()
            } label: {
                HStack {
                    Text(selectedTitle).font(.lexend(16, .semibold))
                    Spacer()
                    Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.system(size: 12, weight: .semibold))
                }
                .foregroundStyle(theme.ink)
                .padding(.horizontal, 12)
                .frame(minHeight: 46)
                .background(RoundedRectangle(cornerRadius: 12).fill(theme.page))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line, lineWidth: 1))
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(title)
            .accessibilityValue(selectedTitle)
            .accessibilityIdentifier(identifier)
            if expanded {
                ForEach(choices.indices, id: \.self) { index in
                    let choice = choices[index]
                    FilterChip(title: choice.1, selected: selection == choice.0) {
                        selection = choice.0
                        expanded = false
                    }
                }
            }
        }
    }
}

// MARK: Option building blocks

/// A labelled group of options. `hint` is the small muted label ("View", "Connections");
/// `legend` the semibold field title ("Sort", "Interests"); `note` a muted line below.
struct FilterOptionGroup<Content: View>: View {
    @Environment(\.theme) private var theme
    var hint: String?
    var legend: String?
    var note: String?
    let content: Content

    init(hint: String? = nil, legend: String? = nil, note: String? = nil, @ViewBuilder content: () -> Content) {
        self.hint = hint
        self.legend = legend
        self.note = note
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let hint {
                Text(hint).font(.lexend(12)).foregroundStyle(theme.muted)
                    .frame(minHeight: 18)
            }
            if let legend {
                Text(legend).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
                    .padding(.bottom, 10)
                    .accessibilityAddTraits(.isHeader)
            }
            FlowLayout(spacing: 8) { content }
            if let note {
                Text(note).font(.lexend(12)).foregroundStyle(theme.muted)
                    .frame(minHeight: 18)
                    .padding(.top, 12)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

/// Segmented-style option (sort, view, relationship tabs): 14pt corners, accent ring when chosen.
struct FilterChip: View {
    @Environment(\.theme) private var theme
    let title: String
    let selected: Bool
    var identifier: String?
    /// "Close friends" / "Connected people": the audience icon before the label (web PeoplePage tabs).
    var audience: AudienceKind? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let audience { AudienceIconView(kind: audience, size: 14) }
                Text(title).font(.lexend(12.8))
            }
                .foregroundStyle(selected ? theme.accent : theme.ink)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(selected ? theme.accentSoft : theme.surfaceSoft))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.accent, lineWidth: selected ? 1 : 0))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .audienceGlyphHook(audience)
        .accessibilityIdentifier(identifier ?? "filter-\(title)") // i18n-ignore: identifier
    }
}

/// Multi-select tag (interests): pill with a line border, accent when checked.
struct FilterTag: View {
    @Environment(\.theme) private var theme
    let title: String
    let selected: Bool
    var identifier: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.lexend(12.8))
                .foregroundStyle(selected ? theme.accent : theme.ink)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .background(Capsule().fill(selected ? theme.accentSoft : theme.surfaceSoft))
                .overlay(Capsule().strokeBorder(selected ? theme.accent : theme.line, lineWidth: 1))
        }
        .buttonStyle(.pressableFlat)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier(identifier ?? "filter-tag-\(title)") // i18n-ignore: identifier
    }
}
