// The shared settings row (owner, 23 Dec 2026): an icon tile on the left, a short label, at most one
// short line below, and the control inside the row on the right (switch, current value with an
// arrow, check mark, or arrow). Every settings screen and option list uses it, so labels share one
// leading edge on iPhone, iPad and Mac. Sections group rows in one card under an icon heading;
// longer explanations sit behind "Learn more"; lists and choices open in the bottom sheet.
// Web counterparts: frontend/src/lib/components/SettingsRow.tsx and SettingsRow.css (same
// geometry: 40 pt icon tile, 12 pt gap, 56 pt minimum height, 18 pt card corners).
import SwiftUI
import SocialHubKit

/// The 40 pt icon tile. `path` is a 24×24 stroke path (SettingsGlyph, SettingsGroup.iconPath).
struct SettingsRowIcon: View {
    @Environment(\.theme) private var theme
    let path: String
    var danger = false
    /// A colour swatch instead of the line icon (palettes; web `.settings-swatch`).
    var swatch: Color? = nil
    /// An asset image instead of the line icon (maps app logos).
    var image: String? = nil

    var body: some View {
        let tint = danger ? theme.error : theme.accent
        Group {
            if let swatch {
                Circle().fill(swatch).frame(width: 22, height: 22)
                    .overlay(Circle().strokeBorder(theme.surface, lineWidth: 2))
            } else if let image {
                Image(image).resizable().scaledToFit().frame(width: 22, height: 22)
            } else {
                StrokeGlyph(path: path, size: 22)
            }
        }
            .foregroundStyle(tint)
            .frame(width: 40, height: 40)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tint.opacity(0.14)))
            .accessibilityHidden(true)
    }
}

/// Label and at most one short line, on one leading edge.
struct SettingsRowText: View {
    @Environment(\.theme) private var theme
    let label: String
    var detail: String? = nil
    var danger = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.lexend(16, .semibold))
                .foregroundStyle(danger ? theme.error : theme.ink)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if let detail, !detail.isEmpty {
                Text(detail)
                    .font(.lexend(13.6, relativeTo: .footnote))
                    .foregroundStyle(theme.muted)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SettingsRowFrame<Leading: View, Trailing: View>: View {
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            leading
            trailing
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }
}

private struct SettingsArrow: View {
    @Environment(\.theme) private var theme
    var body: some View {
        StrokeGlyph(path: "m9 5 7 7-7 7", size: 18, lineWidth: 2) // i18n-ignore: SVG path
            .foregroundStyle(theme.muted)
    }
}

/// A row that opens something (arrow), shows a value, or acts at once (`arrow: false`).
struct SettingsRow: View {
    @Environment(\.theme) private var theme
    let icon: String
    let label: String
    var detail: String? = nil
    var value: String? = nil
    var arrow = true
    var danger = false
    /// A row that shows its detail on tap: VoiceOver reads expanded or collapsed (web aria-expanded).
    var expanded: Bool? = nil
    var identifier: String? = nil
    var swatch: Color? = nil
    let action: () -> Void

    init(_ glyph: SettingsGlyph, _ label: String, detail: String? = nil, value: String? = nil, arrow: Bool = true,
         danger: Bool = false, expanded: Bool? = nil, identifier: String? = nil, action: @escaping () -> Void) {
        self.init(path: glyph.path, label, detail: detail, value: value, arrow: arrow, danger: danger, expanded: expanded,
                  identifier: identifier, action: action)
    }

    init(path: String, _ label: String, detail: String? = nil, value: String? = nil, arrow: Bool = true,
         danger: Bool = false, expanded: Bool? = nil, identifier: String? = nil, action: @escaping () -> Void) {
        icon = path
        self.label = label
        self.detail = detail
        self.value = value
        self.arrow = arrow
        self.danger = danger
        self.expanded = expanded
        self.identifier = identifier
        self.action = action
    }

    private var spokenValue: String {
        let state = expanded.map { $0 ? L10n.Common.expanded : L10n.Common.collapsed }
        return [value, state].compactMap { $0 }.joined(separator: ", ")
    }

