// Catch-up reminders (docs/specs/catch-up-nudges.md): the switch in Settings → Notifications and
// "Don't suggest this person again" on a profile. Both sync to the account's other devices.
//
// Web counterparts: frontend/src/lib/components/CatchUpReminderSetting.tsx (the switch),
// CatchUpSettings.tsx (CatchUpNever)
import SwiftUI
import SocialHubKit

/// Notifications → Reminders → Catch-up reminders; the explanation is under "Learn more".
struct CatchUpSettingsView: View {
    var body: some View {
        let scheduler = CatchUpScheduler.shared
        SettingsSwitchRow(.catchUp, L10n.Notifications.catchUpTitle, detail: L10n.Settings.psCatchUpDetail, isOn: scheduler.isOn,
                          identifier: "catch-up-switch") { on in
            scheduler.setOn(on)
        }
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
