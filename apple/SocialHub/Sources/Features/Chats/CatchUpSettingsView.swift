// Catch-up reminders (docs/specs/catch-up-nudges.md): the switch in Settings → Notifications and
// "Don't suggest this person again" on a profile. Both sync to the account's other devices.
//
// Web counterpart: frontend/src/lib/components/CatchUpSettings.tsx
import SwiftUI
import SocialHubKit

struct CatchUpSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        let scheduler = CatchUpScheduler.shared
        VStack(alignment: .leading, spacing: 8) {
            SettingsCheckbox(title: L10n.Notifications.catchUpTitle, on: scheduler.isOn, identifier: "catch-up-switch") { on in
                scheduler.setOn(on)
            }
            Text(L10n.Notifications.catchUpNote)
                .font(.lexend(10.4))
                .foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("catch-up-note")
        }
        .padding(.top, 18)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("catch-up-settings")
    }
}

/// On a person's or contact's profile: stop suggesting them.
struct CatchUpNeverRow: View {
    let key: String

    var body: some View {
        let scheduler = CatchUpScheduler.shared
        SettingsCheckbox(title: L10n.Notifications.catchUpNever, on: scheduler.isNever(key), identifier: "catch-up-never") { on in
            scheduler.setNever(key, on)
        }
        .accessibilityIdentifier("catch-up-never-row")
    }
}
