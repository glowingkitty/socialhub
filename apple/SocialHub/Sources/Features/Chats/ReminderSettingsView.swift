// Settings → Reply reminders: the delay (Off, 1 hour … 1 week; default 2 days) and what this
// device does while the app is closed. Notification permission is asked from here ("Allow
// notifications", or turning reminders on), when you set your first reminder, or by the in-context
// card (App/NotificationAskFlow.swift); never at launch or sign-in.
// For an account the delay is the same on all its devices (server setting).
// "Send test notification" pushes every device of the account and lists each one's result
// (docs/specs/push-notifications.md; AlertPushes.sendTest, SocialHubKit PushTest). Above it, the
// per-type switches for content notifications (NotificationTypeSettingsView).
//
// Web counterparts: frontend/src/lib/components/ReminderSettings.tsx (+ .css),
// frontend/src/lib/reply-reminders.ts (DELAY_CHOICES, reminderStatus), frontend/src/lib/push-test.ts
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
            // Which pushes come at all: messages, group messages, calls, likes, comments.
            NotificationTypeSettingsView()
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
            Button { pushes.sendTest() } label: {
                Text(sending ? "Sending…" : "Send test notification")
                    .font(.lexend(12, .semibold))
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .frame(minHeight: 36)
                    .background(Capsule().fill(theme.accentSoft))
                    .opacity(sending ? 0.6 : 1)
            }
            .buttonStyle(.pressable)
            .disabled(sending)
            .padding(.top, 6)
            .accessibilityIdentifier("push-test-send")
            Group {
                switch pushes.test {
                case .idle, .sending:
                    note("Checks that notifications reach each of your devices.", failed: false)
                case .failed(let message):
                    note(message, failed: true)
                case .done(let lines, let text):
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        HStack(spacing: 0) {
                            Rectangle().fill(line.ok ? theme.success : Color.red).frame(width: 3)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(line.label).font(.lexend(12, .semibold)).foregroundStyle(theme.ink)
                                Text(line.status).font(.lexend(12)).foregroundStyle(theme.ink)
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
            .accessibilityIdentifier("push-test-result")
        }
    }

    private func note(_ text: String, failed: Bool) -> some View {
        Text(text)
            .font(.lexend(10.4))
            .foregroundStyle(failed ? Color.red : theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}
