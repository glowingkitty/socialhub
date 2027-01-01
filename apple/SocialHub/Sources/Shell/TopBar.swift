// Top bar: ••• menu circle on the left; share tab tucked under the 67pt own-profile avatar
// on the right. No bar of its own: a page-coloured fade behind the controls.
//
// Web counterparts: frontend/src/lib/components/AppShell.tsx (.app-header, .my-profile-ai), AppShell.css,
// frontend/src/lib/components/PersonIcon.tsx (no-photo glyph),
// frontend/src/lib/scrollEdges.ts (fade behind fixed controls)
import SwiftUI
import SocialHubKit

struct TopBar: View {
    @Environment(\.theme) private var theme
    @Environment(AppModel.self) private var model
    var openMenu: () -> Void
    var openShare: () -> Void
    var openProfile: () -> Void
    var showsProfileUtilities = true
    /// Off on phone detail screens, where the back button takes the top-left spot.
    var showsMenu = true
    /// Posts has no tab of its own once Home is there: this leads back to it.
    var back: (() -> Void)? = nil

    private var showsShare: Bool {
        switch model.topRoute {
        case .event?, .space?: false
        default: true
        }
    }

    static let height: CGFloat = 80

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            if showsMenu {
                Button(action: openMenu) {
                    UtilityCircle { IconView(.more, width: 26, height: 5.2) }
                }
                .buttonStyle(.pressable)
                .shellControlFocus("menu")
                .accessibilityLabel(L10n.A11y.openMenu)
                .accessibilityIdentifier("open-menu")
                .padding(.top, 16)
            }
            if let back {
                Button(action: back) {
                    HStack(spacing: 6) {
                        RefinedIcon(.chevronLeft, size: 20, lineWidth: 2.4)
                        Text(L10n.Common.home).font(.lexend(16, .semibold))
                    }
                    .foregroundStyle(theme.accent)
                    .padding(.leading, 12).padding(.trailing, 18)
                    .frame(height: 48)
                    .background(theme.surfaceStrong, in: Capsule())
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(L10n.Common.home)
                .accessibilityIdentifier("back-home")
                .padding(.top, 16)
                .padding(.leading, showsMenu ? 8 : 0)
            }

            Spacer(minLength: 0)

            if showsProfileUtilities {
                HStack(alignment: .top, spacing: 0) {
                    if showsShare {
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
                        .accessibilityLabel(L10n.A11y.shareProfile)
                        .accessibilityIdentifier("share-profile")
                        .padding(.top, 22.5)
                        .padding(.trailing, -5)
                        .zIndex(0)
                    }

                    Button(action: openProfile) {
                        Group {
                            // No profile photo: the generated avatar of this device's identity
                            // (guests and accounts); the person glyph before an identity exists.
                            if let me = model.person("me"), !me.avatar.isEmpty {
                                PersonPhoto(person: me, size: 67, ring: 3)
                            } else if model.guest.live?.ownAvatar == .generated {
                                GeneratedAvatarView(personId: "me", size: 67, ring: 3)
                            } else {
                                PersonGlyphCircle(size: 67, ring: 3, inset: 0.14)
                            }
                        }
                        .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
                    }
                    .buttonStyle(.pressable)
                    .shellControlFocus("profile")
                    .accessibilityLabel(L10n.A11y.ownProfile)
                    .accessibilityIdentifier("my-profile")
                    .padding(.top, 6.5)
                    .zIndex(1)
                }
            }
        }
        .padding(.leading, 15)
        .padding(.trailing, 5)
        .frame(height: Self.height, alignment: .top)
    }
}

/// Translucent fade behind fixed controls.
struct EdgeFade: View {
    enum Edge { case top, bottom }
    let edge: Edge
    var height: CGFloat
    var intensity = 1.0
    var body: some View {
        LinearGradient(stops: [
            .init(color: .black.opacity(0.16 * intensity), location: 0),
            .init(color: .black.opacity(0.151 * intensity), location: 0.14),
            .init(color: .black.opacity(0.123 * intensity), location: 0.29),
            .init(color: .black.opacity(0.08 * intensity), location: 0.50),
            .init(color: .black.opacity(0.037 * intensity), location: 0.71),
            .init(color: .black.opacity(0.009 * intensity), location: 0.86),
            .init(color: .clear, location: 1),
        ],
                       startPoint: edge == .top ? .top : .bottom, endPoint: edge == .top ? .bottom : .top)
            .frame(height: height)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Soft local contrast behind the controls, matching the web shell's edge masks.
struct ShellEdgeFade: View {
    let edge: EdgeFade.Edge
    var split = false

    var body: some View {
        EdgeFade(edge: edge, height: 136, intensity: 0.625)
            .mask {
                switch edge {
                case .top:
                    ZStack {
                        sideMask(width: 224, solid: 145, leading: true)
                        sideMask(width: 224, solid: 145, leading: false)
                    }
                case .bottom:
                    ZStack {
                        sideMask(width: split ? 128 : 256, solid: split ? 75 : 185, leading: true)
                        sideMask(width: 174, solid: 100, leading: false)
                        LinearGradient(stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .black, location: 0.1),
                            .init(color: .black, location: 0.9),
                            .init(color: .clear, location: 1),
                        ], startPoint: .leading, endPoint: .trailing)
                        .frame(maxWidth: split ? 332 : 464)
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func sideMask(width: CGFloat, solid: CGFloat, leading: Bool) -> some View {
        LinearGradient(stops: [
            .init(color: .black, location: 0),
            .init(color: .black, location: solid / width),
            .init(color: .clear, location: 1),
        ], startPoint: leading ? .leading : .trailing, endPoint: leading ? .trailing : .leading)
        .frame(width: width)
        .frame(maxWidth: .infinity, alignment: leading ? .leading : .trailing)
    }
}
