// Settings rows: a card of rows with a coloured icon tile, title and a short line beneath, and at the end
// a switch, a value, an arrow or a check mark. No lines between rows, no shadow. The tile's colour comes
// from the group (`.refinedHue(.you)`), the row's texts from the screen.
//
//     RefinedSettingsSection(title: …) {
//         RefinedCard {
//             RefinedSwitchRow(icon: .bell, title: …, isOn: $on)
//             RefinedLinkRow(icon: .globe, title: …, value: …) { open() }
//         }
//     }
//     .refinedHue(.app)
//
// Web counterparts: frontend/src/lib/components/SettingsRow.tsx, SettingsRow.css (refined)
import SwiftUI
import SocialHubKit

struct RefinedCard<Content: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.refinedField) private var field
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) { content() }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity)
            .background(field ?? theme.surface, in: RoundedRectangle(cornerRadius: RefinedTokens.radius, style: .continuous))
    }
}

/// A caption above one or more cards.
struct RefinedSettingsSection<Content: View>: View {
    @Environment(\.theme) private var theme
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(RefinedText.caption).foregroundStyle(theme.muted)
                .padding(.horizontal, 4)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// What stands in a row's coloured tile when it is not one of the Lucide icons.
enum RefinedTile {
    case icon(LucideIcon)
    /// A drawn line icon (24-unit SVG path) for names the Lucide set has no counterpart for.
    case drawing(String)
    /// An image from the asset catalogue, in its own colours (a maps app's logo).
    case image(String)
    case swatch(Color)
    /// A social network's sign in the tile's one colour.
    case network(String)

    /// The settings pages' icon of this name, as on the web (`refined-icons.ts`, else `SettingsGlyph.tsx`).
    static func glyph(_ glyph: SettingsGlyph) -> RefinedTile {
        RefinedIcons.settings[glyph.rawValue].map(RefinedTile.icon) ?? .drawing(glyph.path)
    }
}

private struct RefinedTileView: View {
    @Environment(\.theme) private var theme
    let tile: RefinedTile
    let hue: RefinedHue

    var body: some View {
        content
            .foregroundStyle(hue.ink(theme))
            .frame(width: 40, height: 40)
            .background(hue.fill(theme), in: RoundedRectangle(cornerRadius: 13, style: .continuous))
            .accessibilityHidden(true)
    }

    @ViewBuilder private var content: some View {
        switch tile {
        case .icon(let icon): RefinedIcon(icon, size: 21)
        case .drawing(let path): StrokeGlyph(path: path, size: 21, lineWidth: 2)
        case .image(let name): Image(name).resizable().scaledToFit().frame(width: 22, height: 22)
        case .swatch(let color): Circle().fill(color).frame(width: 22, height: 22)
        case .network(let service): RefinedNetworkIcon(service: service, size: 20)
        }
    }
}

/// A social network's sign in the surrounding colour.
struct RefinedNetworkIcon: View {
    let service: String
    var size: CGFloat = 20

    var body: some View {
        let asset = "crosspost-\(service == "twitter" ? "x" : service)"
        Group {
            if PlatformImage.hasAsset(asset) {
                Image(asset).renderingMode(.template).resizable().scaledToFit()
            } else {
                Text(Crosspost.badge(service)).font(.lexendFixed(size * 0.6, .bold))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// How a row looks. The rows below add what it does and what VoiceOver says.
struct RefinedRowLabel<Trailing: View>: View {
    @Environment(\.theme) private var theme
    @Environment(\.refinedHue) private var groupHue
    @Environment(\.isEnabled) private var enabled
    @Environment(\.dynamicTypeSize) private var textSize
    var icon: LucideIcon? = nil
    var tile: RefinedTile? = nil
    let title: String
    var detail: String? = nil
    var value: String? = nil
    var hue: RefinedHue? = nil
    var minHeight: CGFloat = 68
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        let hue = self.hue ?? groupHue
        HStack(spacing: 14) {
            if let tile = tile ?? icon.map(RefinedTile.icon) { RefinedTileView(tile: tile, hue: hue) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(RefinedText.bodyMedium)
                    .foregroundStyle(hue == .danger ? theme.error : theme.ink)
                if let detail { Text(detail).font(RefinedText.small).foregroundStyle(theme.muted) }
                // Beside the title there is no room for a value in very large text.
                if let value, textSize.isAccessibilitySize { Text(value).font(RefinedText.value).foregroundStyle(theme.muted) }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if let value, !textSize.isAccessibilitySize {
                RefinedAtMost(width: 154) {
                    Text(value).font(RefinedText.value).foregroundStyle(theme.muted)
                        .multilineTextAlignment(.trailing).lineLimit(2)
                }
                .layoutPriority(1)
            }
            trailing()
        }
        .padding(.vertical, 8)
        .padding(.leading, 12)
        .padding(.trailing, 14)
        .frame(minHeight: minHeight)
        .opacity(enabled ? 1 : 0.55)
        .contentShape(Rectangle())
    }
}

/// As wide as its one child needs, up to a limit (`frame(maxWidth:)` would always take the limit).
private struct RefinedAtMost: Layout {
    let width: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        subviews.first?.sizeThatFits(.init(width: min(proposal.width ?? width, width), height: proposal.height)) ?? .zero
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: .init(width: bounds.width, height: bounds.height))
    }
}

/// A switch. The whole row turns it.
struct RefinedSwitchRow: View {
    @Environment(\.reducedMotion) private var reduced
    var icon: LucideIcon? = nil
    var tile: RefinedTile? = nil
    let title: String
    var detail: String? = nil
    var hue: RefinedHue? = nil
    var identifier = ""
    /// A fuller spoken name than the title ("Videos on mobile data").
    var name: String? = nil
    @Binding var isOn: Bool

    var body: some View {
        Button { animate(reduced, Motion.small(reduced:)) { isOn.toggle() } } label: {
            RefinedRowLabel(icon: icon, tile: tile, title: title, detail: detail, hue: hue) { RefinedSwitch(isOn: isOn) }
        }
        .buttonStyle(.pressableFlat)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name ?? title)
        .accessibilityValue(isOn ? L10n.Common.on : L10n.Common.off)
        .accessibilityHint(detail ?? "")
        .accessibilityAddTraits([.isButton, .isToggle])
        .accessibilityAction { isOn.toggle() }
        .accessibilityIdentifier(identifier)
    }
}

/// The drawn switch; the control around it carries the state.
struct RefinedSwitch: View {
    @Environment(\.theme) private var theme
    let isOn: Bool

