// The refined filter sheet and what goes into it: titled rows, sliders, the grouped list whose rows open a
// page of the same sheet, and the page of choices. Choices in one line are `RefinedChoicePills`, switches
// `RefinedFormSwitch` in a `RefinedFormGroup`.
//
//     RefinedFilterSheet(label: "Filter events", showLabel: "Show 12 events", page: page, back: { page = nil },
//                        reset: reset, close: close) {
//         RefinedFilterRow(icon: .calendarDays, title: "When") { RefinedChoicePills(…) }
//     }
//
// Web counterparts: frontend/src/lib/components/FilterPanel.tsx (`refined`), FilterParts.tsx, their CSS
import SwiftUI
import SocialHubKit

/// A page in place of the filters, with Back and Done.
struct RefinedFilterPage {
    let title: String
    let content: AnyView
}

struct RefinedFilterSheet<Content: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var visible = false
    @State private var drag: CGFloat = 0
    @State private var contentHeight: CGFloat?
    @AccessibilityFocusState private var titleFocused: Bool

    /// What it is called for VoiceOver ("Filter events").
    let label: String
    /// The main button ("Show 24 people").
    let showLabel: String
    var identifier = "filter-panel"
    var page: RefinedFilterPage? = nil
    var back: () -> Void = {}
    let reset: () -> Void
    let close: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        GeometryReader { proxy in
            let card = proxy.size.width >= 700
            ZStack(alignment: card ? .bottomLeading : .bottom) {
                Rectangle().fill(theme.scrim)
                    .opacity(visible ? 1 : 0)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture(perform: close)
                    .accessibilityHidden(true)
                sheet(card: card, safeBottom: proxy.safeAreaInsets.bottom)
                    .frame(maxWidth: card ? 420 : .infinity)
                    .background { background(card: card) }
                    .frame(maxHeight: max(0, proxy.size.height - (card ? 48 : 12)), alignment: .bottom)
                    .padding(card ? 24 : 0)
                    .offset(y: visible || reduced ? drag : proxy.size.height + 60)
                    .opacity(visible ? 1 : 0)
                    .accessibilityAddTraits(.isModal)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: card ? .bottomLeading : .bottom)
        }
        .onAppear {
            withAnimation(reduced ? .easeOut(duration: 0.14) : .easeOut(duration: RefinedSheetPhase.duration)) { visible = true }
            titleFocused = true
        }
        .onChange(of: page?.title) { titleFocused = true }
        .onKeyPress(.escape) {
            leave()
            return .handled
        }
        .accessibilityAction(.escape, leave)
        .holdsShellControls()
    }

    /// The scrolling part shrinks; the header and the main button always stay.
    private func sheet(card: Bool, safeBottom: CGFloat) -> some View {
        let bottom: CGFloat = card ? 18 : max(8, 24 - safeBottom)
        return VStack(spacing: 0) {
            header
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 14)
                .contentShape(Rectangle())
                .gesture(swipe)
            rows
            RefinedMainButton(title: page == nil ? showLabel : L10n.Common.done, icon: .check, maxWidth: .infinity, height: 56,
                              identifier: page == nil ? "show-results" : "filter-page-done", action: page == nil ? close : back)
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, bottom)
        }
        .environment(\.refinedField, theme.surfaceStrong.opacity(0.7))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }

    private var rows: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let page { page.content } else { content() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 8)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        // Another page starts at its top.
        .id(page?.title ?? "")
        .frame(maxHeight: contentHeight)
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .scrollIndicators(.hidden)
        .accessibilityIdentifier("filter-content")
    }

    // MARK: Header

    @ViewBuilder private var header: some View {
        if textSize.isAccessibilitySize {
            VStack(spacing: 8) {
                HStack { lead; Spacer(minLength: 8); closeButton }
                title
            }
        } else {
            ZStack {
                title.padding(.horizontal, 84)
                HStack { lead; Spacer(minLength: 8); closeButton }
            }
        }
    }

    private var title: some View {
        Text(page?.title ?? L10n.People.filterTitle)
            .font(.lexend(18, .semibold, relativeTo: .headline))
            .foregroundStyle(theme.ink)
            .multilineTextAlignment(.center)
            .accessibilityAddTraits(.isHeader)
            .accessibilityFocused($titleFocused)
    }

    private var lead: some View {
        let onPage = page != nil
        return Button(action: onPage ? back : reset) {
            HStack(spacing: 6) {
                RefinedIcon(onPage ? .chevronLeft : .rotateCcw, size: onPage ? 20 : 18, lineWidth: onPage ? 2.4 : 2)
                    .flipsForRightToLeftLayoutDirection(onPage)
                Text(onPage ? L10n.Common.back : L10n.People.filterReset).font(RefinedText.choice)
            }
            .foregroundStyle(theme.accent)
            .frame(minWidth: 72, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityIdentifier(onPage ? "filter-page-back" : "reset-filter")
    }

    private var closeButton: some View {
        RefinedRoundButton(icon: .x, label: L10n.Shell.closeFilters, size: 40, iconSize: 20, identifier: "close-filter", action: close)
            .frame(minWidth: 44, minHeight: 44)
    }

    // MARK: Frame

    private func background(card: Bool) -> some View {
        let radius: CGFloat = 32
        let end: CGFloat = card ? radius : 0
        return UnevenRoundedRectangle(topLeadingRadius: radius, bottomLeadingRadius: end, bottomTrailingRadius: end,
                                      topTrailingRadius: radius, style: .continuous)
            .fill(theme.surface)
            .refinedFloat()
            .ignoresSafeArea(.container, edges: card ? [] : .bottom)
    }

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 10, coordinateSpace: .global)
            .onChanged { drag = max(0, $0.translation.height) }
            .onEnded { value in
                if value.translation.height > 80 || value.predictedEndTranslation.height > 220 { close() }
                withAnimation(Motion.small(reduced: reduced)) { drag = 0 }
            }
    }

    private func leave() {
        if page == nil { close() } else { back() }
    }
}

