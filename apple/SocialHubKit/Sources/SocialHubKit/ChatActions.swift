// Chat list actions (swipe, "⋯" menu, long press) as pure helpers over the local
// conversations. Swipe right reveals Unread → Pin → Remind; swipe left Archive → Delete →
// Mute. A full swipe past the lock-in point triggers the first action of that side (Unread
// on the right, Archive on the left). Times are stored as ISO strings like the web.
//
// Web counterparts: frontend/src/lib/chat-actions.ts, frontend/src/lib/chat-reminders.ts
// (dueReminders), frontend/src/lib/pages/ChatsPage.tsx (act, setReminder, delete)
import Foundation

public enum ChatAction: String, CaseIterable, Sendable, Hashable {
    case unread, pin, remind, archive, delete, mute
}

public enum SwipeSide: String, Sendable {
    /// Swipe right (the row moves towards the trailing edge): Unread, Pin, Remind.
    case start
    /// Swipe left: Archive, Delete, Mute.
    case end
}

public enum SwipeRelease: String, Sendable {
    case closed, open, full
}

public enum ChatSwipe {
    /// In reveal order: the first is uncovered first and is the full-swipe action.
    public static func actions(_ side: SwipeSide) -> [ChatAction] {
        switch side {
        case .start: [.unread, .pin, .remind]
        case .end: [.archive, .delete, .mute]
        }
    }
    /// Width of one action button (pt).
    public static let actionWidth: Double = 76
    /// Fully open: all three buttons of a side.
    public static let openWidth: Double = actionWidth * 3

    /// The point past which a full swipe locks in: beyond the open buttons, or 60% of the row.
    public static func lockInPoint(_ rowWidth: Double) -> Double {
        max(openWidth + 48, rowWidth * 0.6)
    }

    /// Finger travel → row offset: 1:1 up to the limit, then rubber-band resistance.
    public static func rubberBand(_ travel: Double, limit: Double) -> Double {
        let distance = abs(travel)
        if distance <= limit { return travel }
        let over = distance - limit
        return (travel < 0 ? -1 : 1) * (limit + over * 0.35)
    }

    /// How many buttons of a side an offset uncovers (0–3), in reveal order.
    public static func revealedCount(_ offset: Double) -> Int {
        max(0, min(3, Int((abs(offset) / actionWidth - 0.15).rounded(.up))))
    }

    /// How far one button (slot 0 = nearest the edge) is uncovered, 0…1: drives each button's
    /// icon scale and opacity continuously from the drag.
    public static func slotProgress(_ offset: Double, slot: Int) -> Double {
        min(1, max(0, (abs(offset) - Double(slot) * actionWidth) / actionWidth))
    }

    /// Where a released row goes: closed, open (buttons tappable), or the full-swipe action.
    public static func releaseTarget(_ offset: Double, rowWidth: Double) -> SwipeRelease {
        let distance = abs(offset)
        if distance >= lockInPoint(rowWidth) { return .full }
        if distance >= actionWidth * 0.5 { return .open }
        return .closed
    }

    /// Release with the finger's speed (pt/s): a flick opens or closes the row like iOS Mail,
    /// but only a row that is past the lock-in point at release runs the full-swipe action
    /// (unless it is flicked back hard).
    public static func releaseTarget(_ offset: Double, velocity: Double, rowWidth: Double) -> SwipeRelease {
        if abs(offset) >= lockInPoint(rowWidth) {
            let flickedBack = (offset > 0 && velocity < -600) || (offset < 0 && velocity > 600)
            return flickedBack ? .open : .full
        }
        let projected = offset + velocity * 0.12
        if offset != 0, (projected > 0) != (offset > 0) { return .closed }
        let target = releaseTarget(projected, rowWidth: rowWidth)
        return target == .full ? .open : target
    }

    public static func side(of offset: Double) -> SwipeSide { offset > 0 ? .start : .end }
}

public enum MuteChoice: String, CaseIterable, Sendable {
    case oneHour = "1h", eightHours = "8h", oneWeek = "1w", always

    public var label: String {
        switch self {
        case .oneHour: L10n.Chats.mute1h
        case .eightHours: L10n.Chats.mute8h
        case .oneWeek: L10n.Chats.mute1w
        case .always: L10n.Chats.muteAlways
        }
    }
}

