// A contact invite (docs/specs/invite-links.md): someone saved you as a contact and sent you a
// single-use link to join SocialHub and connect with them. Connecting needs an account, so a
// visitor without one is offered sign-up here. Profile links never show this: they open the
// person's profile straight away (Features/Profile/AppModel+ProfileLinks.swift).
//
// Web counterpart: frontend/src/lib/components/InviteSheet.tsx
import SwiftUI
import SocialHubKit

struct InviteSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let link: InviteLink
    let close: () -> Void

    enum Step: Equatable { case loading, connected, error(String) }

    @State private var step: Step = .loading
    @State private var away = false

    private var signedIn: Bool { model.invitesAvailable }

    var body: some View {
        Group {
            if !(away && !signedIn) && !model.guest.signupOpen {
                ProfileDialog(label: InviteLinks.invited(link.name), closeLabel: "Close invite", maxWidth: 400, onClose: close) {
                    GeneratedAvatarView(personId: link.fingerprint, size: 88)
                        .accessibilityHidden(true)
                        .frame(maxWidth: .infinity)
                    content
                }
                .accessibilityIdentifier("invite-sheet")
            }
        }
        .task(id: "\(link.token)-\(signedIn)") { await redeem() }
        .onChange(of: model.guest.signupOpen) { _, open in
            if !open, away, !signedIn { close() }
        }
    }

    @ViewBuilder private var content: some View {
        if !signedIn {
            title(InviteLinks.invited(link.name))
            line(InviteLinks.signUp(link.name))
            if model.guest.isLive {
                wide(ProfileButton(title: "Sign up", kind: .primary, identifier: "invite-sign-up") { openAccount("Sign up") })
                wide(ProfileButton(title: "Log in", kind: .outline, identifier: "invite-log-in") { openAccount("Log in") })
            } else {
                wide(ProfileButton(title: "Close", kind: .outline, identifier: "invite-close", action: close))
            }
        } else {
            switch step {
            case .error(let message):
                title("Invite")
                line(message).accessibilityIdentifier("invite-error")
                wide(ProfileButton(title: "Close", kind: .outline, identifier: "invite-close", action: close))
            case .loading:
                title(InviteLinks.invited(link.name))
                line(InviteLinks.checking).accessibilityIdentifier("invite-status")
            case .connected:
                title("You’re connected")
                line(InviteLinks.connected(link.name))
                wide(ProfileButton(title: "Done", kind: .primary, identifier: "invite-done", action: close))
            }
        }
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .font(.lexend(19.2, .bold))
            .foregroundStyle(theme.ink)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("invite-title")
    }

    private func line(_ text: String) -> some View {
        Text(text)
            .font(.lexend(14.4))
            .foregroundStyle(theme.ink)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
    }

    private func wide<V: View>(_ view: V) -> some View {
        view.frame(maxWidth: .infinity)
    }

    private func openAccount(_ tab: String) {
        away = true
        model.guest.signupTab = tab
        model.guest.signupOpen = true
    }

    private func redeem() async {
        guard signedIn else { return }
        guard let live = model.guest.live else {
            step = .error("Invite links open in the live app.")
            return
        }
        step = .loading
        do {
            try await live.redeemContactInvite(link)
            step = .connected
        } catch {
            step = .error(InviteLinks.errorMessage(code: CoreErrors.code(error), name: link.name)
                          ?? CoreErrors.message(error, fallback: "Couldn’t open this invite. Try again."))
        }
    }
}