// MARK: Rows

/// One filter: its icon, name and value, and the control below. With `open` the head leads to the full list.
struct RefinedFilterRow<Content: View>: View {
    @Environment(\.theme) private var theme
    let icon: LucideIcon
    let title: String
    var value: String? = nil
    var identifier = ""
    var open: (() -> Void)? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let open {
                Button(action: open) { head }
                    .buttonStyle(.pressableFlat)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(title)
                    .accessibilityValue(value ?? "")
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction(.default, open)
                    .accessibilityIdentifier(identifier)
            } else {
                head.accessibilityElement(children: .combine)
            }
            content()
        }
        .accessibilityElement(children: .contain)
    }

    private var head: some View {
        HStack(spacing: 10) {
            RefinedIcon(icon, size: 20).foregroundStyle(theme.accent)
            Text(title).font(RefinedText.bodyStrong).foregroundStyle(theme.ink)
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let value { Text(value).font(RefinedText.value).foregroundStyle(theme.muted) }
            if open != nil {
                RefinedIcon(.chevronRight, size: 18).foregroundStyle(theme.muted).flipsForRightToLeftLayoutDirection(true)
            }
        }
        .frame(minHeight: open == nil ? 28 : 44)
        .contentShape(Rectangle())
    }
}

/// In place of a control that first needs a detail from you ("Add your birth year first …").
struct RefinedFilterSetup: View {
    @Environment(\.theme) private var theme
    @Environment(\.refinedField) private var field
    let text: String
    var identifier = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(text).font(RefinedText.value).foregroundStyle(theme.ink)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .background(field ?? theme.surfaceStrong, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityIdentifier(identifier)
    }
}

/// "Sort, Nearby first ›" in a `RefinedFormGroup`: opens a page of the sheet.
struct RefinedFilterListRow: View {
    @Environment(\.theme) private var theme
    let icon: LucideIcon
    let title: String
    var value = ""
    /// The line above every row but the first of a group.
    var line = false
    var identifier = ""
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 10) {
                RefinedIcon(icon, size: 20).foregroundStyle(theme.accent)
                Text(title).font(RefinedText.body).foregroundStyle(theme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .layoutPriority(1)
                Text(value).font(RefinedText.value).foregroundStyle(theme.muted).lineLimit(2)
                RefinedIcon(.chevronRight, size: 18).foregroundStyle(theme.muted).flipsForRightToLeftLayoutDirection(true)
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 6)
            .padding(.leading, 16)
            .padding(.trailing, 14)
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .overlay(alignment: .top) {
            if line { Rectangle().fill(theme.line).frame(height: 1) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, open)
        .accessibilityIdentifier(identifier)
    }
}

struct RefinedFilterSearch: View {
    @Environment(\.theme) private var theme
    let label: String
    @Binding var text: String
    var identifier = ""

    var body: some View {
        HStack(spacing: 10) {
            RefinedIcon(.search, size: 20).foregroundStyle(theme.muted)
            TextField("", text: $text, prompt: Text(label).foregroundStyle(theme.muted))
                .textFieldStyle(.plain)
                .font(RefinedText.body)
                .foregroundStyle(theme.ink)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled()
                .accessibilityLabel(label)
                .accessibilityIdentifier(identifier)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 48)
        .background(theme.page, in: Capsule())
    }
}

