// Settings → Notifications (owner, 23 Dec 2026: one row per setting): Reminders → Reply reminders,
// the delay (Off, 1 hour … 1 week; default 2 days) and what this
// device does while the app is closed. Notification permission is asked from here ("Allow
// notifications", or turning reminders on), when you set your first reminder, or by the in-context
// card (App/NotificationAskFlow.swift); never at launch or sign-in.
// For an account the delay is the same on all its devices (server setting).
// "Send test notification" pushes every device of the account and lists each one's result
// (docs/specs/push-notifications.md; AlertPushes.sendTest, SocialHubKit PushTest), in This device.
// The page itself is composed in Shell/DemoMenu.swift like the web AppShell.tsx.
//
// Web counterparts: frontend/src/lib/components/ReminderSettings.tsx (ReplyReminderRow,
// NotificationDeviceRows, reminderStatusNote; + .css),
// frontend/src/lib/reply-reminders.ts (DELAY_CHOICES, reminderStatus), frontend/src/lib/push-test.ts
import SwiftUI
import SocialHubKit

/// Notifications → Reminders → Reply reminders: a row with the delay that opens the choices in
/// the bottom sheet (web `ReplyReminderRow`). Choices: "reply-reminders-0" … (Off first).
struct ReplyReminderRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        SettingsValueRow(icon: .clock, label: L10n.Notifications.replyRemindersLabel,
                         options: ReplyReminders.choices.map { SettingsChoice($0.minutes, $0.minutes == nil ? .eyeOff : .clock, $0.label) },
                         selection: model.replyDelay, identifier: "reply-reminders") { next in
            model.setReplyDelay(next)
        }
    }
}

enum ReminderSettings {
    /// What reply reminders do on this device; under the Reminders section's "Learn more"
    /// (web `reminderStatusNote`).
    @MainActor static func note(_ model: AppModel) -> String {
        let status = ReplyReminders.status(delayMinutes: model.replyDelay, permission: ChatReminders.shared.permission)
        return L10n.Notifications.replyRemindersIntro + " " + status.note
    }
}

/// Notifications → This device: "Allow notifications" while it is still to be asked, and "Send
/// test notification" with each device's result (web `NotificationDeviceRows`).
struct NotificationDeviceRows: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let status = ReplyReminders.status(delayMinutes: model.replyDelay, permission: ChatReminders.shared.permission)
        VStack(spacing: 0) {
            if status.allow {
                SettingsRow(.bell, L10n.Notifications.allowNotifications, arrow: false,
                            identifier: "reply-reminders-allow") { ChatReminders.shared.askPermission() }
                SettingsHairline()
            }
            PushTestRow()
        }
    }
}

/// "Send test notification" and the per-device result (web: the `.test` button and
/// `#push-test-result` in ReminderSettings.tsx).
struct PushTestRow: View {
    @Environment(\.theme) private var theme
    private var pushes: AlertPushes { AlertPushes.shared }

    var body: some View {
        let sending = pushes.test == .sending
        VStack(alignment: .leading, spacing: 6) {
            SettingsRow(.send, sending ? L10n.Notifications.testSending : L10n.Notifications.testSend,
                        detail: L10n.Settings.psTestDetail, arrow: false, identifier: "push-test-send") { pushes.sendTest() }
                .disabled(sending)
            Group {
                switch pushes.test {
                case .idle, .sending:
                    EmptyView()
                case .failed(let message):
                    note(message, failed: true)
                case .done(let lines, let text):
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        HStack(spacing: 0) {
                            Rectangle().fill(line.ok ? theme.success : Color.red).frame(width: 3)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(line.label).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
                                Text(line.status).font(.lexend(13.6)).foregroundStyle(theme.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.horizontal, 10).padding(.vertical, 8)
                            Spacer(minLength: 0)
                        }
                        .background(theme.surfaceStrong)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("push-test-line")
                    }
                    if let text { note(text, failed: false) }
                }
            }
            .padding(.horizontal, 14)
            .accessibilityIdentifier("push-test-result")
        }
        .padding(.bottom, pushes.test == .idle || pushes.test == .sending ? 0 : 10)
    }

    private func note(_ text: String, failed: Bool) -> some View {
        Text(text)
            .font(.lexend(13.6))
            .foregroundStyle(failed ? Color.red : theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}
