// Top bar: ••• menu circle on the left; share tab tucked under the 67pt own-profile avatar
// on the right. No bar of its own: a page-coloured fade behind the controls.
//
// Web counterparts: frontend/src/lib/components/AppShell.tsx (.app-header), AppShell.css,
// frontend/src/lib/scrollEdges.ts (fade behind fixed controls)
import SwiftUI
import SocialHubKit

struct TopBar: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var openMenu: () -> Void
    var openShare: () -> Void
    var openProfile: () -> Void

    static let height: CGFloat = 80

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            Button(action: openMenu) {
                UtilityCircle { IconView(.more, width: 26, height: 5.2) }
            }
            .buttonStyle(.pressable)
            .shellControlFocus("menu")
            .accessibilityLabel("Open menu")
            .accessibilityIdentifier("open-menu")
            .padding(.top, 16)

            Spacer(minLength: 0)

            HStack(alignment: .top, spacing: 0) {
                Button(action: openShare) {
                    IconView(.share, size: 18)
                        .foregroundStyle(theme.accent)
                        .padding(.leading, 16)
                        .frame(width: 57, height: 35, alignment: .leading)
                        .background(UnevenRoundedRectangle(topLeadingRadius: 40, bottomLeadingRadius: 40).fill(theme.surfaceStrong))
                        .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
                }
                .buttonStyle(.pressable)
                .shellControlFocus("share")
                .accessibilityLabel("Share your profile")
                .accessibilityIdentifier("share-profile")
                .padding(.top, 22.5)
                .padding(.trailing, -5)
                .zIndex(0)

                Button(action: openProfile) {
                    PersonPhoto(person: model.state.me, size: 67, ring: 3)
                        .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
                }
                .buttonStyle(.pressable)
                .shellControlFocus("profile")
                .accessibilityLabel("Your profile")
                .accessibilityIdentifier("my-profile")
                .padding(.top, 6.5)
                .zIndex(1)
            }
        }
        .padding(.leading, 15)
        .padding(.trailing, 5)
        .frame(height: Self.height, alignment: .top)
    }
}

/// Page-coloured fade behind fixed controls so content scrolls "under" them.
struct EdgeFade: View {
    @Environment(\.theme) private var theme
    enum Edge { case top, bottom }
    let edge: Edge
    var height: CGFloat
    var body: some View {
        LinearGradient(colors: [theme.page, theme.page.opacity(0.85), theme.page.opacity(0)],
                       startPoint: edge == .top ? .top : .bottom, endPoint: edge == .top ? .bottom : .top)
            .frame(height: height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
