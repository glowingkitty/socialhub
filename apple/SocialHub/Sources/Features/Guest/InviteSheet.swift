// Contact invite sign-in and explicit consent. The public inviter name and picture are available only
// after the shared core has checked the inviter's fingerprint.
// Web counterparts: frontend/src/lib/components/InviteSheet.tsx and InvitePrompt.tsx
import SwiftUI
import SocialHubKit

struct InviteSheet: View {
    @Environment(AppModel.self) private var model
    let link: InviteLink
    let close: () -> Void
    @State private var step: InvitePromptView.Step = .loading
    @State private var connecting = false

    private var signedIn: Bool { model.invitesAvailable }
    private var onboarding: Bool {
        guard let live = model.guest.live else { return false }
        return live.signupPhotoStep != nil || live.signupBackgroundStep || live.signupInterestsStep ||
            live.signupPeopleStep || model.signupInterestsOpen || model.signupImportOpen
    }

    var body: some View {
        Group {
            if !model.guest.signupOpen && !onboarding {
                InvitePromptView(fingerprint: link.fingerprint, signedIn: signedIn, step: step,
                                 connecting: connecting, close: close, connect: connect,
                                 openAccount: model.guest.isLive ? openAccount : nil)
            }
        }
        .task(id: signedIn) { await inspect() }
    }

    private func openAccount(_ tab: InvitePromptView.AccountAction) {
        model.guest.signupTab = tab.rawValue
        model.guest.signupOpen = true
    }

    private func inspect() async {
        guard signedIn else { return }
        guard let live = model.guest.live else {
            step = .error(L10n.Invites.liveOnly)
            return
        }
        step = .loading
        do {
            step = .consent(try await live.inspectContactInvite(link))
        } catch {
            if !Task.isCancelled { showError(error) }
        }
    }

    private func connect() {
        guard !connecting, let live = model.guest.live else { return }
        connecting = true
        Task {
            defer { connecting = false }
            do {
                try await live.redeemContactInvite(link)
                step = .connected
            } catch {
                showError(error)
            }
        }
    }

    private func showError(_ error: Error) {
        step = .error(InviteLinks.errorMessage(code: CoreErrors.code(error))
                      ?? CoreErrors.message(error, fallback: L10n.Invites.openFailed))
    }
}

struct InvitePromptView: View {
    enum Step: Equatable { case loading, consent(ContactInviter), connected, error(String) }
    enum AccountAction: String {
        case signUp = "Sign up" // i18n-ignore: account tab id
        case login = "Log in" // i18n-ignore: account tab id
    }

    @Environment(\.theme) private var theme
    let fingerprint: String
    let signedIn: Bool
    let step: Step
    var connecting = false
    let close: () -> Void
    let connect: () -> Void
    var openAccount: ((AccountAction) -> Void)?

    private var title: String {
        guard signedIn else { return InviteLinks.invited }
        switch step {
        case .consent(let inviter): return inviter.name.map { L10n.Invites.namedConsent(name: $0) } ?? InviteLinks.invited
        case .loading: return InviteLinks.invited
        case .connected: return L10n.Invites.connectedTitle
        case .error: return L10n.Invites.title
        }
    }

    var body: some View {
        ProfileDialog(label: title, closeLabel: L10n.Invites.a11yClose, maxWidth: 400,
                      onClose: { if !connecting { close() } }) {
            VStack(spacing: 14) {
                if case .consent(let inviter) = step, signedIn, let url = inviter.photo {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image {
                            image.resizable().scaledToFill().frame(width: 88, height: 88).clipShape(Circle())
                        } else {
                            GeneratedAvatarView(personId: fingerprint, size: 88)
                        }
                    }
                    .accessibilityHidden(true)
                } else {
                    GeneratedAvatarView(personId: fingerprint, size: 88).accessibilityHidden(true)
                }
                Text(title)
                    .font(.lexend(19.2, .bold)).foregroundStyle(theme.ink)
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("invite-title")
                content
            }
            .padding(.top, 24)
            .frame(maxWidth: .infinity)
            .disabled(connecting)
        }
        .accessibilityIdentifier("invite-sheet")
    }

    @ViewBuilder private var content: some View {
        if !signedIn {
            line(InviteLinks.signUp)
            if let openAccount {
                action(L10n.Invites.signUpButton, .primary, "invite-sign-up") { openAccount(.signUp) }
                action(L10n.Invites.logIn, .outline, "invite-log-in") { openAccount(.login) }
            } else {
                action(L10n.Common.close, .outline, "invite-close", close)
            }
        } else {
            switch step {
            case .loading:
                line(InviteLinks.checking).accessibilityIdentifier("invite-status")
            case .consent(let inviter):
                line(inviter.name.map { L10n.Invites.consentNamed(name: $0) } ?? L10n.Invites.consent)
                action(L10n.Invites.connect, .primary, "invite-connect", connect)
                action(L10n.Invites.decline, .outline, "invite-cancel", close)
            case .connected:
                line(InviteLinks.connected)
                action(L10n.Common.done, .primary, "invite-done", close)
            case .error(let message):
                line(message).accessibilityIdentifier("invite-error")
                action(L10n.Common.close, .outline, "invite-close", close)
            }
        }
    }

    private func line(_ text: String) -> some View {
        Text(text)
            .font(.lexend(14.4)).foregroundStyle(theme.ink)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
    }

    private func action(_ title: String, _ kind: ProfileButtonKind, _ identifier: String, _ action: @escaping () -> Void) -> some View {
        ProfileButton(title: title, kind: kind, identifier: identifier, fillsRow: true, action: action)
    }
}

/// Named screenshot fixtures, loaded only through an explicit UI test launch argument.
struct InvitePromptPreviewState: View {
    @Environment(AppModel.self) private var model
    let variant: String
    @State private var accepted = false

    var body: some View {
        InvitePromptView(fingerprint: String(repeating: "ae", count: 32), signedIn: variant != "signup",
                         step: accepted || variant == "connected" ? .connected : .consent(ContactInviter(name: "Marco")),
                         close: { model.contactInvitePreview = nil }, connect: { accepted = true },
                         openAccount: { _ in })
    }
}
