// Opened from someone's invite link (docs/specs/invite-links.md). Signed out or as a guest: sign
// up first ("<name> invited you to connect", Sign up / Log in; in person, scanning their code
// still works). Signed in: "Send connection request", carrying your private name and photo
// end-to-end encrypted, then "Request sent"; they decide whether you've met. Errors (expired or
// reset link, your own link, a link that doesn't match its person) as in the web.
//
// Web counterparts: frontend/src/lib/components/InviteSheet.tsx, InviteSheet.css,
// frontend/src/lib/invite-link.ts, frontend/src/lib/backend/real.ts (`invites.inspect/send`)
import SwiftUI
import SocialHubKit

struct InviteSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let link: InviteLink
    let close: () -> Void

    enum Step: Equatable { case loading, ask, sending, sent, connected, error(String) }

    @State private var step: Step = .loading
    @State private var personId: String?
    /// "Sign up" / "Log in" opened the account sheet: closing it without an account ends this.
    @State private var away = false

    private var signedIn: Bool { model.invitesAvailable }
    private var copy: InviteLinks.SheetCopy { InviteLinks.SheetCopy(linkName: link.name) }

    var body: some View {
        Group {
            if !(away && !signedIn) && !model.guest.signupOpen {
                ProfileDialog(label: copy.invited, closeLabel: "Close invite", maxWidth: 400, onClose: close) {
                    avatar.frame(maxWidth: .infinity)
                    content
                }
                .accessibilityIdentifier("invite-sheet")
            }
        }
        .task(id: "\(link.token)-\(signedIn)") { await inspect() }
        .onChange(of: model.guest.signupOpen) { _, open in
            if !open, away, !signedIn { close() }
        }
    }

    private var avatar: some View {
        GeneratedAvatarView(personId: personId ?? link.fingerprint, size: 88)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var content: some View {
        if !signedIn {
            title(copy.invited)
            line(copy.signUp)
            line(InviteLinks.SheetCopy.inPerson, muted: true)
            if model.guest.isLive {
                wide(ProfileButton(title: "Sign up", kind: .primary, identifier: "invite-sign-up") { openAccount("Sign up") })
                wide(ProfileButton(title: "Log in", kind: .outline, identifier: "invite-log-in") { openAccount("Log in") })
            } else {
                wide(ProfileButton(title: "Close", kind: .outline, identifier: "invite-close", action: close))
            }
        } else {
            switch step {
            case .error(let message):
                title("Invite link")
                line(message).accessibilityIdentifier("invite-error")
                wide(ProfileButton(title: "Close", kind: .outline, identifier: "invite-close", action: close))
            case .loading:
                title(copy.invited)
                line("Checking the link…").accessibilityIdentifier("invite-status")
            case .connected:
                title(link.forContact ? "You’re connected" : "You’re already connected")
                line(copy.connected)
                wide(ProfileButton(title: "Done", kind: .primary, identifier: "invite-done", action: close))
            case .sent:
                title("Request sent")
                line(copy.sent).accessibilityIdentifier("invite-status")
                wide(ProfileButton(title: "Done", kind: .primary, identifier: "invite-done", action: close))
            case .ask, .sending:
                title(copy.invited)
                line(copy.ask)
                wide(ProfileButton(title: step == .sending ? "Sending…" : "Send connection request", kind: .primary,
                                   identifier: "invite-send") { Task { await send() } })
                    .disabled(step == .sending)
                wide(ProfileButton(title: "Not now", kind: .outline, identifier: "invite-not-now", action: close))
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

    private func line(_ text: String, muted: Bool = false) -> some View {
        Text(text)
            .font(.lexend(14.4))
            .foregroundStyle(muted ? theme.muted : theme.ink)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity)
    }

    private func wide<V: View>(_ view: V) -> some View {
        view.frame(maxWidth: .infinity)
    }

    // MARK: Actions

    private func openAccount(_ tab: String) {
        away = true
        model.guest.signupTab = tab
        model.guest.signupOpen = true
    }

    private func inspect() async {
        guard signedIn else { return }
        guard let live = model.guest.live else {
            // The fixture demo has no server to ask (web fixtures.ts `inspect`).
            step = .error("Invite links open in the live app.")
            return
        }
        step = .loading
        do {
            if link.forContact {
                try await live.redeemContactInvite(link)
                step = .connected
                return
            }
            let found = try await live.inspectInvite(link)
            personId = found.personId
            step = found.connected ? .connected : found.pending ? .sent : .ask
        } catch {
            step = .error(message(error))
        }
    }

    private func send() async {
        guard step == .ask, let live = model.guest.live else { return }
        step = .sending
        do {
            try await live.sendInviteRequest(link)
            Haptics.success()
            step = .sent
            AccessibilityNotification.Announcement("Request sent").post()
        } catch {
            step = .error(message(error))
        }
    }

    private func message(_ error: Error) -> String {
        InviteLinks.errorMessage(code: CoreErrors.code(error), name: copy.name)
            ?? CoreErrors.message(error, fallback: "Couldn’t open this invite link. Try again.")
    }
}