/// A page of the sheet: one row per choice, a check on the chosen ones.
struct RefinedFilterOptions<Value: Hashable>: View {
    @Environment(\.theme) private var theme
    let label: String
    let choices: [RefinedChoice<Value>]
    /// The placeholder of a search field above the list.
    var search: String? = nil
    let isOn: (Value) -> Bool
    let choose: (Value) -> Void
    @State private var query = ""

    private var shown: [RefinedChoice<Value>] {
        let wanted = SearchText.fold(query.trimmingCharacters(in: .whitespacesAndNewlines))
        return wanted.isEmpty ? choices : choices.filter { SearchText.fold($0.title).contains(wanted) }
    }

    var body: some View {
        VStack(spacing: 14) {
            if let search { RefinedFilterSearch(label: search, text: $query, identifier: "filter-options-search") }
            if shown.isEmpty {
                Text(L10n.Shell.noResults).font(RefinedText.value).foregroundStyle(theme.muted).padding(16)
            } else {
                RefinedFormGroup {
                    ForEach(Array(shown.enumerated()), id: \.element.id) { index, choice in row(choice, line: index > 0) }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(label)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func row(_ choice: RefinedChoice<Value>, line: Bool) -> some View {
        let on = isOn(choice.value)
        return Button { choose(choice.value) } label: {
            HStack(spacing: 10) {
                if let icon = choice.icon { RefinedIcon(icon, size: 20).foregroundStyle(theme.accent) }
                Text(choice.title).font(RefinedText.body).foregroundStyle(theme.ink)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if on { RefinedIcon(.check, size: 20, lineWidth: 2.6).foregroundStyle(theme.accent) }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .frame(minHeight: 54)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .overlay(alignment: .top) {
            if line { Rectangle().fill(theme.line).frame(height: 1) }
        }
        .accessibilityLabel(choice.name ?? choice.title)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(choice.identifier)
    }
}

// MARK: Slider

/// One or two handles on a track. The arrow keys, Home and End move the focused one; VoiceOver swipes up and
/// down. With two handles neither passes the other.
struct RefinedFilterSlider: View {
    struct Handle {
        /// "Youngest age"
        let label: String
        var identifier = ""
        let value: Int
        let change: (Int) -> Void
    }

    @Environment(\.theme) private var theme
    @Environment(\.layoutDirection) private var direction
    let range: ClosedRange<Int>
    let handles: [Handle]
    /// What a value says out loud ("25 km").
    let spoken: (Int) -> String
    @State private var held: Int?
    @FocusState private var focused: Int?

    private static var size: CGFloat { 28 }

    init(range: ClosedRange<Int>, handle: Handle, spoken: @escaping (Int) -> String) {
        self.range = range
        handles = [handle]
        self.spoken = spoken
    }

    init(range: ClosedRange<Int>, lower: Handle, upper: Handle, spoken: @escaping (Int) -> String) {
        self.range = range
        handles = [lower, upper]
        self.spoken = spoken
    }

    var body: some View {
        GeometryReader { proxy in
            let room = max(1, proxy.size.width - Self.size)
            ZStack(alignment: .leading) {
                Capsule().fill(theme.surfaceStrong).frame(height: 6)
                filled(room)
                ForEach(handles.indices, id: \.self) { index in handle(index, room: room) }
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(slide(room))
            .onTapGesture { place in
                let value = value(at: place.x, room: room)
                set(nearest(to: value), value)
            }
        }
        .frame(height: 44)
    }

    private func filled(_ room: CGFloat) -> some View {
        let start = handles.count > 1 ? offset(handles[0].value, room) + Self.size / 2 : 0
        let end = offset(handles[handles.count - 1].value, room) + Self.size / 2
        return Capsule().fill(theme.accent)
            .frame(width: max(0, end - start), height: 6)
            .padding(.leading, start)
    }

    private func handle(_ index: Int, room: CGFloat) -> some View {
        let item = handles[index]
        return Circle().fill(Color.hex(0xfff3e4))
            .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
            .overlay { if focused == index { Circle().strokeBorder(theme.accent, lineWidth: 3).padding(-4) } }
            .frame(width: Self.size, height: Self.size)
            .padding(.leading, offset(item.value, room))
            .focusable()
            .focused($focused, equals: index)
            .focusEffectDisabled()
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow, .home, .end]) { press in
                key(press.key, index)
                return .handled
            }
            .accessibilityElement()
            .accessibilityLabel(item.label)
            .accessibilityValue(spoken(item.value))
            .accessibilityAdjustableAction { move in
                switch move {
                case .increment: set(index, item.value + 1)
                case .decrement: set(index, item.value - 1)
                @unknown default: break
                }
            }
            .accessibilityIdentifier(item.identifier)
    }

    // MARK: Values

    private func offset(_ value: Int, _ room: CGFloat) -> CGFloat {
        let steps = max(1, range.upperBound - range.lowerBound)
        return room * CGFloat(value - range.lowerBound) / CGFloat(steps)
    }

    /// `x` counts from the left; in right-to-left languages the smallest value is at the right.
    private func value(at x: CGFloat, room: CGFloat) -> Int {
        let along = (x - Self.size / 2) / room
        let part = min(1, max(0, direction == .rightToLeft ? 1 - along : along))
        let steps = CGFloat(range.upperBound - range.lowerBound)
        return range.lowerBound + Int((part * steps).rounded())
    }

    private func nearest(to value: Int) -> Int {
        guard handles.count > 1 else { return 0 }
        let low = handles[0].value
        let high = handles[1].value
        if low == high { return value > high ? 1 : value < low ? 0 : (high == range.upperBound ? 0 : 1) }
        return abs(value - low) < abs(value - high) ? 0 : 1
    }

    private func set(_ index: Int, _ value: Int) {
        var next = min(range.upperBound, max(range.lowerBound, value))
        if handles.count > 1 { next = index == 0 ? min(next, handles[1].value) : max(next, handles[0].value) }
        if next != handles[index].value { handles[index].change(next) }
    }

    private func slide(_ room: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { drag in
                let value = value(at: drag.location.x, room: room)
                let index = held ?? nearest(to: self.value(at: drag.startLocation.x, room: room))
                // Both handles on one place: the direction decides which one was meant.
                if held == nil, handles.count > 1, handles[0].value == handles[1].value, value == handles[0].value { return }
                let together = held == nil && handles.count > 1 && handles[0].value == handles[1].value
                let chosen = together ? (value > handles[1].value ? 1 : 0) : index
                held = chosen
                set(chosen, value)
            }
            .onEnded { _ in held = nil }
    }

    private func key(_ key: KeyEquivalent, _ index: Int) {
        let now = handles[index].value
        let forward: KeyEquivalent = direction == .rightToLeft ? .leftArrow : .rightArrow
        switch key {
        case .home: set(index, range.lowerBound)
        case .end: set(index, range.upperBound)
        case .upArrow, forward: set(index, now + 1)
        default: set(index, now - 1)
        }
    }
}

// MARK: Interests and tags

/// The chosen ones first, then what goes with them; the head opens all of them.
struct RefinedInterestFilterRow: View {
    let options: [String]
    @Binding var selected: [String]
    let mine: Set<String>
    /// Events and spaces have tags, people have interests.
    var tags = false
    let open: () -> Void

    var body: some View {
        if !options.isEmpty {
            let chosen = RefinedInterestChoices.chosen(options, selected)
            let title = tags ? L10n.Interests.tags : L10n.Interests.title
            RefinedFilterRow(icon: tags ? .tag : .sparkles, title: title,
                             value: chosen.isEmpty ? L10n.People.filterAny : L10nFormat.number(chosen.count),
                             identifier: "filter-interests", open: open) {
                RefinedChoicePills(label: title, choices: RefinedInterestChoices.of(InterestFit.fitting(options, chosen: chosen), mine: mine),
                                   selections: $selected.asChoices(chosen))
            }
        }
    }
}

/// All of them with a search field: the page behind the row.
struct RefinedInterestFilterPage: View {
    let options: [String]
    @Binding var selected: [String]
    let mine: Set<String>

    var body: some View {
        let chosen = Set(RefinedInterestChoices.chosen(options, selected))
        RefinedFilterOptions(label: L10n.Interests.title, choices: RefinedInterestChoices.of(options, mine: mine),
                             search: L10n.Interests.searchLabel, isOn: { chosen.contains($0) },
                             choose: { selected = Interests.toggle($0, in: selected) })
    }
}

private enum RefinedInterestChoices {
    static func of(_ keys: [String], mine: Set<String>) -> [RefinedChoice<String>] {
        keys.map { key in
            let label = Interests.label(key)
            return RefinedChoice(value: key, title: label, icon: RefinedIcons.interestIcon(key: key, category: Interests.curatedEntry(key)?.category),
                                 identifier: "interest-\(key)", name: Interests.isShared(key, mine) ? L10n.Interests.a11yAlsoYours(label: label) : nil)
        }
    }

    /// The options that are on, in the order they were chosen.
    static func chosen(_ options: [String], _ selected: [String]) -> [String] {
        selected.compactMap { wanted in options.first { Interests.matchKey($0) == Interests.matchKey(wanted) } }
    }
}

private extension Binding where Value == [String] {
    /// The pills work with a set; the order of choosing stays.
    func asChoices(_ chosen: [String]) -> Binding<Set<String>> {
        Binding<Set<String>>(get: { Set(chosen) }, set: { next in
            for key in next.symmetricDifference(chosen) { wrappedValue = Interests.toggle(key, in: wrappedValue) }
        })
    }
}
