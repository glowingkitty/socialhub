// The bottom bar (a solid capsule without a line, the current section in a soft pill), the round plus
// button beside it, and the view buttons: one pill for search, grid or list, map and filter, which folds
// to a small tab at the edge of the screen. The shell draws them through BottomNav, FloatingAddButton
// and SectionViewButtons while the switch is on, with today's identifiers and spoken names.
//
// Web counterparts: frontend/src/lib/components/BottomNav.tsx, BottomNav.css, ViewControls.tsx,
// AppShell.css (`.add-fab`, `.view-pill`, refined)
import SwiftUI
import SocialHubKit

struct RefinedBarItem: Identifiable {
    let id: String
    let icon: ShIcon
    let title: String
    /// Drawn instead of `icon`.
    var lucide: LucideIcon? = nil
    /// The count over the icon, and how VoiceOver says it.
    var badge: String? = nil
    var badgeLabel: String? = nil
}

struct RefinedBottomBar: View {
    @Environment(\.theme) private var theme
    let items: [RefinedBarItem]
    let current: String
    var widthLimit: CGFloat = Self.maxWidth
    let select: (String) -> Void

    static let height: CGFloat = RefinedTokens.bottomNavHeight
    static let maxWidth: CGFloat = 420

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items) { item in
                let on = item.id == current
                Button { select(item.id) } label: { tab(item, on: on) }
                    .buttonStyle(.pressableFlat)
                    .shellControlFocus("tab-\(item.id)") // i18n-ignore: id
                    #if os(iOS)
                    // The bar's words stay small; a long press shows them large.
                    .accessibilityShowsLargeContentViewer { Text(item.title) }
                    #endif
                    .accessibilityLabel([item.title, item.badgeLabel].compactMap { $0 }.joined(separator: ", ")) // i18n-ignore: two translated parts
                    .accessibilityValue(item.badge ?? "")
                    .accessibilityAddTraits(on ? [.isSelected, .isButton] : .isButton)
                    .accessibilityIdentifier("tab-\(item.id)")
            }
        }
        .padding(4)
        .frame(maxWidth: widthLimit)
        .frame(height: Self.height)
        .background(Capsule().fill(theme.navBg).refinedFloat(RefinedTokens.navShadow))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.A11y.mainNavigation)
    }

    private func tab(_ item: RefinedBarItem, on: Bool) -> some View {
        VStack(spacing: 4) {
            if let lucide = item.lucide { RefinedIcon(lucide, size: 22, lineWidth: 2.4) } else { IconView(item.icon, size: 22) }
            Text(item.title)
                .font(.lexendFixed(RefinedTokens.fontNavLabel, on ? .semibold : .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(on ? theme.accent : theme.muted)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { if on { Capsule().fill(theme.accentSoft) } }
        .contentShape(Capsule())
        .overlay(alignment: .top) {
            if let badge = item.badge {
                NavBadge(text: badge)
                    .alignmentGuide(HorizontalAlignment.center) { $0[.leading] - 4 }
                    .padding(.top, 2)
            }
        }
    }
}

/// The plus. Its name says what it adds in this section.
struct RefinedAddButton: View {
    let label: String
    var identifier = "add-fab"
    let action: () -> Void

    var body: some View {
        RefinedRoundButton(icon: .plus, label: label, tone: .primary, size: RefinedTokens.addButton, iconSize: 26,
                           floating: true, identifier: identifier, action: action)
    }
}

struct RefinedViewButton: Identifiable {
    /// Also the control's name for keyboard focus ("filter", "map", "grid").
    let id: String
    let icon: LucideIcon
    let label: String
    var value = ""
    var active = false
    /// A number over the icon; `marked` alone shows a dot.
    var count = 0
    var marked = false
    let identifier: String
    let action: () -> Void
}

struct RefinedViewButtons: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let buttons: [RefinedViewButton]
    var collapsed = false
    /// Beside the narrow bar of the list column there is only room for a column.
    var column = false
    /// From the pill to the screen's edge, where the folded tab sits.
    var edge: CGFloat = 16
    /// Nil: the pill never folds.
    var expand: (() -> Void)? = nil

    static let size: CGFloat = RefinedTokens.floatButton
    private var folded: Bool { collapsed && expand != nil }

    var body: some View {
        let layout = column ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        ZStack(alignment: .bottomLeading) {
            layout {
                ForEach(buttons) { button($0) }
            }
            .padding(column ? .vertical : .horizontal, 2)
            .background(RoundedRectangle(cornerRadius: Self.size / 2, style: .continuous).fill(theme.surfaceStrong).refinedFloat())
            .offset(x: folded && !reduced ? -(edge + 60) : 0)
            .shown(!folded)
            if let expand {
                foldedTab(expand)
                    .offset(x: folded || reduced ? -edge : -(edge + 60))
                    .shown(folded)
            }
        }
        .animation(reduced ? nil : .timingCurve(0.3, 0.9, 0.3, 1, duration: 0.38), value: folded)
    }

    private func button(_ item: RefinedViewButton) -> some View {
        Button(action: item.action) {
            RefinedIcon(item.icon, size: 21)
                .foregroundStyle(item.active || item.marked ? theme.accent : theme.ink)
                .frame(width: Self.size, height: Self.size)
                .overlay(alignment: .topTrailing) { mark(item) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .shellControlFocus(item.id)
        .shellControlHover(item.id)
        .refinedTooltip(item.label)
        .accessibilityLabel(item.label)
        .accessibilityValue(item.value)
        .accessibilityAddTraits(item.active || item.marked ? .isSelected : [])
        .accessibilityIdentifier(item.identifier)
    }

    @ViewBuilder private func mark(_ item: RefinedViewButton) -> some View {
        if item.count > 0 {
            Text("\(item.count)")
                .font(.lexendFixed(11, .semibold))
                .foregroundStyle(theme.inverse)
                .padding(.horizontal, 5)
                .frame(minWidth: 18, minHeight: 18)
                .background(Capsule().fill(theme.accent))
                .offset(x: -3, y: 3)
                .accessibilityHidden(true)
        } else if item.marked {
            Circle().fill(theme.accent).frame(width: 9, height: 9).offset(x: -9, y: 9).accessibilityHidden(true)
        }
    }

    private func foldedTab(_ expand: @escaping () -> Void) -> some View {
        let shape = UnevenRoundedRectangle(bottomTrailingRadius: 24, topTrailingRadius: 24, style: .continuous)
        return Button(action: expand) {
            RefinedIcon(.slidersHorizontal, size: 20)
                .foregroundStyle(theme.accent)
                .frame(width: 44, height: Self.size)
                .background(shape.fill(theme.surfaceStrong).refinedFloat())
                .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .shellControlFocus("restore")
        .shellControlHover("restore")
        .refinedTooltip(L10n.A11y.showControls)
        .accessibilityLabel(L10n.A11y.showControls)
        .accessibilityIdentifier("show-controls")
    }
}

private extension View {
    func shown(_ visible: Bool) -> some View {
        opacity(visible ? 1 : 0).allowsHitTesting(visible).accessibilityHidden(!visible).disabled(!visible)
    }
}
