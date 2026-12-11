// Someone's public ways to reach them (the links they marked "Show to everyone"), as the same
// circles as on contacts. Shown to everyone who hasn't met them. Only https/http/tel/mailto/sms/
// sgnl links open (`PublicLink.safe`); anything else is a plain circle.
//
// Web counterparts: frontend/src/lib/components/PublicLinks.tsx, PrivateMessengers.css
import SwiftUI
import SocialHubKit

struct PublicLinksView: View {
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    let links: [PublicLink]

    var body: some View {
        ChipFlow(spacing: 16, lineSpacing: 14, centered: true) {
            ForEach(Array(links.enumerated()), id: \.offset) { index, link in
                cell(link, index: index)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.AddContact.waysToReachThem)
        .accessibilityIdentifier("public-links")
    }

    private func icon(_ link: PublicLink) -> PlatformIconView {
        switch link.platform {
        case .signal: PlatformIconView(.signal, size: 48)
        case .telegram: PlatformIconView(.telegram, size: 48)
        case .whatsapp: PlatformIconView(.whatsapp, size: 48)
        case .instagram: PlatformIconView(.instagram, size: 48)
        case .phone: PlatformIconView(phone: 48)
        case .email: PlatformIconView(email: 48)
        case .link: PlatformIconView(.link, size: 48)
        }
    }

    private func cell(_ link: PublicLink, index: Int) -> some View {
        VStack(spacing: 4) {
            Group {
                if let href = link.safeHref, let url = URL(string: href) {
                    Button { openURL(url) } label: { icon(link) }
                        .buttonStyle(.pressableFlat)
                        .accessibilityLabel(L10n.AddContact.a11yOpenLink(name: link.name))
                } else {
                    icon(link)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(link.name)
                        .accessibilityAddTraits(.isImage)
                }
            }
            .frame(width: 48, height: 48)
            .accessibilityIdentifier("public-link-\(link.platform.rawValue)-\(index)")
            Text(link.platform.label)
                .font(.lexend(11))
                .foregroundStyle(theme.muted)
                .lineLimit(1)
                .frame(maxWidth: 64)
                .accessibilityHidden(true)
        }
        .frame(width: 64)
    }
}
