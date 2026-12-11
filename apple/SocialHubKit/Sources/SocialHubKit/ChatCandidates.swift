// The people in the "+" new-chat chooser ("Say hello to someone"), in order. One rule for iOS,
// iPadOS, macOS, the Watch and the web (same test vectors on both sides).
//
// - Only real people you're connected with: signed in (`live`), live accounts (`acct:` ids) with
//   `connected`; never demo filler (`DemoFiller.isDemoFiller`). The pure demo keeps its connected
//   sample people so it still works.
// - People you haven't chatted with yet, or not for a while (no direct-chat message in the last
//   14 days), come first, the newest connection first (`connectedAt`, else the meeting date;
//   undated after dated, then by name).
// - People you chat with regularly (a 1:1 message within 14 days; a demo message without
//   `sentAt` counts as recent) go last, the least recently chatted first.
// - The search matches name or username.
//
// Web counterpart: frontend/src/lib/chat-candidates.ts (tests/unit/chat-candidates.spec.ts)
import Foundation

public enum ChatCandidates {
    public static let recentChatDays = 14
    static let livePrefix = "acct:"

    /// An ISO instant or a plain `YYYY-MM-DD` date (UTC midnight); nil when unreadable.
    public static func parseDate(_ value: String?) -> Date? {
        guard let value, !value.isEmpty else { return nil }
        if value.count == 10, value.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil {
            return SharedFormatters.parseISO("\(value)T00:00:00Z") // i18n-ignore: date parsing
        }
        return SharedFormatters.parseISO(value)
    }

    /// When you connected: the core's `connected_at`, else (demo) the meeting date.
    public static func connectionTime(_ person: Person) -> Date? {
        parseDate(person.connectedAt) ?? parseDate(person.meetingPlace?.date)
    }

    /// The latest message in your 1:1 chat with them (a message without `sentAt` counts as `now`).
    public static func lastDirectChat(_ personId: String, chats: [Conversation], now: Date) -> Date? {
        var last: Date?
        for chat in chats where chat.group == nil && chat.personIds == [personId] {
            for message in chat.messages where message.system == nil {
                let at = message.sentAt ?? now
                if last == nil || at > last! { last = at }
            }
        }
        return last
    }

    private static func byName(_ a: Person, _ b: Person) -> Bool {
        switch a.name.localizedCaseInsensitiveCompare(b.name) {
        case .orderedAscending: return true
        case .orderedDescending: return false
        case .orderedSame: return a.id < b.id
        }
    }

    public static func order(_ people: [Person], chats: [Conversation], search: String, live: Bool,
                             now: Date) -> [Person] {
        let needle = search.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let shown = people.filter { person in
            person.id != "me" && person.connected && !DemoFiller.isDemoFiller(person)
                && (!live || person.id.hasPrefix(livePrefix))
                && (needle.isEmpty || "\(person.name) \(person.handle)".lowercased().contains(needle)) // i18n-ignore: search text
        }
        var fresh: [(person: Person, connected: Date?)] = []
        var regular: [(person: Person, chatted: Date)] = []
        let window = TimeInterval(recentChatDays * 86_400)
        for person in shown {
            if let chatted = lastDirectChat(person.id, chats: chats, now: now),
               now.timeIntervalSince(chatted) < window {
                regular.append((person, chatted))
            } else {
                fresh.append((person, connectionTime(person)))
            }
        }
        fresh.sort { a, b in
            switch (a.connected, b.connected) {
            case let (x?, y?): return x != y ? x > y : byName(a.person, b.person)
            case (.some, nil): return true
            case (nil, .some): return false
            case (nil, nil): return byName(a.person, b.person)
            }
        }
        regular.sort { a, b in a.chatted != b.chatted ? a.chatted < b.chatted : byName(a.person, b.person) }
        return fresh.map(\.person) + regular.map(\.person)
    }
}
