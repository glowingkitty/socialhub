// Share a public profile (owner, 5 Dec 2026; SocialHubKit PublicProfileShare): the link to the
// PUBLIC profile (`/u/<account id>`, demo people `/u/~<id>`), its QR code, Copy, and the system
// share sheet. Never a key, private data or the in-person "we've met" QR token.
//
// Web counterparts: frontend/src/lib/components/ProfileShareSheet.tsx (+ PostShare.css),
// frontend/src/lib/profile-share.ts
import SwiftUI
import SocialHubKit

struct ProfileShareSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let person: Person
    let close: () -> Void
    @State private var qr: CGImage?
    @State private var status = ""

    private var origin: String { model.guest.isLive ? ShareLinks.liveOrigin : ShareLinks.demoOrigin }
    private var link: String { PublicProfileShare.url(person.id, origin: origin) }
    private var first: String { ProfileInfo.firstName(person.name) }

    var body: some View {
        ProfileDialog(label: PublicProfileShare.title(first), closeLabel: "Close", maxWidth: 440, onClose: close) {
            Text(PublicProfileShare.title(first))
                .font(.lexend(18.4, .bold))
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text(PublicProfileShare.note(first))
                .font(.lexend(14.4))
                .foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("profile-share-note")
            HStack(spacing: 6) {
                ScrollView(.horizontal) {
                    Text(link).textSelection(.enabled).font(.lexend(14.4)).foregroundStyle(theme.ink).fixedSize()
                }
                .scrollIndicators(.hidden)
                .padding(.horizontal, 8).padding(.vertical, 6)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.line))
                .accessibilityLabel(L10n.Profile.profileLinkLabel)
                .accessibilityValue(link)
                .accessibilityIdentifier("profile-share-link")
                Button {
                    status = Pasteboard.copy(link) ? L10n.Common.copied : L10n.Profile.copyFailedSelect
                } label: { pill(status == L10n.Common.copied ? L10n.Common.copied : L10n.Common.copy) }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("profile-share-copy")
                if let url = URL(string: link) {
                    // The system share sheet (Messages, Mail, AirDrop, Copy …).
                    ShareLink(item: url, subject: Text(L10n.Profile.shareTitleOn(name: person.name))) { pill(L10n.Profile.shareVia) }
                        .buttonStyle(.pressable)
                        .accessibilityIdentifier("profile-share-system")
                }
            }
            if !status.isEmpty && status != L10n.Common.copied {
                Text(status).font(.lexend(12.8)).foregroundStyle(theme.muted)
                    .accessibilityIdentifier("profile-share-status")
            }
            Group {
                if let qr {
                    Image(qr, scale: 1, label: Text(L10n.Profile.a11yQrFor(name: first)))
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 176, height: 176)
                        .padding(16)
                        .accessibilityIdentifier("profile-share-qr")
                } else {
                    Color.clear.frame(width: 208, height: 208)
                }
            }
            .background(.white, in: RoundedRectangle(cornerRadius: 4))
            .frame(maxWidth: .infinity)
            HStack {
                Spacer(minLength: 0)
                ProfileButton(title: L10n.Common.done, kind: .outline, identifier: "profile-share-done", action: close)
            }
        }
        .accessibilityIdentifier("profile-share")
        .task(id: link) { qr = ProfileQRCode.image(for: link) }
        .onKeyPress(.escape) { close(); return .handled }
    }

    private func pill(_ title: String) -> some View {
        Text(title)
            .font(.lexend(13.6, .medium))
            .foregroundStyle(theme.ink)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .background(Capsule().fill(theme.surfaceStrong))
            .overlay(Capsule().strokeBorder(theme.line))
    }
}
