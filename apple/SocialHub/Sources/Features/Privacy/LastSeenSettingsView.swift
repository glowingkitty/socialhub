// Settings → Privacy and security → Last active (docs/specs/last-seen.md): "Show when I was last
// active", on by default and mutual (off: nobody sees yours and you see nobody's). Takes effect at
// once. Live accounts: the core's synced switch (`last_seen` / `last_seen_set`); the demo keeps it
// on this device (LastSeen.swift). Directly after Read receipts.
// Web counterpart: frontend/src/lib/components/LastSeenSettings.tsx (same `privacy.*` keys).
import SwiftUI
import SocialHubKit

struct LastSeenSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var on: Bool?
    @State private var status = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.Privacy.lastSeenTitle)
                .font(.lexend(15.2, .bold))
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            SettingsCheckbox(title: L10n.Privacy.lastSeenToggle, on: shown ?? false, disabled: shown == nil,
                             identifier: "last-seen-setting") { next in
                Task { await change(next) }
            }
            Text(L10n.Privacy.lastSeenHelp)
                .font(.lexend(12.8))
                .foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            if !status.isEmpty {
                Text(status).font(.lexend(12.8)).foregroundStyle(theme.muted)
                    .accessibilityIdentifier("last-seen-status")
            }
        }
        .padding(.top, 18)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("last-seen-settings")
        .task(id: model.guest.isLive) {
            guard let live = model.guest.live else { return }
            do { on = try await live.lastSeenSetting() } catch {
                status = CoreErrors.message(error, fallback: L10n.Privacy.loadSettingFailed)
            }
        }
    }

    /// Live: the loaded switch (nil while loading); demo: the device's choice.
    private var shown: Bool? { model.guest.isLive ? on : model.demoLastSeenEnabled }

    private func change(_ next: Bool) async {
        status = ""
        guard let live = model.guest.live else {
            model.demoLastSeenEnabled = next
            status = L10n.Privacy.saved
            return
        }
        let before = on
        on = next
        do {
            try await live.setLastSeen(next)
            status = L10n.Privacy.saved
        } catch {
            on = before
            status = CoreErrors.message(error, fallback: L10n.Privacy.saveSettingFailed)
        }
    }
}
