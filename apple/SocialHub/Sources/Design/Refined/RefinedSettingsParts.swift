// What the settings pages add to the rows: rows named by a `SettingsGlyph`, a section with "Learn more",
// a row that opens a sheet, a row that opens its choices, and the small button of a list.
//
//     RefinedSettingsBlock(title: …, more: [RefinedSettingsMore(label: …, text: …)]) {
//         RefinedSettingsSwitch(.bell, …, isOn: on) { change($0) }
//         RefinedSettingsPickRow(.clock, …, options: …, selection: …) { choose($0) }
//     }
//
// Web counterparts: frontend/src/lib/components/SettingsRow.tsx (SettingsSection `more`,
// SettingsSheetRow, SettingsValueRow, SettingsStatus)
import SwiftUI
import SocialHubKit

/// Opens something, or acts at once (`arrow: false`).
struct RefinedSettingsRow: View {
    let glyph: SettingsGlyph
    let title: String
    let detail: String?
    let value: String?
    let arrow: Bool
    let danger: Bool
    let identifier: String
    let action: () -> Void

    init(_ glyph: SettingsGlyph, _ title: String, detail: String? = nil, value: String? = nil, arrow: Bool = true,
         danger: Bool = false, identifier: String = "", action: @escaping () -> Void) {
        self.glyph = glyph
        self.title = title
        self.detail = detail
        self.value = value
        self.arrow = arrow
        self.danger = danger
        self.identifier = identifier
        self.action = action
    }

    var body: some View {
        if arrow {
            RefinedLinkRow(tile: .glyph(glyph), title: title, detail: detail, value: value, hue: danger ? .danger : nil,
                           identifier: identifier, action: action)
        } else {
            RefinedCommandRow(tile: .glyph(glyph), title: title, detail: detail, hue: danger ? .danger : nil,
                              identifier: identifier, action: action)
        }
    }
}

struct RefinedSettingsSwitch: View {
    let tile: RefinedTile
    let title: String
    let detail: String?
    let isOn: Bool
    let disabled: Bool
    let identifier: String
    let name: String?
    let change: (Bool) -> Void

    init(_ glyph: SettingsGlyph, _ title: String, detail: String? = nil, isOn: Bool, disabled: Bool = false,
         identifier: String = "", name: String? = nil, change: @escaping (Bool) -> Void) {
        self.init(tile: .glyph(glyph), title, detail: detail, isOn: isOn, disabled: disabled, identifier: identifier, name: name, change: change)
    }

    init(tile: RefinedTile, _ title: String, detail: String? = nil, isOn: Bool, disabled: Bool = false,
         identifier: String = "", name: String? = nil, change: @escaping (Bool) -> Void) {
        self.tile = tile
        self.title = title
        self.detail = detail
        self.isOn = isOn
        self.disabled = disabled
        self.identifier = identifier
        self.name = name
        self.change = change
    }

    var body: some View {
        RefinedSwitchRow(tile: tile, title: title, detail: detail, identifier: identifier, name: name,
                         isOn: Binding(get: { isOn }, set: { change($0) }))
            .disabled(disabled)
    }
}

/// A save or error line under the row it belongs to.
struct RefinedSettingsStatus: View {
    @Environment(\.theme) private var theme
    let text: String
    var identifier = ""

    var body: some View {
        if !text.isEmpty {
            Text(text).font(RefinedText.small).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14).padding(.top, 2).padding(.bottom, 10)
                .accessibilityAddTraits(.updatesFrequently)
                .accessibilityIdentifier(identifier)
        }
    }
}

/// A muted remark on a page or in a sheet.
struct RefinedSettingsNote: View {
    @Environment(\.theme) private var theme
    let text: String
    var identifier = ""

    init(_ text: String, identifier: String = "") {
        self.text = text
        self.identifier = identifier
    }

    var body: some View {
        Text(text).font(RefinedText.value).foregroundStyle(theme.muted)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 4)
            .accessibilityIdentifier(identifier)
    }
}