    var body: some View {
        Button(action: action) {
            SettingsRowFrame {
                SettingsRowIcon(path: icon, danger: danger, swatch: swatch)
                SettingsRowText(label: label, detail: detail, danger: danger)
            } trailing: {
                HStack(spacing: 4) {
                    if let value {
                        Text(value)
                            .font(.lexend(14.4))
                            .foregroundStyle(theme.muted)
                            .lineLimit(1)
                            .accessibilityHidden(true)
                    }
                    if arrow { SettingsArrow() }
                }
            }
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(label)
        .accessibilityValue(spokenValue)
        .accessibilityHint(detail ?? "")
        .accessibilityIdentifier(identifier ?? "")
    }
}

/// A row that only shows something (your username), with no action (web `SettingsInfoRow`).
struct SettingsInfoRow: View {
    let icon: String
    let label: String
    var detail: String? = nil
    var identifier: String? = nil

    init(_ glyph: SettingsGlyph, _ label: String, detail: String? = nil, identifier: String? = nil) {
        icon = glyph.path
        self.label = label
        self.detail = detail
        self.identifier = identifier
    }

    var body: some View {
        HStack(spacing: 12) {
            SettingsRowIcon(path: icon)
            SettingsRowText(label: label, detail: detail)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 56)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier ?? "")
    }
}

/// The switch drawn in the app's colours (web `.settings-row-switch`).
struct SettingsSwitchKnob: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let isOn: Bool

    var body: some View {
        Capsule()
            .fill(isOn ? theme.accent : theme.line)
            .frame(width: 46, height: 28)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle().fill(Color.white).frame(width: 22, height: 22)
                    .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
                    .padding(3)
            }
            .animation(reduced ? nil : .easeOut(duration: 0.2), value: isOn)
            .accessibilityHidden(true)
    }
}

/// A row with an on/off switch; the whole row toggles it. VoiceOver reads it as a switch
/// (toggle trait, value On/Off), like the web's `role="switch"` checkbox.
struct SettingsSwitchRow: View {
    let icon: String
    let label: String
    var detail: String? = nil
    let isOn: Bool
    var disabled = false
    var identifier: String? = nil
    /// A fuller spoken name than the label (web `name`), e.g. "Videos on mobile data".
    var name: String? = nil
    /// A leading view in place of the glyph tile (web `icon` as any node), e.g. a service badge.
    var badge: AnyView? = nil
    let change: (Bool) -> Void

    init(_ glyph: SettingsGlyph, _ label: String, detail: String? = nil, isOn: Bool, disabled: Bool = false,
         identifier: String? = nil, name: String? = nil, change: @escaping (Bool) -> Void) {
        self.init(path: glyph.path, label, detail: detail, isOn: isOn, disabled: disabled, identifier: identifier, name: name, change: change)
    }

    init(path: String, _ label: String, detail: String? = nil, isOn: Bool, disabled: Bool = false,
         identifier: String? = nil, name: String? = nil, badge: AnyView? = nil, change: @escaping (Bool) -> Void) {
        icon = path
        self.badge = badge
        self.name = name
        self.label = label
        self.detail = detail
        self.isOn = isOn
        self.disabled = disabled
        self.identifier = identifier
        self.change = change
    }

    var body: some View {
        Button { change(!isOn) } label: {
            SettingsRowFrame {
                if let badge { badge } else { SettingsRowIcon(path: icon) }
                SettingsRowText(label: label, detail: detail)
            } trailing: {
                SettingsSwitchKnob(isOn: isOn)
            }
        }
        .buttonStyle(.pressableFlat)
        .disabled(disabled)
        .opacity(disabled ? 0.55 : 1)
        .accessibilityLabel(name ?? label)
        .accessibilityValue(isOn ? L10n.Common.on : L10n.Common.off)
        .accessibilityHint(detail ?? "")
        .accessibilityAddTraits(isOn ? [.isToggle, .isSelected] : [.isToggle])
        .accessibilityIdentifier(identifier ?? "")
    }
}

/// A hairline between rows that one view draws together inside a `SettingsCard`.
struct SettingsHairline: View {
    @Environment(\.theme) private var theme
    var body: some View { Rectangle().fill(theme.line).frame(height: 1) }
}

