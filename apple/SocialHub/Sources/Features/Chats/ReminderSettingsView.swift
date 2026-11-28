// Settings → Reply reminders: the delay (Off, 1 hour … 1 week; default 2 days) and what this
// device does while the app is closed. Notification permission is asked only from here
// ("Allow notifications", or turning reminders on) or when you set your first reminder.
// For an account the delay is the same on all its devices (server setting).
//
// Web counterparts: frontend/src/lib/components/ReminderSettings.tsx (+ .css),
// frontend/src/lib/reply-reminders.ts (DELAY_CHOICES, reminderStatus)
import SwiftUI
import SocialHubKit

struct ReminderSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        let status = ReplyReminders.status(delayMinutes: model.replyDelay, permission: ChatReminders.shared.permission)
        VStack(alignment: .leading, spacing: 8) {
            ChoiceRow(title: "Reply reminders",
                      options: ReplyReminders.choices.map { ($0.minutes, $0.label) },
                      selection: Binding(get: { model.replyDelay }, set: { model.setReplyDelay($0) }),
                      identifier: "reply-reminders")
            Text("When someone is waiting for your reply and you haven’t set a reminder for that chat. \(status.note)")
                .font(.lexend(10.4))
                .foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("reply-reminders-note")
            if status.allow {
                Button { ChatReminders.shared.askPermission() } label: {
                    Text("Allow notifications")
                        .font(.lexend(12, .semibold))
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .frame(minHeight: 36)
                        .background(Capsule().fill(theme.accentSoft))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("reply-reminders-allow")
            }
        }
    }
}
