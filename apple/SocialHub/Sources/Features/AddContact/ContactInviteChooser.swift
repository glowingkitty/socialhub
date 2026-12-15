// Web counterparts: frontend/src/lib/components/ContactInviteChooser.tsx, frontend/src/lib/invite.ts
import SwiftUI
import SocialHubKit

struct ContactInviteChooser: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let contact: SavedContact
    let close: () -> Void
    @State private var link: String?
    @State private var error: String?
    @State private var revoking = false

    var body: some View {
        ProfileDialog(label: L10n.Invites.chooseChannel, closeLabel: L10n.Invites.a11yClose, maxWidth: 400,
                      onClose: { if !revoking { close() } }) {
            VStack(spacing: 14) {
                Text(L10n.Invites.chooseChannel)
                    .font(.lexend(19.2, .bold)).foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 24)
                if let error {
                    Text(error).font(.lexend(14.4)).foregroundStyle(theme.ink)
                        .multilineTextAlignment(.center)
                }
                if let link {
                    ForEach(ContactInvite.choices(contact, link: link), id: \.kind) { target in
                        if target.kind == .share {
                            ShareLink(item: target.copyText, subject: Text(L10n.Invites.shareTitle)) {
                                row(.share)
                            }
                            .buttonStyle(.pressable)
                            .accessibilityIdentifier("contact-invite-share")
                        } else {
                            Button { send(target) } label: { row(target.kind) }
                                .buttonStyle(.pressable)
                                .accessibilityIdentifier("contact-invite-" + target.kind.rawValue)
                        }
                    }
                    if let live = model.guest.live {
                        ProfileButton(title: L10n.Invites.revoke, kind: .outline, identifier: "contact-invite-revoke", fillsRow: true) {
                            revoking = true
                            Task { await revoke(link, live: live) }
                        }
                    }
                } else if error == nil {
                    Text(L10n.Invites.preparing).font(.lexend(14.4)).foregroundStyle(theme.ink)
                        .accessibilityIdentifier("contact-invite-preparing")
                }
            }
            .frame(maxWidth: .infinity)
            .disabled(revoking)
        }
        .accessibilityIdentifier("contact-invite-chooser")
        .task {
            do {
                link = try await model.guest.live?.contactInviteLink(contact.id) ?? ContactInvite.demoLink
            } catch {
                self.error = CoreErrors.message(error, fallback: L10n.Invites.linkFailed)
            }
        }
    }

    private func row(_ kind: ContactInvite.Kind) -> some View {
        HStack(spacing: 8) {
            switch kind {
            case .whatsapp: PlatformIconView(.whatsapp, size: 22)
            case .signal: PlatformIconView(.signal, size: 22)
            case .sms: PlatformIconView(phone: 22)
            default: ProfileGlyph(kind: .share, size: 22)
            }
            Text(label(kind)).font(.lexend(14.4, .medium))
        }
        .foregroundStyle(theme.ink)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(Capsule().fill(theme.page))
        .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
    }

    private func label(_ kind: ContactInvite.Kind) -> String {
        switch kind {
        case .whatsapp: L10n.Invites.whatsapp
        case .signal: L10n.Invites.signal
        case .sms: L10n.Invites.sms
        default: L10n.Invites.share
        }
    }

    private func send(_ target: ContactInvite.Target) {
        guard let href = target.href else { return }
        if !target.prefilled {
            guard Pasteboard.copy(target.copyText) else {
                error = L10n.Profile.inviteFailed
                return
            }
            model.notify(L10n.Invites.copied)
        }
        close()
        ContactLinkOpener.open(href)
    }

    private func revoke(_ link: String, live: LiveSession) async {
        defer { revoking = false }
        do {
            try await live.revokeContactInvite(link)
            model.notify(L10n.Invites.revoked)
            close()
        } catch {
            self.error = CoreErrors.code(error) == "invite_already_claimed"
                ? L10n.Invites.alreadyClaimed : CoreErrors.message(error, fallback: L10n.Invites.revokeFailed)
        }
    }
}
