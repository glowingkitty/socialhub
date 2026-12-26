// Settings → Notifications, refined: what you are notified about, reminders, email and this device.
// Today's views stay beside their features and are used while the refined design is off.
//
// Web counterparts: frontend/src/lib/components/refined-settings/RefinedSettings.tsx (`notifications`),
// NotificationTypeSettings.tsx, ReminderSettings.tsx, CatchUpReminderSetting.tsx, BirthdayReminderSetting.tsx,
// CalendarSetting.tsx, ConnectionSettings.tsx (EmailNotificationSettings)
import SwiftUI
import SocialHubKit

struct RefinedNotificationsPage: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let status = ReplyReminders.status(delayMinutes: model.replyDelay, permission: ChatReminders.shared.permission)
        if ChatReminders.shared.permission == .denied {
            RefinedNotice(icon: .bell, text: status.note, warning: true)
                .accessibilityIdentifier("notification-help")
        }
        RefinedSettingsBlock(title: L10n.Notifications.typesHeading, more: [
            RefinedSettingsMore(label: L10n.Settings.psWhereTheyArrive, text: NotificationSwitches.note(account: model.notificationSwitchesOnAccount),
                                identifier: "notify-note"),
            RefinedSettingsMore(label: L10n.Notifications.typeCalls, text: L10n.Settings.callsNotificationNote),
        ], identifier: "notifications-types") {
            RefinedNotificationTypeSettingsView()
        }
        RefinedSettingsBlock(title: L10n.Settings.psReminders, more: [
            RefinedSettingsMore(label: L10n.Notifications.replyRemindersLabel, text: L10n.Notifications.replyRemindersIntro + " " + status.note,
                                identifier: "reply-reminders-note"),
            RefinedSettingsMore(label: L10n.Notifications.catchUpTitle, text: L10n.Notifications.catchUpNote, identifier: "catch-up-note"),
            RefinedSettingsMore(label: L10n.Notifications.birthdayRemindersTitle, text: L10n.Notifications.birthdayRemindersNote),
            RefinedSettingsMore(label: L10n.Events.calendarModeTitle, text: L10n.Events.calendarSettingNoteApp),
        ], identifier: "notifications-reminders") {
            RefinedReplyReminderRow()
            RefinedCatchUpSettingsView()
            RefinedBirthdayReminderSettingView()
            RefinedCalendarSyncSettingView()
        }
        RefinedEmailNotificationSettingsView()
        RefinedSettingsBlock(title: L10n.Settings.psThisDevice, identifier: "notifications-device") {
            RefinedNotificationDeviceRows()
        }
    }
}

struct RefinedNotificationTypeSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var switches = NotificationSwitches()
    @State private var loaded = false
    @State private var error = ""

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
            ForEach(NotificationSwitches.Key.allCases, id: \.self) { key in
                RefinedSettingsSwitch(glyph(key), key.label, isOn: switches[key], disabled: !loaded,
                                  identifier: "notify-\(key.rawValue)") { on in
                    Task { await toggle(key, on) }
                }
            }
            RefinedSettingsStatus(text: error, identifier: "notify-error")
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
        error = ""
        do {
            switches = try await model.setNotificationSwitches(next)
        } catch {
            switches = before
            self.error = NotificationSwitches.saveFailed
        }
    }
}

/// Notifications → Reminders → Reply reminders: a row with the delay that opens the choices in
/// the bottom sheet (web `ReplyReminderRow`). Choices: "reply-reminders-0" … (Off first).
struct RefinedReplyReminderRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        RefinedSettingsPickRow(.clock, L10n.Notifications.replyRemindersLabel,
                         options: ReplyReminders.choices.map { RefinedChoice($0.minutes, $0.minutes == nil ? .eyeOff : .clock, $0.label) },
                         selection: model.replyDelay, identifier: "reply-reminders") { next in
            model.setReplyDelay(next)
        }
    }
}

/// Notifications → This device: "Allow notifications" while it is still to be asked, and "Send
/// test notification" with each device's result (web `NotificationDeviceRows`).
struct RefinedNotificationDeviceRows: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let status = ReplyReminders.status(delayMinutes: model.replyDelay, permission: ChatReminders.shared.permission)
        VStack(spacing: 0) {
            if status.allow {
                RefinedSettingsRow(.bell, L10n.Notifications.allowNotifications, arrow: false,
                            identifier: "reply-reminders-allow") { ChatReminders.shared.askPermission() }
            }
            RefinedPushTestRow()
        }
    }
}

/// "Send test notification" and the per-device result (web: the `.test` button and
/// `#push-test-result` in ReminderSettings.tsx).
struct RefinedPushTestRow: View {
    @Environment(\.theme) private var theme
    private var pushes: AlertPushes { AlertPushes.shared }