    var body: some View {
        Capsule().fill(isOn ? theme.accent : theme.surfaceStrong)
            .frame(width: 52, height: 32)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle().fill(isOn ? theme.inverse : theme.muted).frame(width: 24, height: 24).padding(4)
            }
            .accessibilityHidden(true)
    }
}

/// Opens a page, a sheet or, with `external`, a website.
struct RefinedLinkRow: View {
    @Environment(\.theme) private var theme
    var icon: LucideIcon? = nil
    var tile: RefinedTile? = nil
    let title: String
    var detail: String? = nil
    var value: String? = nil
    var hue: RefinedHue? = nil
    var external = false
    /// The rows of the settings menu itself are a little lower.
    var menu = false
    var identifier = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            RefinedRowLabel(icon: icon, tile: tile, title: title, detail: detail, value: value, hue: hue, minHeight: menu ? 60 : 68) {
                RefinedIcon(external ? .externalLink : .chevronRight, size: 20).foregroundStyle(theme.muted)
            }
        }
        .buttonStyle(.pressableFlat)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value ?? "")
        .accessibilityHint(detail ?? "")
        .accessibilityAddTraits(external ? .isLink : .isButton)
        .accessibilityAction(.default, action)
        .accessibilityIdentifier(identifier)
    }
}

/// Only shows something ("Version 2.0").
struct RefinedValueRow: View {
    var icon: LucideIcon? = nil
    var tile: RefinedTile? = nil
    let title: String
    var detail: String? = nil
    let value: String
    var hue: RefinedHue? = nil
    var identifier = ""

    var body: some View {
        RefinedRowLabel(icon: icon, tile: tile, title: title, detail: detail, value: value, hue: hue) { EmptyView() }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier(identifier)
    }
}

/// Does something at once ("Sign out"), without an arrow.
struct RefinedCommandRow: View {
    var icon: LucideIcon? = nil
    var tile: RefinedTile? = nil
    let title: String
    var detail: String? = nil
    var hue: RefinedHue? = nil
    var identifier = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            RefinedRowLabel(icon: icon, tile: tile, title: title, detail: detail, hue: hue) { EmptyView() }
        }
        .buttonStyle(.pressableFlat)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityHint(detail ?? "")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, action)
        .accessibilityIdentifier(identifier)
    }
}

struct RefinedChoice<Value: Hashable>: Identifiable {
    var id: Value { value }
    let value: Value
    let title: String
    var detail: String? = nil
    var icon: LucideIcon? = nil
    var identifier = ""
    var tile: RefinedTile? = nil
    var hue: RefinedHue? = nil
    /// A fuller spoken name than the title.
    var name: String? = nil
}

/// One of several choices, each a row of its own (outside a card, or in a sheet).
struct RefinedChoiceRows<Value: Hashable>: View {
    @Environment(\.theme) private var theme
    @Environment(\.refinedField) private var field
    @Environment(\.reducedMotion) private var reduced
    let choices: [RefinedChoice<Value>]
    @Binding var selection: Value

    var body: some View {
        VStack(spacing: 8) {
            ForEach(choices) { row($0) }
        }
    }

    private func row(_ choice: RefinedChoice<Value>) -> some View {
        let on = choice.value == selection
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Button { select(choice.value) } label: {
            RefinedRowLabel(icon: choice.icon, tile: choice.tile, title: choice.title, detail: choice.detail, hue: choice.hue) {
                RefinedIcon(.check, size: 20, lineWidth: 2.4).foregroundStyle(theme.accent).opacity(on ? 1 : 0)
            }
            .background(on ? theme.accent.opacity(0.12) : field ?? theme.surface, in: shape)
            .overlay { shape.strokeBorder(theme.accent, lineWidth: on ? 2 : 0).opacity(on ? 1 : 0) }
        }
        .buttonStyle(.pressableFlat)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(choice.name ?? choice.title)
        .accessibilityHint(choice.detail ?? "")
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { select(choice.value) }
        .accessibilityIdentifier(choice.identifier)
    }

    private func select(_ value: Value) {
        animate(reduced, Motion.small(reduced:)) { selection = value }
    }
}

/// A short remark between cards.
struct RefinedNotice: View {
    @Environment(\.theme) private var theme
    var icon: LucideIcon? = nil
    let text: String
    /// Something is blocked or at risk.
    var warning = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if let icon { RefinedIcon(icon, size: 18).foregroundStyle(theme.accent) }
            Text(text).font(RefinedText.value).foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(warning ? theme.error.opacity(0.14) : theme.surfaceStrong, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
