// The top of a one-to-one chat that started through a profile link (docs/specs/profile-links.md).
//
// - Owner side ("received"): "<name> wrote via your profile link", with one action, "We've met in
//   person". It asks to confirm, then sends the normal met request; they are connected (and see
//   each other's private profiles) only when the other person accepts. Nothing is automatic, and a
//   link chat never shares the private profile (owner, 6 Dec 2026).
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

    private var first: String { conversation.title.split(separator: " ").first.map(String.init) ?? conversation.title }

    private var owner: some View {
        let asked = model.metAsked.contains(personId)
        return VStack(alignment: .leading, spacing: 10) {
            (Text(conversation.title).bold() + Text(" " + ProfileLinks.ChatTop.ownerRest))
                .font(.lexend(13.6)).foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("link-chat-owner-text")
            ProfileButton(title: asked ? ProfileLinks.ChatTop.waiting(first) : ProfileLinks.ChatTop.met,
                          kind: .outline, identifier: "link-chat-met") {
                error = ""
                withAnimation(Motion.fade) { metOpen = true }
            }
            .disabled(asked)
            if !error.isEmpty && !metOpen {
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
                .presentationDetents([.medium])
                .presentationBackground(theme.page)
                .preferredColorScheme(theme.isDark ? .dark : .light)
        }
    }

    private var metDialog: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(ProfileLinks.ChatTop.metTitle(first))
                .font(.lexend(18.4, .bold)).foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text(ProfileLinks.ChatTop.metBody(first))
                .font(.lexend(14.4)).foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("link-chat-met-body")
            if !error.isEmpty {
                Text(error).font(.lexend(13.6, .semibold)).foregroundStyle(theme.accent)
                    .accessibilityIdentifier("link-chat-met-error")
            }
            ProfileButton(title: busy ? ProfileLinks.ChatTop.sending : ProfileLinks.ChatTop.metConfirm,
                          kind: .primary, identifier: "link-chat-met-confirm") { Task { await sendMet() } }
                .disabled(busy)
            ProfileButton(title: ProfileLinks.ChatTop.notNow, kind: .outline, identifier: "link-chat-met-close") { metOpen = false }
        }
        .padding(22)
        .frame(maxWidth: 460, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ProfileLinks.ChatTop.metTitle(first))
        .accessibilityIdentifier("link-chat-met-dialog")
    }

    private func sendMet() async {
        guard !busy else { return }
        busy = true
        error = ""
        defer { busy = false }
        do {
            try await model.profileLinkMet(personId)
            Haptics.success()
            metOpen = false
            model.notify(ProfileLinks.ChatTop.sent(first))
        } catch {
            self.error = CoreErrors.message(error, fallback: ProfileLinks.ChatTop.metFailed)
        }
    }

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
            ProfileButton(title: L10n.Chats.signUp, kind: .primary, identifier: "link-chat-sign-up") {
                model.guest.signupTab = L10n.Chats.signUp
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
