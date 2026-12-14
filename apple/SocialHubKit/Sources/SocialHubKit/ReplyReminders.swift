// Reply reminders: a chat where someone else wrote last waits for your reply. Unless the chat
// has a manual reminder (swipe → Remind), you're reminded once per wait after a delay you choose
// (default 2 days, or off). Wording names the chat or person, never the message.
// Docs: docs/specs/chat-reminders.md.
//
// For accounts the server says which chats wait and since when (`waiting_since`, from message
// metadata it already has); demo chats work it out from their messages and keep the time they
// were first seen waiting in `waitingStamp`.
//
// Web counterparts: frontend/src/lib/reply-reminders.ts (isUnanswered, waitingSinceOf,
// dueReplyReminders, replyReminderText, reminderStatus; tests:
// frontend/tests/unit/reply-reminders.spec.ts)
import Foundation

public enum ReplyReminders {
    public static let defaultDelayMinutes = 2 * 24 * 60
    /// Settings choices in web order; nil is Off.
    public static let delays: [Int?] = [nil, 60, 24 * 60, 2 * 24 * 60, 3 * 24 * 60, 7 * 24 * 60]
    /// The delay choices with their labels in the UI language ("Off", "After 1 hour" … "After 1 week").
    public static var choices: [(minutes: Int?, label: String)] { delays.map { ($0, label($0)) } }
    /// "Off", "After 1 hour", "After 2 days", "After 1 week" (web `delayLabel`).
    public static func label(_ minutes: Int?) -> String {
        guard let minutes else { return L10n.Common.off }
        if minutes > 0, minutes % (7 * 24 * 60) == 0 { return L10n.Notifications.delayWeeks(count: minutes / (7 * 24 * 60)) }
        if minutes > 0, minutes % (24 * 60) == 0 { return L10n.Notifications.delayDays(count: minutes / (24 * 60)) }
        if minutes > 0, minutes % 60 == 0 { return L10n.Notifications.delayHours(count: minutes / 60) }
        return L10n.Notifications.delayMinutes(count: minutes)
    }
    public static var title: String { L10n.Notifications.replyTitle }
    public static var manualBody: String { L10n.Notifications.manualBody }
    public static func manualTitle(_ chatTitle: String) -> String {
        chatTitle.isEmpty ? L10n.Notifications.manualTitleUnnamed : L10n.Notifications.manualTitle(name: chatTitle)
    }

    /// Someone else wrote last (account chats: the server says so).
    public static func isUnanswered(_ chat: Conversation) -> Bool {
        if chat.serverWaiting == true { return chat.waitingSince != nil }
        guard let last = MessageSummaries.lastVisible(chat.messages) else { return false }
        return last.authorId != "me"
    }

    /// When the wait began (ISO): the first message after your last one, or when this device
    /// first saw it; nil when not waiting.
    public static func waitingSince(_ chat: Conversation) -> String? {
        if chat.serverWaiting == true { return chat.waitingSince }
        guard isUnanswered(chat) else { return nil }
        var since: String?
        for message in chat.messages {
            if message.authorId == "me" { since = nil }
            else if since == nil { since = message.sentAt.map(ChatActions.iso) ?? "" }
        }
        if let since, !since.isEmpty { return since }
        return chat.waitingStamp
    }

    /// When the reply reminder for this wait is due (nil: none — not waiting, a manual
    /// reminder, off, or already reminded).
    public static func dueDate(_ chat: Conversation, delayMinutes: Int?) -> Date? {
        guard let delayMinutes, chat.reminder == nil, isUnanswered(chat),
              let since = waitingSince(chat), chat.replyRemindedFor != since,
              let start = ChatActions.date(since) else { return nil }
        return start.addingTimeInterval(Double(delayMinutes) * 60)
    }

    /// Chats to remind about at `now`.
    public static func due(_ chats: [Conversation], now: Date, delayMinutes: Int?) -> [Conversation] {
        chats.filter { chat in dueDate(chat, delayMinutes: delayMinutes).map { $0 <= now } ?? false }
    }

    /// "Chat with Christopher is waiting for your reply", "Christopher and Anthony are waiting
    /// for your reply", "Christopher, Anthony and 2 more are waiting for your reply".
    public static func text(_ titles: [String]) -> String {
        let known = titles.filter { !$0.isEmpty }
        if known.isEmpty {
            return titles.count > 1 ? L10n.Notifications.replyUnknownMany(count: titles.count) : L10n.Notifications.replyUnknownOne
        }
        if titles.count == 1 { return L10n.Notifications.replyOne(name: known[0]) }
        let more = titles.count - min(known.count, 2)
        if more == 0 { return L10n.Notifications.replyTwo(first: known[0], second: known[1]) }
        return known.count > 1
            ? L10n.Notifications.replyTwoMore(count: more, first: known[0], second: known[1])
            : L10n.Notifications.replyOneMore(count: more, first: known[0])
    }

    /// Demo chats: remember when a wait was first seen (a time for the delay to count from) and
    /// forget it once answered. Returns whether anything changed.
    @discardableResult
    public static func stamp(_ chats: inout [Conversation], now: Date) -> Bool {
        var changed = false
        for index in chats.indices where chats[index].serverWaiting != true {
            let waiting = isUnanswered(chats[index])
            if waiting, waitingSince(chats[index]) == nil {
                chats[index].waitingStamp = ChatActions.iso(now)
                changed = true
            } else if !waiting, chats[index].waitingStamp != nil {
                chats[index].waitingStamp = nil
                changed = true
            }
        }
        return changed
    }

    /// One local notification this device should have pending (Apple; the web uses push).
    public struct Planned: Equatable, Sendable {
        public var id: String
        public var chatId: String
        public var date: Date
        public var title: String
        public var body: String
    }

    public static func manualId(_ chatId: String) -> String { "chat-reminder-\(chatId)" } // i18n-ignore
    public static func replyId(_ chatId: String) -> String { "reply-reminder-\(chatId)" } // i18n-ignore

    /// The notifications to schedule at `now`: every future manual reminder and every future
    /// reply reminder. Titles and bodies name the chat only, never a message.
    public static func plan(_ chats: [Conversation], now: Date, delayMinutes: Int?) -> [Planned] {
        var out: [Planned] = []
        for chat in chats {
            if let iso = chat.reminder, let at = ChatActions.date(iso), at > now {
                out.append(Planned(id: manualId(chat.id), chatId: chat.id, date: at, title: manualTitle(chat.title), body: manualBody))
            }
            if let due = dueDate(chat, delayMinutes: delayMinutes), due > now {
                out.append(Planned(id: replyId(chat.id), chatId: chat.id, date: due, title: title, body: text([chat.title])))
            }
        }
        return out
    }

    public enum Permission: Sendable { case notDetermined, denied, granted }

    /// Settings: the note under "Reply reminders" and whether "Allow notifications" is offered
    /// (web `reminderStatus`; the app shows notifications itself, so there is no iOS-Safari case).
    public static func status(delayMinutes: Int?, permission: Permission) -> (note: String, allow: Bool) {
        if delayMinutes == nil {
            return (L10n.Notifications.statusOff, false)
        }
        switch permission {
        case .notDetermined: return (L10n.Notifications.statusAllowAccount, true)
        case .denied: return (L10n.Notifications.statusDeniedDevice, false)
        case .granted: return (L10n.Notifications.statusSubscribed, false)
        }
    }
}