/// An explanation behind "Learn more".
struct RefinedSettingsMore: Identifiable {
    let label: String
    let text: String
    var identifier = ""
    var id: String { label + "\n" + text }
}

/// A caption, a card of rows and, with `more`, a last row that opens the explanations.
struct RefinedSettingsBlock<Content: View>: View {
    let title: String
    var more: [RefinedSettingsMore] = []
    var status = ""
    var identifier = ""
    @ViewBuilder let content: () -> Content

    var body: some View {
        RefinedSettingsSection(title: title) {
            RefinedCard {
                content()
                if !more.isEmpty {
                    RefinedSettingsSheetRow(.info, L10n.Settings.moreAbout, heading: title,
                                            identifier: identifier.isEmpty ? "" : "\(identifier)-more") { _ in
                        RefinedSettingsMoreList(items: more)
                    }
                }
            }
            RefinedSettingsStatus(text: status)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier)
    }
}

private struct RefinedSettingsMoreList: View {
    @Environment(\.theme) private var theme
    let items: [RefinedSettingsMore]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.label).font(RefinedText.bodyStrong).foregroundStyle(theme.ink)
                        .accessibilityAddTraits(.isHeader)
                    Text(item.text).font(RefinedText.body).foregroundStyle(theme.ink)
                        .accessibilityIdentifier(item.identifier)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .contain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#if os(macOS)
/// The content of an open sheet. On a Mac a sheet takes its content once, when it opens; this keeps it
/// in step with the row that opened it, so lists and buttons inside follow every change. On iPhone and
/// iPad the system updates an open sheet by itself.
@MainActor @Observable
private final class RefinedLiveContent {
    var view = AnyView(EmptyView())
}

private struct RefinedLiveView: View {
    let content: RefinedLiveContent
    var body: some View { content.view }
}
#endif

/// A row that opens a sheet with more: a list, a short form, an explanation.
struct RefinedSettingsSheetRow<Sheet: View>: View {
    @Environment(\.refinedHue) private var hue
    @State private var open = false
    #if os(macOS)
    @State private var live = RefinedLiveContent()
    #endif
    let tile: RefinedTile
    let title: String
    let detail: String?
    let value: String?
    let heading: String?
    let identifier: String
    let sheet: (_ close: @escaping () -> Void) -> Sheet

    init(_ glyph: SettingsGlyph, _ title: String, detail: String? = nil, value: String? = nil, heading: String? = nil,
         identifier: String = "", @ViewBuilder sheet: @escaping (_ close: @escaping () -> Void) -> Sheet) {
        self.init(tile: .glyph(glyph), title, detail: detail, value: value, heading: heading, identifier: identifier, sheet: sheet)
    }

    init(tile: RefinedTile, _ title: String, detail: String? = nil, value: String? = nil, heading: String? = nil,
         identifier: String = "", @ViewBuilder sheet: @escaping (_ close: @escaping () -> Void) -> Sheet) {
        self.tile = tile
        self.title = title
        self.detail = detail
        self.value = value
        self.heading = heading
        self.identifier = identifier
        self.sheet = sheet
    }

    var body: some View {
        #if os(macOS)
        let _ = follow()
        #endif
        RefinedLinkRow(tile: tile, title: title, detail: detail, value: value, identifier: identifier) {
            #if os(macOS)
            live.view = AnyView(content)
            #endif
            open = true
        }
        .refinedSheet(isPresented: $open) {
            RefinedSheet(title: heading ?? title, identifier: identifier.isEmpty ? "" : "\(identifier)-sheet", close: { open = false }) {
                #if os(macOS)
                RefinedLiveView(content: live).refinedHue(hue)
                #else
                content.refinedHue(hue)
                #endif
            }
        }
    }

    private var content: Sheet { sheet { open = false } }

    /// This row is drawn again whenever something its sheet shows has changed. The sheet follows right
    /// after, never while views are being updated.
    #if os(macOS)
    private func follow() {
        guard open else { return }
        let next = AnyView(content)
        let target = live
        Task { @MainActor in target.view = next }
    }
    #endif
}

