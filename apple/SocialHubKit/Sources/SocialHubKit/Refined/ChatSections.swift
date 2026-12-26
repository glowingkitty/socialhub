// The refined chat list: pinned chats, "Your turn" (someone waits for your reply), this week, earlier.
// And its times: the clock today, then the day, then a short date.
// Web counterparts: frontend/src/lib/pages/ChatsPage.tsx (pinned, yourTurn, recent, earlier),
// frontend/src/lib/message-presentation.ts (chatRowTime, messageDay, messageClock)
import Foundation

public struct ChatSections: Sendable {
    public var pinned: [ChatList.Row] = []
    public var yourTurn: [ChatList.Row] = []
    public var recent: [ChatList.Row] = []
    public var earlier: [ChatList.Row] = []

    /// The archive has no sections of its own on top.
    public init(_ rows: [ChatList.Row], archived: Bool = false, now: Date = Date()) {
        for row in rows {
            let chat = row.chat
            if !archived && chat.pinned == true {
                pinned.append(row)
            } else if ChatList.isEarlier(chat, now: now) {
                earlier.append(row)
            } else if !archived && chat.community == nil && !GroupChats.isGroup(chat) && ReplyReminders.isUnanswered(chat) {
                yourTurn.append(row)
            } else {
                recent.append(row)
            }
        }
    }
}

public enum ChatDays {
    /// Whole days between the two, by the calendar.
    private static func daysAgo(_ date: Date, now: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
    }

    /// The day above a run of messages: "Today", "Yesterday", "Wednesday", "14 June 2025".
    public static func day(_ sent: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let days = daysAgo(sent, now: now, calendar: calendar)
        switch days {
        case 0, 1: return relative(days, calendar: calendar)
        case 2...6: return L10nFormat.date(sent, template: "EEEE", timeZone: calendar.timeZone)
        default: return L10nFormat.date(sent, template: "dMMMMy", timeZone: calendar.timeZone)
        }
    }

    /// A chat row's time.
    public static func rowTime(_ sent: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let days = daysAgo(sent, now: now, calendar: calendar)
        if days == 0 { return SharedFormatters.string(sent, .shortTime, locale: L10n.locale, timeZone: calendar.timeZone) }
        if (1...6).contains(days) { return day(sent, now: now, calendar: calendar) }
        return sent.formatted(Date.FormatStyle(date: .numeric, time: .omitted, locale: L10n.locale, calendar: calendar, timeZone: calendar.timeZone))
    }

    /// The last message's time in the list; a demo message without a date keeps its own words.
    public static func rowTime(_ chat: Conversation, now: Date = Date()) -> String {
        guard let last = MessageSummaries.lastVisible(chat.messages) else { return ChatList.time(chat, now: now) }
        return last.sentAt.map { rowTime($0, now: now) } ?? last.time
    }

    /// "Today" and "Yesterday" in the system's own words.
    /// The day above a run of messages. A demo message without a date has only words for it ("Yesterday").
    private static func sent(_ entry: ChatEntry) -> (date: Date?, words: String?) {
        switch entry {
        case .message(let message):
            let words = message.time
            return (message.sentAt, words.isEmpty || words.contains(where: \.isNumber) ? nil : words)
        case .call(let card):
            return ((card.started ?? card.ended ?? card.transcript)?.sentAt, nil)
        }
    }

    /// The entries that start a new day, with its name.
    public static func headings(_ entries: [ChatEntry], now: Date = Date(), calendar: Calendar = .current) -> [String: String] {
        var result: [String: String] = [:]
        var previous: String?
        // A name is formatted once per day, not once per message: this runs with every drawing of the log.
        var names: [Date: String] = [:]
        for entry in entries {
            let (date, words) = sent(entry)
            var name = words
            if let date {
                let start = calendar.startOfDay(for: date)
                name = names[start] ?? day(date, now: now, calendar: calendar)
                names[start] = name
            }
            if let name, name != previous { result[entry.id] = name }
            previous = name
        }
        return result
    }

    /// The clock alone: the day stands above.
    public static func clock(_ message: Message, timeZone: TimeZone = .current) -> String {
        if let sent = message.sentAt { return SharedFormatters.string(sent, .shortTime, locale: L10n.locale, timeZone: timeZone) }
        return message.time.contains(where: \.isNumber) ? message.time : ""
    }

    public static func editClock(_ message: Message) -> String {
        let edited = message.details?.edited == true || message.details?.editedAt != nil
        return [clock(message), edited ? L10n.Chats.edited : ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private static func relative(_ days: Int, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = L10n.locale
        formatter.timeZone = calendar.timeZone
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        formatter.doesRelativeDateFormatting = true
        let date = calendar.date(byAdding: .day, value: -days, to: Date()) ?? Date()
        let word = formatter.string(from: date)
        return word.prefix(1).uppercased(with: L10n.locale) + word.dropFirst()
    }
}