    var body: some View {
        let sending = pushes.test == .sending
        VStack(alignment: .leading, spacing: 6) {
            RefinedSettingsRow(.send, sending ? L10n.Notifications.testSending : L10n.Notifications.testSend,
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
                            Rectangle().fill(line.ok ? theme.success : theme.error).frame(width: 3)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(line.label).font(RefinedText.smallStrong).foregroundStyle(theme.ink)
                                Text(line.status).font(RefinedText.small).foregroundStyle(theme.ink)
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
            .font(RefinedText.small)
            .foregroundStyle(failed ? theme.error : theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Notifications → Reminders → Catch-up reminders; the explanation is under "Learn more".
struct RefinedCatchUpSettingsView: View {
    var body: some View {
        let scheduler = CatchUpScheduler.shared
        RefinedSettingsSwitch(.catchUp, L10n.Notifications.catchUpTitle, detail: L10n.Settings.psCatchUpDetail, isOn: scheduler.isOn,
                          identifier: "catch-up-switch") { on in
            scheduler.setOn(on)
        }
    }
}

/// Settings → Notifications → Reminders → Birthday reminders (on by default, the same on all your
/// devices); the explanation is under "Learn more". Web: BirthdayReminderSetting.tsx.
struct RefinedBirthdayReminderSettingView: View {
    @Environment(AppModel.self) private var model
    @State private var on = true

    var body: some View {
        RefinedSettingsSwitch(.cake, L10n.Notifications.birthdayRemindersTitle, detail: L10n.Settings.psBirthdayDetail, isOn: on,
                          identifier: "birthday-reminders-switch") { next in
            on = next
            Task {
                if let live = model.guest.live, live.isSignedIn { _ = try? await live.setOwnBirthday(reminders: next) }
                else { var own = BirthdayStore.demo; own.reminders = next; BirthdayStore.demo = own }
                if next { ChatReminders.shared.askPermission() }
                BirthdayScheduler.shared.settingsChanged()
            }
        }
        .task {
            if let live = model.guest.live, live.isSignedIn { on = (try? await live.loadOwnBirthday())?.reminders ?? on }
            else { on = BirthdayStore.demo.reminders }
        }
    }
}

/// Settings → Notifications → Reminders → Calendar: Off / Only add / Add and keep up to date, a
/// row with the current mode that opens the choices in the bottom sheet (choices
/// "calendar-sync-mode-0" …). The web has one switch (no calendar access in a browser); the
/// explanation is under "Learn more" (calendarSettingNoteApp).
struct RefinedCalendarSyncSettingView: View {
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    @State private var mode = CalendarSync.mode ?? .off
    @State private var denied = false

    private var options: [RefinedChoice<CalendarSyncMode>] {
        [RefinedChoice(.off, .eyeOff, L10n.Events.calendarModeOffLabel),
         RefinedChoice(.add, .calendar, L10n.Events.calendarModeAddLabel),
         RefinedChoice(.keep, .calendar, L10n.Events.calendarModeKeepLabel)]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            RefinedSettingsPickRow(.calendar, L10n.Events.calendarModeTitle, options: options, selection: mode,
                             identifier: "calendar-sync-mode") { pick($0) }
            if denied {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.Events.calendarDeniedNote)
                        .font(RefinedText.small).foregroundStyle(theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("calendar-sync-denied")
                    RefinedSmallButton(title: L10n.Events.calendarOpenSettings, identifier: "calendar-sync-open-settings") {
                        #if os(iOS)
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        #else
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") { openURL(url) } // i18n-ignore: system URL
                        #endif
                    }
                }
                .padding(.horizontal, 14).padding(.bottom, 10)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("calendar-sync-settings")
    }

    private func pick(_ next: CalendarSyncMode) {
        mode = next
        Task { denied = !(await CalendarSync.shared.choose(next)) }
    }
}

struct RefinedEmailNotificationSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var settings: EmailSettings?
    @State private var status = ""

    var body: some View {
        if model.guest.live?.isSignedIn ?? true {
            let current = settings ?? EmailSettings(connectionRequests: true, nativeApp: !model.guest.isLive)
            // Notifications → Email (web `EmailNotificationSettings section`): one switch; what the
            // email says (never who it is from) is one tap away under "Learn more".
            RefinedSettingsBlock(title: L10n.Settings.psEmail,
                            more: [RefinedSettingsMore(label: L10n.Requests.emailNewRequests, text: current.note, identifier: "email-settings-note")],
                            identifier: "email-settings") {
                VStack(spacing: 0) {
                    RefinedSettingsSwitch(.mail, L10n.Requests.emailNewRequests,
                                      detail: current.nativeApp ? L10n.Settings.psEmailNativeApp : L10n.Settings.psEmailDetail,
                                      isOn: settings?.connectionRequests ?? true, disabled: settings == nil,
                                      identifier: "email-connection-requests") { on in
                        Task { await toggle(on) }
                    }
                    RefinedSettingsStatus(text: status, identifier: "email-settings-status")
                }
            }
            .task {
                do {
                    settings = try await model.emailSettings()
                } catch {
                    status = CoreErrors.message(error, fallback: L10n.Requests.emailLoadFailed)
                }
            }
        }
    }

    private func toggle(_ on: Bool) async {
        status = ""
        do {
            settings = try await model.setEmailSettings(connectionRequests: on)
            status = L10n.Requests.saved
        } catch {
            status = CoreErrors.message(error, fallback: L10n.Requests.emailSaveFailed)
        }
    }
}
