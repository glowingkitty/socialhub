// Settings → Notifications → "Notify me about" (one switch row each; where they arrive is under
// the section's "Learn more", NotificationSwitches.note) (docs/specs/push-notifications.md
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

    private func glyph(_ key: NotificationSwitches.Key) -> SettingsGlyph {
        switch key {
        case .messages: .chat
        case .groups: .group
        case .calls: .call
        case .likes: .heart
        case .comments: .comment
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(NotificationSwitches.Key.allCases.enumerated()), id: \.element) { index, key in
                if index > 0 { SettingsHairline() }
                SettingsSwitchRow(glyph(key), key.label, isOn: switches[key], disabled: !loaded,
                                  identifier: "notify-\(key.rawValue)") { on in
                    Task { await toggle(key, on) }
                }
            }
            if let error {
                Text(error)
                    .font(.lexend(13.6))
                    .foregroundStyle(theme.error)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14).padding(.bottom, 10)
                    .accessibilityIdentifier("notify-error")
            }
        }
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