/// A save or error line inside a card, under the row it belongs to (web `.settings-status`).
struct SettingsRowStatus: View {
    @Environment(\.theme) private var theme
    let text: String
    var identifier: String? = nil

    var body: some View {
        if !text.isEmpty {
            Text(text)
                .font(.lexend(13.6, relativeTo: .footnote))
                .foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14).padding(.bottom, 10)
                .accessibilityAddTraits(.updatesFrequently)
                .accessibilityIdentifier(identifier ?? "")
        }
    }
}

/// One choice of several, as full-width rows with a check mark on the selected one.
struct SettingsChoice<Value: Hashable>: Identifiable {
    let value: Value
    let icon: String
    let label: String
    var detail: String? = nil
    /// Destructive choices (delete) draw the icon and label in the danger colour.
    var danger = false
    var swatch: Color? = nil
    var image: String? = nil
    /// A fuller spoken name than the short label (web `ChoiceOption.name`).
    var name: String? = nil
    var id: Value { value }

    init(_ value: Value, _ glyph: SettingsGlyph, _ label: String, detail: String? = nil, danger: Bool = false,
         swatch: Color? = nil, image: String? = nil, name: String? = nil) {
        self.value = value
        self.name = name
        icon = glyph.path
        self.label = label
        self.detail = detail
        self.danger = danger
        self.swatch = swatch
        self.image = image
    }
}

struct SettingsChoiceRows<Value: Hashable>: View {
    @Environment(\.theme) private var theme
    let label: String
    let options: [SettingsChoice<Value>]
    let selection: Value
    var disabled = false
    /// Inside a `SettingsCard`: hairlines between rows and a tint on the selected one. Otherwise
    /// (a choices sheet) separate rounded rows, the selected one tinted with a 2 pt accent ring,
    /// like the web `.settings-rows` / `[data-grouped]`.
    var grouped = false
    var identifier: String? = nil
    /// An identifier per choice by its value (default: `identifier-index`).
    var identify: ((Value) -> String)? = nil
    let change: (Value) -> Void

    var body: some View {
        VStack(spacing: grouped ? 0 : 8) {
            ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                if grouped && index > 0 { Rectangle().fill(theme.line).frame(height: 1) }
                let selected = option.value == selection
                let shape = RoundedRectangle(cornerRadius: grouped ? 0 : 16, style: .continuous)
                Button { change(option.value) } label: {
                    SettingsRowFrame {
                        SettingsRowIcon(path: option.icon, danger: option.danger, swatch: option.swatch, image: option.image)
                        SettingsRowText(label: option.label, detail: option.detail, danger: option.danger)
                    } trailing: {
                        StrokeGlyph(path: "m5 12.5 4.5 4.5L19 7.5", size: 20, lineWidth: 2.2) // i18n-ignore: SVG path
                            .foregroundStyle(theme.accent)
                            .opacity(selected ? 1 : 0)
                    }
                    .background(shape.fill(selected ? theme.accent.opacity(0.12) : (grouped ? Color.clear : theme.surface)))
                    .overlay(shape.strokeBorder(theme.accent, lineWidth: selected && !grouped ? 2 : 0))
                    .shadow(color: grouped ? .clear : theme.shadow, radius: 2, y: 1)
                }
                .buttonStyle(.pressableFlat)
                .disabled(disabled)
                .accessibilityLabel(option.name ?? option.label)
                .accessibilityHint(option.detail ?? "")
                .accessibilityAddTraits(selected ? [.isSelected] : [])
                .accessibilityIdentifier(identify?(option.value) ?? identifier.map { "\($0)-\(index)" } ?? "")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

/// An explanation behind "Learn more": the row's label and the full text.
struct SettingsMore: Identifiable {
    let label: String
    let text: String
    /// Kept on the text, so tests and VoiceOver find a note that moved behind "Learn more".
    var identifier: String? = nil
    var id: String { label + "\n" + text }
}

/// The card that holds a section's rows (hairlines between them).
struct SettingsCard<Content: View>: View {
    @Environment(\.theme) private var theme
    @ViewBuilder let content: Content

    var body: some View {
        _VariadicView.Tree(SettingsCardLayout(line: theme.line)) { content }
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .shadow(color: theme.shadow, radius: 9, y: 5)
    }
}

private struct SettingsCardLayout: _VariadicView_MultiViewRoot {
    let line: Color
    @ViewBuilder func body(children: _VariadicView.Children) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(children.enumerated()), id: \.element.id) { index, child in
                if index > 0 { Rectangle().fill(line).frame(height: 1) }
                child
            }
        }
    }
}

