// Settings → Privacy → Who can reach you → Copy / Reset profile link (docs/specs/profile-links.md). Anyone with
// the link can message you, also without an account. Reset gives a new code: links shared before
// stop working at once; chats that already started stay (block someone to stop them).
// Accounts only (the fixture demo plays one).
//
// Web counterpart: frontend/src/lib/components/ProfileLinkSettings.tsx
import SwiftUI
import SocialHubKit

struct ProfileLinkSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirming = false
    @State private var busy = false
    @State private var status = ""

    var body: some View {
        if model.profileLinksAvailable {
            VStack(spacing: 0) {
                SettingsRow(.link, L10n.Settings.psCopyLink, detail: L10n.Settings.psCopyLinkDetail, arrow: false,
                            identifier: "profile-link-copy") { Task { await copy() } }
                SettingsHairline()
                SettingsRow(.declined, L10n.Settings.psResetLink, detail: L10n.Settings.psResetLinkDetail,
                            identifier: "profile-link-reset") { confirming = true }
                SettingsRowStatus(text: status, identifier: "profile-link-settings-status")
            }
            .disabled(busy)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("profile-link-settings")
            .confirmationDialog(ProfileLinks.Settings.resetTitle, isPresented: $confirming, titleVisibility: .visible) {
                Button(ProfileLinks.Settings.reset, role: .destructive) { Task { await reset() } }
                Button(L10n.Common.cancel, role: .cancel) {}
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
            status = CoreErrors.message(error, fallback: L10n.Profile.profileLinkCopyFailed)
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
            status = CoreErrors.message(error, fallback: L10n.Profile.resetFailed)
        }
        AccessibilityNotification.Announcement(status).post()
    }
}