public enum RemindChoice: String, CaseIterable, Sendable {
    case oneHour = "1h", evening, morning, week

    public var label: String {
        switch self {
        case .oneHour: L10n.Chats.remindIn1h
        case .evening: L10n.Chats.remindEvening
        case .morning: L10n.Chats.remindMorning
        case .week: L10n.Chats.remindNextWeek
        }
    }
}

public enum ChatActions {
    /// When a chat last had activity (docs/specs/chat-list.md "Order"; web `chatActivity`): the
    /// newest of its last message, sent or received (the server's time), and the server's
    /// `lastActivityAt` (a message this device hasn't loaded yet). Demo fixtures have only a label
    /// ("Yesterday", "10:28"), read against the demo's today. nil: no activity known yet.
    public static func activity(_ chat: Conversation) -> Date? {
        let last = chat.messages.last { $0.upload == nil || $0.sentAt != nil }
        let server = chat.lastActivityAt.flatMap(SharedFormatters.parseISO)
        if let newest = [last?.sentAt, server].compactMap({ $0 }).max() { return newest }
        guard let last else { return nil }
        return ListGrouper.postDate(last.time, now: ListGrouper.demoToday) ?? .distantPast
    }

    /// The chat list's order (web `chatListOrder`): pinned chats first, then newest activity
    /// first; a chat without activity yet (just started here) stays at the top of its group;
    /// equal times keep the original order. Archived chats only in the archive.
    public static func listOrder(_ chats: [Conversation], archived: Bool = false) -> [Conversation] {
        let keyed = chats.filter { ($0.archived == true) == archived }.enumerated()
            .map { (chat: $1, index: $0, at: activity($1) ?? .distantFuture) }
        return keyed.sorted { a, b in
            let pa = a.chat.pinned == true, pb = b.chat.pinned == true
            if pa != pb { return pa }
            if a.at != b.at { return a.at > b.at }
            return a.index < b.index
        }.map(\.chat)
    }

    public static func isUnread(_ chat: Conversation) -> Bool { chat.unread > 0 }

    /// Mark as unread (one unread message) or as read.
    public static func toggleUnread(_ chat: inout Conversation) {
        chat.unread = chat.unread > 0 ? 0 : 1
    }

    // MARK: Time

    /// ISO 8601 with milliseconds in UTC, like the web's `Date.toISOString()`.
    public static func iso(_ date: Date) -> String {
        SharedFormatters.isoMilliseconds(date)
    }

    public static func date(_ iso: String) -> Date? {
        SharedFormatters.parseISO(iso)
    }

    public static func muteUntil(_ choice: MuteChoice, now: Date) -> String {
        let hours: Double
        switch choice {
        case .always: return "always"
        case .oneHour: hours = 1
        case .eightHours: hours = 8
        case .oneWeek: hours = 24 * 7
        }
        return iso(now.addingTimeInterval(hours * 3600))
    }

    public static func isMuted(_ chat: Conversation, now: Date) -> Bool {
        guard let until = chat.mutedUntil, !until.isEmpty else { return false }
        if until == "always" { return true }
        return (date(until) ?? .distantPast) > now
    }

    /// In 1 hour; this evening 18:00 (tomorrow's if past); tomorrow 09:00; next Monday 09:00.
    public static func remindAt(_ choice: RemindChoice, now: Date, calendar: Calendar = .current) -> Date {
        func at(_ day: Date, hour: Int) -> Date {
            calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day
        }
        func adding(days: Int, to day: Date) -> Date {
            calendar.date(byAdding: .day, value: days, to: day) ?? day
        }
        switch choice {
        case .oneHour:
            return now.addingTimeInterval(3600)
        case .evening:
            let evening = at(now, hour: 18)
            return evening <= now ? adding(days: 1, to: evening) : evening
        case .morning:
            return at(adding(days: 1, to: now), hour: 9)
        case .week:
            // JS getDay(): Sunday 0 … Saturday 6; Calendar weekday: Sunday 1 … Saturday 7.
            let day = calendar.component(.weekday, from: now) - 1
            let untilMonday = (8 - day) % 7 == 0 ? 7 : (8 - day) % 7
            return at(adding(days: untilMonday, to: now), hour: 9)
        }
    }