/// A settings section: a large icon heading, then its rows in one card. `more` adds a
/// "Learn more" row that opens the full explanations in the bottom sheet.
struct SettingsSection<Content: View>: View {
    let icon: SettingsGlyph
    let title: String
    var more: [SettingsMore] = []
    var status: String = ""
    var identifier: String? = nil
    @ViewBuilder let content: Content
    @State private var showMore = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(glyph: icon.path, title: title)
                .padding(.top, 6)
            SettingsCard {
                content
                if !more.isEmpty {
                    SettingsRow(.info, L10n.Settings.moreAbout, identifier: identifier.map { "\($0)-more" }) { showMore = true }
                }
            }
            if !status.isEmpty {
                SettingsStatusLine(text: status)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(identifier ?? "")
        .coverPresentation(isPresented: $showMore) {
            BottomSheet(title: title, close: { showMore = false }) {
                SettingsMoreList(items: more)
            }
        }
    }
}

struct SettingsMoreList: View {
    @Environment(\.theme) private var theme
    let items: [SettingsMore]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.label).font(.lexend(16, .bold)).foregroundStyle(theme.ink)
                    Text(item.text).font(.lexend(15.2)).foregroundStyle(theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier(item.identifier ?? "")
                }
                .accessibilityElement(children: .contain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A section's save or error line.
struct SettingsStatusLine: View {
    @Environment(\.theme) private var theme
    let text: String
    var body: some View {
        Text(text).font(.lexend(13.6, relativeTo: .footnote)).foregroundStyle(theme.muted)
            .padding(.horizontal, 4)
            .accessibilityAddTraits(.updatesFrequently)
    }
}

/// A row that opens the bottom sheet with more (a list, a short form, an explanation).
struct SettingsSheetRow<Sheet: View>: View {
    let icon: SettingsGlyph
    let label: String
    var detail: String? = nil
    var value: String? = nil
    var heading: String? = nil
    var identifier: String? = nil
    var swatch: Color? = nil
    @ViewBuilder let sheet: (_ close: @escaping () -> Void) -> Sheet
    @State private var open = false

    var body: some View {
        rowView
            .coverPresentation(isPresented: $open) {
                BottomSheet(title: heading ?? label, close: { open = false }) {
                    sheet { open = false }
                }
            }
    }

    private var rowView: some View {
        var row = SettingsRow(icon, label, detail: detail, value: value, identifier: identifier) { open = true }
        row.swatch = swatch
        return row
    }

}

/// A row that shows the current choice and opens the choices in the bottom sheet.
struct SettingsValueRow<Value: Hashable>: View {
    let icon: SettingsGlyph
    let label: String
    var detail: String? = nil
    let options: [SettingsChoice<Value>]
    let selection: Value
    var identifier: String? = nil
    /// A short form of the current choice for the row (web `display`).
    var display: String? = nil
    let change: (Value) -> Void

    var body: some View {
        let current = options.first { $0.value == selection }
        SettingsSheetRow(icon: icon, label: label, detail: detail,
                         value: display ?? current?.label, identifier: identifier, swatch: current?.swatch) { close in
            SettingsChoiceRows(label: label, options: options, selection: selection, identifier: identifier) { value in
                change(value)
                close()
            }
        }
    }
}

/// A short notice that must stay visible (something blocked, a cost, what others can see).
struct SettingsNotice: View {
    @Environment(\.theme) private var theme
    let text: String
    var warning = false
    var body: some View {
        Text(text)
            .font(.lexend(14.4))
            .foregroundStyle(theme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(warning ? theme.error.opacity(0.10) : theme.surfaceSoft))
    }
}