extension RefinedChoice {
    init(_ value: Value, _ glyph: SettingsGlyph, _ title: String, detail: String? = nil, danger: Bool = false,
         swatch: Color? = nil, image: String? = nil, name: String? = nil, identifier: String = "") {
        let tile = swatch.map(RefinedTile.swatch) ?? image.map(RefinedTile.image) ?? .glyph(glyph)
        self.init(value: value, title: title, detail: detail, identifier: identifier, tile: tile, hue: danger ? .danger : nil, name: name)
    }
}

/// The choices themselves, each a row with a check mark. A choice without an identifier gets the list's
/// with its number ("app-lock-after-0").
struct RefinedSettingsChoices<Value: Hashable>: View {
    let label: String
    let options: [RefinedChoice<Value>]
    let selection: Value
    var disabled = false
    var identifier = ""
    /// An identifier for each choice by its value.
    var identify: ((Value) -> String)? = nil
    let change: (Value) -> Void

    var body: some View {
        RefinedChoiceRows(choices: named, selection: Binding(get: { selection }, set: { change($0) }))
            .disabled(disabled)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(label)
    }

    private var named: [RefinedChoice<Value>] {
        options.enumerated().map { index, option in
            var option = option
            if let identify { option.identifier = identify(option.value) }
            else if option.identifier.isEmpty, !identifier.isEmpty { option.identifier = "\(identifier)-\(index)" }
            return option
        }
    }
}

/// Shows the current choice and opens the choices.
struct RefinedSettingsPickRow<Value: Hashable>: View {
    let glyph: SettingsGlyph
    let title: String
    let detail: String?
    let options: [RefinedChoice<Value>]
    let selection: Value
    let identifier: String
    /// A short form of the current choice for the row.
    let display: String?
    let change: (Value) -> Void

    init(_ glyph: SettingsGlyph, _ title: String, detail: String? = nil, options: [RefinedChoice<Value>], selection: Value,
         identifier: String = "", display: String? = nil, change: @escaping (Value) -> Void) {
        self.glyph = glyph
        self.title = title
        self.detail = detail
        self.options = options
        self.selection = selection
        self.identifier = identifier
        self.display = display
        self.change = change
    }

    var body: some View {
        let current = options.first { $0.value == selection }
        RefinedSettingsSheetRow(tile: tile(current), title, detail: detail, value: display ?? current?.title, identifier: identifier) { close in
            RefinedSettingsChoices(label: title, options: options, selection: selection, identifier: identifier) { value in
                change(value)
                close()
            }
        }
    }

    /// A palette shows its own colour in the row.
    private func tile(_ current: RefinedChoice<Value>?) -> RefinedTile {
        if case .swatch? = current?.tile, let tile = current?.tile { return tile }
        return .glyph(glyph)
    }
}

/// The button of a list row or under a form ("Undo", "Unblock", "Create a recovery key").
struct RefinedSmallButton: View {
    enum Kind { case plain, primary, danger }

    @Environment(\.theme) private var theme
    @Environment(\.refinedField) private var field
    @Environment(\.isEnabled) private var enabled
    let title: String
    var kind = Kind.plain
    /// As wide as the page.
    var wide = false
    /// The full name where the short word alone says too little ("Unblock Robin").
    var name: String? = nil
    var identifier = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(RefinedText.caption).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(ink)
                .padding(.horizontal, 16).padding(.vertical, 8)
                .frame(maxWidth: wide ? .infinity : nil, minHeight: 44)
                .background(fill, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.pressableFlat)
        .opacity(enabled ? 1 : 0.5)
        .accessibilityLabel(name ?? title)
        .accessibilityIdentifier(identifier)
    }

    private var ink: Color {
        switch kind {
        case .plain: theme.ink
        case .primary: theme.inverse
        case .danger: theme.error
        }
    }

    private var fill: Color {
        switch kind {
        case .plain: field ?? theme.surfaceStrong
        case .primary: theme.accent
        case .danger: theme.error.opacity(0.16)
        }
    }
}