    /// Chats whose reminder is due at `now`.
    public static func dueReminders(_ chats: [Conversation], now: Date) -> [Conversation] {
        chats.filter { chat in
            guard let reminder = chat.reminder, let at = date(reminder) else { return false }
            return at <= now
        }
    }

    /// "Today 18:00", "Tomorrow 09:00", or "Mon, 30 Nov 09:00" (24-hour, in the UI language like the web).
    public static func reminderLabel(_ iso: String, now: Date, calendar: Calendar = .current) -> String {
        guard let at = date(iso) else { return "" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
                                           to: calendar.startOfDay(for: at)).day ?? 0
        let parts = calendar.dateComponents([.hour, .minute], from: at)
        let time = String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
        if days == 0 { return L10n.Chats.reminderToday(time: time) }
        if days == 1 { return L10n.Chats.reminderTomorrow(time: time) }
        return L10n.Chats.reminderOnDate(date: L10nFormat.date(at, template: "EEEdMMM", timeZone: calendar.timeZone), time: time)
    }

    // MARK: Labels

    /// The short label under a swipe button.
    public static func label(_ action: ChatAction, _ chat: Conversation, now: Date) -> String {
        switch action {
        case .unread: isUnread(chat) ? L10n.Chats.actionRead : L10n.Chats.actionUnread
        case .pin: chat.pinned == true ? L10n.Chats.actionUnpin : L10n.Chats.actionPin
        case .remind: L10n.Chats.actionRemind
        case .archive: chat.archived == true ? L10n.Chats.actionUnarchive : L10n.Chats.actionArchive
        case .delete: L10n.Common.delete
        case .mute: isMuted(chat, now: now) ? L10n.Chats.actionUnmute : L10n.Chats.actionMute
        }
    }

    /// Accessible name of a swipe button ("Mark as unread", "Set a reminder", …).
    public static func accessibleName(_ action: ChatAction, _ chat: Conversation, now: Date) -> String {
        switch action {
        case .unread: isUnread(chat) ? L10n.Chats.markRead : L10n.Chats.markUnread
        case .remind: L10n.Chats.setReminder
        default: label(action, chat, now: now)
        }
    }

    /// Menu item text: "Mark as unread/read", the others by their short label, "…" where a
    /// picker follows.
    public static func menuTitle(_ action: ChatAction, _ chat: Conversation, now: Date) -> String {
        let short = label(action, chat, now: now)
        switch action {
        case .unread: return accessibleName(action, chat, now: now)
        case .remind: return short + "…"
        case .mute: return isMuted(chat, now: now) ? short : short + "…"
        default: return short
        }
    }

    /// Order of the "⋯" menu.
    public static let menuOrder: [ChatAction] = [.unread, .pin, .remind, .archive, .delete, .mute]
}

public extension DemoState {
    private mutating func updateChat(_ id: String, _ change: (inout Conversation) -> Void) -> Bool {
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return false }
        change(&conversations[index])
        return true
    }

    @discardableResult
    mutating func toggleChatUnread(_ id: String) -> Bool { updateChat(id) { ChatActions.toggleUnread(&$0) } }

    @discardableResult
    mutating func toggleChatPinned(_ id: String) -> Bool { updateChat(id) { $0.pinned = !($0.pinned ?? false) } }

    @discardableResult
    mutating func setChatArchived(_ id: String, _ archived: Bool) -> Bool { updateChat(id) { $0.archived = archived } }

    /// Mute until an ISO time or "always"; nil unmutes.
    @discardableResult
    mutating func setChatMuted(_ id: String, until: String?) -> Bool { updateChat(id) { $0.mutedUntil = until } }

    @discardableResult
    mutating func setChatReminder(_ id: String, at date: Date?) -> Bool {
        updateChat(id) { $0.reminder = date.map(ChatActions.iso) }
    }

    /// Removes a conversation from this device; returns it (nil when there was none).
    @discardableResult
    mutating func deleteChat(_ id: String) -> Conversation? {
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { return nil }
        return conversations.remove(at: index)
    }

    /// Due reminders fire once: their chats are returned and the reminders cleared.
    mutating func takeDueReminders(now: Date) -> [Conversation] {
        let due = ChatActions.dueReminders(conversations, now: now)
        for chat in due { _ = updateChat(chat.id) { $0.reminder = nil } }
        return due
    }
}
