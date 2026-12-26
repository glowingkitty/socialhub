// Chat reminders on this device (docs/specs/chat-reminders.md): manual reminders (swipe → Remind)
// and reply reminders for chats waiting for your reply. Every device schedules its own LOCAL
// notifications (UNUserNotificationCenter time triggers) from the same data: manual reminders
// from the account's end-to-end encrypted record (synced), reply reminders from the server's
// `waiting_since` plus the delay. A one-second check keeps the pending notifications equal to
// that data, so a reminder done, edited or cancelled on another device, a reply from any device,
// or a new manual reminder withdraws or moves the pending notification after the next sync.
//
// Notifications name the chat or person only ("Chat with Christopher is waiting for your reply",
// "Reminder: Lena" / "Time to follow up."), never message text: they show on the lock screen.
// While the app is open a due reminder is an in-app toast with "Open" (iOS keeps app
// notifications out of the foreground unless the app shows them itself); reminders the system
// already showed while the app was in the background are not shown again.
//
// Allowed difference from the web: local notifications instead of Web Push (root AGENTS.md
// "Allowed differences", native-only 3).
//
// Web counterparts: frontend/src/lib/chat-reminders.ts (startChatReminders,
// askNotificationPermission, setChatReminder), frontend/src/lib/reply-reminders.ts,
// frontend/static/reminder-sw.js (wording)
import Foundation
import UserNotifications
import SocialHubKit

@MainActor
@Observable
final class ChatReminders {
    static let shared = ChatReminders()

    /// For the settings note ("Allow notifications" while not determined).
    private(set) var permission: ReplyReminders.Permission = .notDetermined

    @ObservationIgnored private var loop: Task<Void, Never>?
    @ObservationIgnored private weak var model: AppModel?
    /// UI tests never trigger the system permission alert or schedule real notifications.
    @ObservationIgnored private let enabled = !ProcessInfo.processInfo.arguments.contains("-SHUITest")
    /// What this device asked the system to show (id → plan), to change only the differences.
    @ObservationIgnored private var scheduled: [String: ReplyReminders.Planned] = [:]
    @ObservationIgnored private var firing = false
    /// Manual reminders fired here (`chat@time`), so a sync still on its way can't fire them twice.
    @ObservationIgnored private var fired: Set<String> = []

    /// Starts the check once (fires wherever you are in the app, like the web).
    func start(_ model: AppModel) {
        self.model = model
        guard loop == nil else { return }
        Task { await refreshPermission() }
        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                await self?.tick()
            }
        }
    }

    func refreshPermission() async {
        guard enabled else { return }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined: permission = .notDetermined
        case .denied: permission = .denied
        default: permission = .granted
        }
    }

    /// Asked only in context: the first reminder you set, turning reply reminders on, or
    /// "Allow notifications" in settings. Never at launch.
    func askPermission() {
        guard enabled, permission == .notDetermined else { return }
        Task {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
            await refreshPermission()
            scheduled = [:]
        }
    }

    private func tick() async {
        guard let model, !firing else { return }
        let now = Date()
        // Demo chats: when a wait was first seen (checked on a copy; writing state every second
        // would re-render and save for nothing).
        var chats = model.state.conversations
        if ReplyReminders.stamp(&chats, now: now) { model.state.conversations = chats }
        let manual = ChatActions.dueReminders(model.state.conversations, now: now)
            .filter { !fired.contains("\($0.id)@\($0.reminder ?? "")") } // i18n-ignore
        let replies = ReplyReminders.due(model.state.conversations, now: now, delayMinutes: model.replyDelay)
        if !manual.isEmpty || !replies.isEmpty {
            firing = true
            // Shown by the system while the app was in the background: don't show it again.
            var delivered: Set<String> = []
            if enabled {
                delivered = Set(await UNUserNotificationCenter.current().deliveredNotifications().map(\.request.identifier))
            }
            for chat in manual { fireManual(chat, quiet: delivered.contains(ReplyReminders.manualId(chat.id))) }
            fireReplies(replies, show: replies.filter { !delivered.contains(ReplyReminders.replyId($0.id)) })
            firing = false
        }
        reconcile(now: now)
    }

    private func fireManual(_ chat: Conversation, quiet: Bool) {
        guard let model else { return }
        fired.insert("\(chat.id)@\(chat.reminder ?? "")") // i18n-ignore
        model.state.setChatReminder(chat.id, at: nil)
        // Done on every device; reply reminders stay paused until you reply.
        if let live = model.guest.live, live.isSignedIn {
            Task { try? await live.setReminder(chat.id, at: nil, done: true) }
        }
        guard !quiet else { return }
        model.notify(ReplyReminders.manualTitle(chat.title), action: openAction(chat.id))
    }

    private func fireReplies(_ chats: [Conversation], show: [Conversation]) {
        guard let model else { return }
        for chat in chats {
            if let index = model.state.conversations.firstIndex(where: { $0.id == chat.id }) {
                model.state.conversations[index].replyRemindedFor = ReplyReminders.waitingSince(chat)
            }
        }
        guard !show.isEmpty else { return }
        model.notify(ReplyReminders.text(show.map(\.title)), action: show.count == 1 ? openAction(show[0].id) : nil)
    }

    private func openAction(_ id: String) -> ToastAction {
        ToastAction(title: L10n.Notifications.open) { [weak model] in
            guard let model else { return }
            if model.section != .chats { model.select(.chats) }
            model.openChat(id)
        }
    }

    /// Keeps the system's pending notifications equal to the plan (adds, moves, withdraws).
    private func reconcile(now: Date) {
        guard enabled, permission == .granted, let model else { return }
        let plan = ReplyReminders.plan(model.state.conversations, now: now, delayMinutes: model.replyDelay)
        let next = Dictionary(plan.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        guard next != scheduled else { return }
        let center = UNUserNotificationCenter.current()
        let gone = scheduled.keys.filter { next[$0] == nil }
        if !gone.isEmpty { center.removePendingNotificationRequests(withIdentifiers: Array(gone)) }
        for planned in plan where scheduled[planned.id] != planned {
            let content = UNMutableNotificationContent()
            content.title = planned.title
            content.body = planned.body
            QuietNotifications.apply(content) // lockdown: "New message" only
            content.sound = .default
            content.threadIdentifier = planned.id
            content.userInfo = ["chat": planned.chatId]
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, planned.date.timeIntervalSince(now)), repeats: false)
            center.add(UNNotificationRequest(identifier: planned.id, content: content, trigger: trigger))
        }
        scheduled = next
    }

    /// "Delete account" and sign-out: every pending and delivered reminder.
    func withdrawAll() {
        scheduled = [:]
        guard enabled else { return }
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
    }

    /// Removes a chat's pending and delivered reminders (a deleted chat).
    func withdraw(_ chatId: String) {
        let ids = [ReplyReminders.manualId(chatId), ReplyReminders.replyId(chatId)]
        for id in ids { scheduled[id] = nil }
        guard enabled else { return }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }
}
