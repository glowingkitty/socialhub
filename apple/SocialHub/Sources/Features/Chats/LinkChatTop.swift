// The top of a one-to-one chat that started through a profile link (docs/specs/profile-links.md).
//
// - Owner side ("received"): "<name> wrote via your profile link", with "Share my private profile"
//   and "We've met in person". Neither happens by itself. Someone who came through a link is not
//   met: "met" needs the in-person QR scan (it proves you were together), so the second action
//   explains that and offers the QR flow (Show my code, Scan their code) instead of marking anyone.
// - Guest side ("sent", no account): at the very top of the history, what SocialHub is and why to
//   sign up; the chat comes along when they do.
//
// Web counterparts: frontend/src/lib/components/LinkChatTop.tsx (+ .css),
// frontend/src/lib/pages/ChatsPage.tsx (where it shows), frontend/src/lib/link-chats.ts
import SwiftUI
import SocialHubKit

struct LinkChatTop: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let conversation: Conversation

    @State private var busy = false
    @State private var error = ""
    @State private var metOpen = false

    private var personId: String { conversation.personIds.first ?? "" }

    var body: some View {
        if conversation.link == "received" {
            owner
        } else {
            guestCard
        }
    }

    // MARK: Owner

    private var owner: some View {
        let shared = model.profileSharedWith.contains(personId)
        return VStack(alignment: .leading, spacing: 10) {
            (Text(conversation.title).bold() + Text(" " + ProfileLinks.ChatTop.ownerRest))
                .font(.lexend(13.6)).foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("link-chat-owner-text")
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { shareButton(shared); metButton }
                VStack(alignment: .leading, spacing: 8) { shareButton(shared); metButton }
            }
            if !error.isEmpty {
                Text(error).font(.lexend(13.6, .semibold)).foregroundStyle(theme.accent)
                    .accessibilityIdentifier("link-chat-error")
            }
        }
        .padding(.horizontal, 13).padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("link-chat-top")
        .sheet(isPresented: $metOpen) {
            metDialog
                .environment(model)
                .environment(\.theme, theme)
                .presentationDetents([.medium, .large])
                .presentationBackground(theme.page)
                .preferredColorScheme(theme.isDark ? .dark : .light)
        }
    }

    private func shareButton(_ shared: Bool) -> some View {
        ProfileButton(title: shared ? ProfileLinks.ChatTop.shared : busy ? ProfileLinks.ChatTop.sharing : ProfileLinks.ChatTop.share,
                      kind: .outline, identifier: "link-chat-share") { Task { await share() } }
            .disabled(busy || shared)
    }

    private var metButton: some View {
        ProfileButton(title: ProfileLinks.ChatTop.met, kind: .outline, identifier: "link-chat-met") {
            withAnimation(Motion.fade) { metOpen = true }
        }
    }

    private var metDialog: some View {
        let name = conversation.title
        return VStack(alignment: .leading, spacing: 12) {
            Text(ProfileLinks.ChatTop.metTitle(name))
                .font(.lexend(18.4, .bold)).foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text(ProfileLinks.ChatTop.metBody(name))
                .font(.lexend(14.4)).foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("link-chat-met-body")
            Text(ProfileLinks.ChatTop.metNext)
                .font(.lexend(14.4)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            ProfileButton(title: ProfileLinks.ChatTop.showCode, kind: .primary, identifier: "link-chat-show-code") {
                metOpen = false
                model.guest.require(.share) { model.push(.shareProfile) }
            }
            ProfileButton(title: ProfileLinks.ChatTop.scan, kind: .outline, identifier: "link-chat-scan") {
                metOpen = false
                model.prepareSwitch(to: .addContact)
                animate(reduced, Motion.page(reduced:)) { model.select(.addContact) }
            }
            ProfileButton(title: ProfileLinks.ChatTop.notNow, kind: .outline, identifier: "link-chat-met-close") { metOpen = false }
        }
        .padding(22)
        .frame(maxWidth: 460, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ProfileLinks.ChatTop.metTitle(name))
        .accessibilityIdentifier("link-chat-met-dialog")
    }

    private func share() async {
        guard !busy else { return }
        busy = true
        error = ""
        defer { busy = false }
        do {
            try await model.sharePrivateProfile(personId)
            Haptics.success()
            model.notify(ProfileLinks.ChatTop.shared)
        } catch {
            self.error = CoreErrors.message(error, fallback: ProfileLinks.ChatTop.shareFailed)
        }
    }

    // MARK: Guest

    private var guestCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(ProfileLinks.ChatTop.guestTitle)
                .font(.lexend(16, .bold)).foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text(ProfileLinks.ChatTop.guestIntro)
                .font(.lexend(13.6)).foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(ProfileLinks.ChatTop.guestSignup)
                .font(.lexend(13.6)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            ProfileButton(title: "Sign up", kind: .primary, identifier: "link-chat-sign-up") {
                model.guest.signupTab = "Sign up"
                model.guest.signupOpen = true
            }
            .padding(.top, 2)
        }
        .padding(.horizontal, 14).padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ProfileLinks.ChatTop.guestTitle)
        .accessibilityIdentifier("link-chat-guest-card")
    }
}
