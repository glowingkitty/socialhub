// Settings → Privacy and security → "Your profile link" (docs/specs/profile-links.md). Anyone with
// the link can message you, also without an account. Reset gives a new code: links shared before
// stop working at once; chats that already started stay (block someone to stop them).
// Accounts only (the fixture demo plays one).
//
// Web counterpart: frontend/src/lib/components/ProfileLinkSettings.tsx
import SwiftUI
import SocialHubKit

struct ProfileLinkSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var confirming = false
    @State private var busy = false
    @State private var status = ""

    var body: some View {
        if model.profileLinksAvailable {
            VStack(alignment: .leading, spacing: 8) {
                Text(ProfileLinks.Settings.title)
                    .font(.lexend(15.2, .bold))
                    .foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(ProfileLinks.Settings.note)
                    .font(.lexend(12.8))
                    .foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    ProfileButton(title: ProfileLinks.Settings.copy, kind: .outline, identifier: "profile-link-copy") {
                        Task { await copy() }
                    }
                    ProfileButton(title: ProfileLinks.Settings.reset, kind: .outline, identifier: "profile-link-reset") {
                        confirming = true
                    }
                }
                .disabled(busy)
                if !status.isEmpty {
                    Text(status)
                        .font(.lexend(12.8))
                        .foregroundStyle(theme.muted)
                        .accessibilityIdentifier("profile-link-settings-status")
                }
            }
            .padding(.top, 18)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("profile-link-settings")
            .confirmationDialog(ProfileLinks.Settings.resetTitle, isPresented: $confirming, titleVisibility: .visible) {
                Button(ProfileLinks.Settings.reset, role: .destructive) { Task { await reset() } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(ProfileLinks.Settings.resetBody)
            }
        }
    }

    private func copy() async {
        status = ""
        do {
            let url = try await model.ownProfileLink()
            Pasteboard.copy(url)
            Haptics.success()
            status = ProfileLinks.Settings.copied
        } catch {
            status = CoreErrors.message(error, fallback: "Couldn’t copy your profile link. Try again.")
        }
        AccessibilityNotification.Announcement(status).post()
    }

    private func reset() async {
        busy = true
        status = ""
        defer { busy = false }
        do {
            _ = try await model.ownProfileLink(reset: true)
            Haptics.success()
            status = ProfileLinks.Settings.resetDone
        } catch {
            status = CoreErrors.message(error, fallback: "Couldn’t reset your profile link. Try again.")
        }
        AccessibilityNotification.Announcement(status).post()
    }
}
