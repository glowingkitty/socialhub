// Settings → Notifications and reminders → "Notify me about" (docs/specs/push-notifications.md
// "Content notifications"): New messages, Group messages, Calls, Likes, Comments, all on by
// default. Accounts: the server keeps them for every device (ops `notification_settings`,
// `notification_settings_set`) and sends no push of a type that is off. Guests and the demo keep
// them on this device. A failed save shows what is saved and says so.
//
// Web counterparts: frontend/src/lib/components/NotificationTypeSettings.tsx (+ ReminderSettings.css),
// frontend/src/lib/notification-settings.ts
import SwiftUI
import SocialHubKit

extension AppModel {
    static let demoNotificationSwitchesKey = "socialhub-notification-switches-v1"

    /// Signed in: the switches are the account's (server); otherwise this device's.
    var notificationSwitchesOnAccount: Bool { guest.live?.isSignedIn == true }

    func notificationSwitches() async throws -> NotificationSwitches {
        if notificationSwitchesOnAccount, let live = guest.live { return try await live.notificationSwitches() }
        guard let data = UserDefaults.standard.data(forKey: Self.demoNotificationSwitchesKey),
              let saved = try? JSONDecoder().decode(NotificationSwitches.self, from: data) else { return NotificationSwitches() }
        return saved
    }

    func setNotificationSwitches(_ switches: NotificationSwitches) async throws -> NotificationSwitches {
        if notificationSwitchesOnAccount, let live = guest.live { return try await live.setNotificationSwitches(switches) }
        if let data = try? JSONEncoder().encode(switches) {
            UserDefaults.standard.set(data, forKey: Self.demoNotificationSwitchesKey)
        }
        return switches
    }
}

struct NotificationTypeSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var switches = NotificationSwitches()
    @State private var loaded = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(L10n.Notifications.typesHeading)
                .font(.lexend(12, .semibold))
                .foregroundStyle(theme.ink)
                .padding(.bottom, 2)
                .accessibilityAddTraits(.isHeader)
            ForEach(NotificationSwitches.Key.allCases, id: \.self) { key in
                SettingsCheckbox(title: key.label, on: switches[key], disabled: !loaded,
                                 identifier: "notify-\(key.rawValue)") { on in
                    Task { await toggle(key, on) }
                }
            }
            Text(NotificationSwitches.note(account: model.notificationSwitchesOnAccount))
                .font(.lexend(10.4))
                .foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("notify-note")
            if let error {
                Text(error)
                    .font(.lexend(10.4))
                    .foregroundStyle(Color.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("notify-error")
            }
        }
        .padding(.top, 14)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Notifications.typesHeading)
        .accessibilityIdentifier("notify-switches")
        .task(id: model.notificationSwitchesOnAccount) {
            // A failed load keeps what is shown (all on); the next visit tries again.
            if let saved = try? await model.notificationSwitches() { switches = saved }
            loaded = true
        }
    }

    /// One switch, at once on screen; an account saves all five on the server.
    private func toggle(_ key: NotificationSwitches.Key, _ on: Bool) async {
        let before = switches
        var next = switches
        next[key] = on
        switches = next
        error = nil
        do {
            switches = try await model.setNotificationSwitches(next)
        } catch {
            switches = before
            self.error = NotificationSwitches.saveFailed
        }
    }
}
