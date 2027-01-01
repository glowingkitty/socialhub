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

    static let height: CGFloat = RefinedDesign.isOn ? RefinedBottomBar.height : 59
    static let maxWidth: CGFloat = RefinedDesign.isOn ? RefinedBottomBar.maxWidth : 374
    static let splitWidth: CGFloat = 256
    /// From this width (every iPad in portrait) the floating buttons fit beside the centred bar and
    /// share its row; narrower screens and phones in landscape stack them above it (web
    /// `@media (min-width: 730px) and (min-height: 500px)`).
    static func fitsButtonsBeside(_ size: CGSize) -> Bool {
        // The refined bar and its row of view buttons are wider.
        size.width >= (RefinedDesign.isOn ? 800 : 730) && size.height >= 500
    }

    var body: some View {
        if RefinedDesign.isOn { refined } else { current }
    }

    private var refined: some View {
        let obscured = model.sectionModalOpen || model.section == .addContact || model.communitySheet != nil
        let requests = model.guest.requests.count
        let items = AppSection.tabs.map { item in
            let count = item == .people ? requests : 0
            return RefinedBarItem(id: item.rawValue, icon: icon(for: item), title: item.title, lucide: item == .home ? .house : nil, badge: PendingRequest.badge(count),
                                  badgeLabel: count > 0 ? PendingRequest.badgeAccessibility(count) : nil)
        }
        return RefinedBottomBar(items: items, current: active.tab.rawValue, widthLimit: widthLimit) { id in
            if let section = AppSection(rawValue: id) { select(section) }
        }
        .accessibilityHidden(obscured)
        .allowsHitTesting(!obscured)
    }

    @ViewBuilder
    private var current: some View {
        let obscured = model.sectionModalOpen || model.section == .addContact || model.communitySheet != nil
        HStack(spacing: 0) {
            ForEach(AppSection.tabs) { item in
                let current = item == active
                let count = item == .people ? model.guest.requests.count : 0
                if obscured {
                    tabLabel(item, current: current, count: count)
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                } else {
                    Button { select(item) } label: {
                        tabLabel(item, current: current, count: count)
                    }
                    .buttonStyle(.pressableFlat)
                    .shellControlFocus("tab-\(item.rawValue)") // i18n-ignore: id
                    .accessibilityLabel(count > 0 ? "\(item.title), \(PendingRequest.badgeAccessibility(count))" : item.title) // i18n-ignore: two translated parts, comma-separated
                    .accessibilityValue(PendingRequest.badge(count) ?? "")
                    .accessibilityAddTraits(current ? [.isSelected, .isButton] : .isButton)
                    .accessibilityIdentifier("tab-\(item.rawValue)")
                }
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

    private func tabLabel(_ item: AppSection, current: Bool, count: Int) -> some View {
        VStack(spacing: DesignTokens.space2) {
            IconView(icon(for: item), size: 28)
            Text(item.title)
                .font(current ? TextRole.navLabelActive : TextRole.navLabel)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .foregroundStyle(current ? theme.accent : theme.controlMuted)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
