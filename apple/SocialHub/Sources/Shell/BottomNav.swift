// Bottom tab bar: 374×59 capsule, 4pt inset, active pill in accent-soft with a 1pt line ring.
// People carries the open connection-request count (hidden at 0, "9+" over 9). It is the only
// tab bar on Apple (the web's CompactNav has no native counterpart).
//
// Web counterparts: frontend/src/lib/components/BottomNav.tsx, BottomNav.css,
// frontend/src/lib/components/NavBadge.tsx, NavBadge.css,
// frontend/src/lib/themes.css (.bottom-nav colours)
import SwiftUI
import SocialHubKit

struct BottomNav: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    let active: AppSection
    var widthLimit: CGFloat = Self.maxWidth
    let select: (AppSection) -> Void

    static let height: CGFloat = 59
    static let maxWidth: CGFloat = 374
    static let splitWidth: CGFloat = 256

    private func tabWidth(_ item: AppSection) -> CGFloat? {
        guard widthLimit == Self.splitWidth else { return nil }
        let usableWidth = Self.splitWidth - 2 * CGFloat(DesignTokens.navInset) - 2
        let regularWidth = usableWidth / 5.55
        return item == .spaces ? regularWidth * 1.55 : regularWidth
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppSection.tabs) { item in
                let current = item == active
                let count = item == .people ? model.guest.requests.count : 0
                Button { select(item) } label: {
                    VStack(spacing: DesignTokens.space2) {
                        IconView(icon(for: item), size: 28)
                        Text(item.title)
                            .font(current ? TextRole.navLabelActive : TextRole.navLabel)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(current ? theme.accent : theme.controlMuted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .frame(width: tabWidth(item))
                    .background {
                        if current {
                            Capsule().fill(theme.accentSoft)
                                .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
                        }
                    }
                    .contentShape(Capsule())
                    .overlay(alignment: .top) {
                        if let badge = PendingRequest.badge(count) {
                            NavBadge(text: badge)
                                // Left edge at the tab's centre + 6pt, 2pt from the top (web .nav-badge).
                                .alignmentGuide(HorizontalAlignment.center) { $0[.leading] - 6 }
                                .padding(.top, 2)
                        }
                    }
                }
                .buttonStyle(.pressableFlat)
                .shellControlFocus("tab-\(item.rawValue)") // i18n-ignore: id
                .accessibilityLabel(count > 0 ? "\(item.title), \(PendingRequest.badgeAccessibility(count))" : item.title) // i18n-ignore: two translated parts, comma-separated
                .accessibilityValue(PendingRequest.badge(count) ?? "")
                .accessibilityAddTraits(current ? [.isSelected, .isButton] : .isButton)
                .accessibilityIdentifier("tab-\(item.rawValue)")
            }
        }
        .padding(DesignTokens.navInset)
        .padding(.horizontal, widthLimit == Self.splitWidth ? 1 : 0)
        .frame(maxWidth: widthLimit)
        .frame(height: Self.height)
        .background(Capsule().fill(theme.navBg).background(.ultraThinMaterial, in: Capsule()))
        .overlay(Capsule().strokeBorder(theme.navBorder, lineWidth: 1))
        .shadow(color: theme.navShadow, radius: DesignTokens.navShadow.blur / 2, x: DesignTokens.navShadow.x, y: DesignTokens.navShadow.y)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.A11y.mainNavigation)
    }

    private func icon(for section: AppSection) -> ShIcon {
        switch section {
        case .people: .people
        case .posts: .posts
        case .events: .events
        case .spaces: .spaces
        default: .chats
        }
    }
}

/// Accent count bubble over a tab icon, ringed in the bar colour.
struct NavBadge: View {
    @Environment(\.theme) private var theme
    let text: String

    var body: some View {
        Text(text)
            .font(.lexendFixed(11.2, .bold))
            .foregroundStyle(theme.inverse)
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 18)
            .background(Capsule().fill(theme.accent))
            .padding(2)
            .background(Capsule().fill(theme.surface))
            .fixedSize()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
