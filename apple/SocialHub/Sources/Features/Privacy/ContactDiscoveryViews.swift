// Web counterparts: ContactDiscoveryConsent.tsx, ContactDiscoverySettings.tsx, ContactDiscoveryMatch.tsx.
import SwiftUI
import SocialHubKit

struct ContactDiscoveryConsent: View {
    @Environment(\.theme) private var theme
    let enabled: Bool
    var disabled = false
    let change: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SettingsCheckbox(title: L10n.Privacy.contactDiscoveryToggle, on: enabled, disabled: disabled,
                             identifier: "contact-discovery-consent", change: change)
            Text(L10n.Privacy.contactDiscoveryNote)
                .font(.lexend(12.8))
                .foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct ContactDiscoverySettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var enabled: Bool?
    @State private var saving = false
    @State private var loadFailed = false
    @State private var saveFailed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if loadFailed {
                message(L10n.Privacy.loadSettingFailed)
            } else {
                ContactDiscoveryConsent(enabled: enabled ?? false, disabled: enabled == nil || saving) { next in
                    guard let session = model.guest.live, !saving else { return }
                    saving = true
                    saveFailed = false
                    enabled = next
                    Task {
                        defer { saving = false }
                        do { try await session.setContactDiscovery(next) }
                        catch {
                            enabled = !next
                            saveFailed = true
                        }
                    }
                }
                if saveFailed { message(L10n.Privacy.saveSettingFailed) }
            }
        }
        .task {
            guard let session = model.guest.live else { return }
            do { enabled = try await session.contactDiscoveryPreference() }
            catch { if !Task.isCancelled { loadFailed = true } }
        }
    }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.lexend(12.8))
            .foregroundStyle(theme.muted)
            .accessibilityIdentifier("contact-discovery-error")
    }
}

struct ContactDiscoveryMatch: View {
    @Environment(\.theme) private var theme
    let name: String
    let connect: () async throws -> Void
    @State private var opening = false
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.Privacy.contactDiscoveryJoined(name: name))
                .accessibilityIdentifier("contact-discovery-joined")
            ProfileButton(title: L10n.Privacy.contactDiscoveryConnect, kind: .primary,
                          identifier: "contact-discovery-connect") {
                guard !opening else { return }
                opening = true
                failed = false
                Task {
                    defer { opening = false }
                    do { try await connect() }
                    catch { failed = true }
                }
            }
            .disabled(opening)
            if failed {
                Text(L10n.Privacy.contactDiscoveryConnectFailed)
                    .font(.lexend(12.8))
                    .foregroundStyle(theme.muted)
                    .accessibilityIdentifier("contact-discovery-connect-error")
            }
        }
        .padding(14)
    }
}

/// Mirrors the bare web component previews for the named Apple reference screenshots.
struct ContactDiscoveryPreview: View {
    @Environment(\.theme) private var theme
    let match: Bool
    @State private var enabled = false

    var body: some View {
        VStack(alignment: .leading) {
            if match {
                ContactDiscoveryMatch(name: "Anna") { throw CoreError("unavailable") }
            } else {
                ContactDiscoveryConsent(enabled: enabled) { enabled = $0 }
            }
        }
        .frame(maxWidth: 700, alignment: .leading)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.page)
    }
}
