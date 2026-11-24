// Bottom tab bar: 374×59 capsule, 4pt inset, active pill in accent-soft with a 1pt line ring.
//
// Web counterparts: frontend/src/lib/components/BottomNav.tsx, BottomNav.css,
// frontend/src/lib/themes.css (.bottom-nav colours)
import SwiftUI
import SocialHubKit

struct BottomNav: View {
    @Environment(\.theme) private var theme
    let active: AppSection
    var widthLimit: CGFloat = Self.maxWidth
    let select: (AppSection) -> Void

    static let height: CGFloat = 59
    static let maxWidth: CGFloat = 374

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppSection.tabs) { item in
                let current = item == active
                Button { select(item) } label: {
                    VStack(spacing: 2) {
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
                }
                .buttonStyle(.pressableFlat)
                .shellControlFocus("tab-\(item.rawValue)")
                .accessibilityLabel(item.title)
                .accessibilityAddTraits(current ? [.isSelected, .isButton] : .isButton)
                .accessibilityIdentifier("tab-\(item.rawValue)")
            }
        }
        .padding(4)
        .frame(maxWidth: widthLimit)
        .frame(height: Self.height)
        .background(Capsule().fill(theme.navBg).background(.ultraThinMaterial, in: Capsule()))
        .overlay(Capsule().strokeBorder(theme.navBorder, lineWidth: 1))
        .shadow(color: Color.hex(0x242e25, alpha: 0x26), radius: 17, x: 0, y: 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Main navigation")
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
