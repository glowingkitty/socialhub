// Disappearing messages for whole chats (owner, 6 Dec 2026; docs/specs/disappearing-messages.md),
// like Signal and WhatsApp: a timer per chat, set in chat info or from the line at the top of the
// chat. It applies to messages sent after the change, counted from when they were sent; when the
// time is up a message vanishes on every device. Accounts: the shared core keeps the setting
// end-to-end encrypted (`chat_disappearing`, `set_chat_disappearing`) and the server copy expires
// with the message; the demo keeps it in the chat fixture (`Conversation.disappearing`).
//
// Web counterparts: frontend/src/lib/disappearing.ts, frontend/src/lib/group-chats.ts (`timer`)
import Foundation

public enum DisappearingTimer {
    public struct Option: Hashable, Identifiable, Sendable {
        public let seconds: Int
        public let label: String
        public let short: String
        public var id: Int { seconds }
    }

    /// Off, 30 seconds … 4 weeks (web `DISAPPEARING_OPTIONS`, same order and wording).
    public static let options: [Option] = [
        Option(seconds: 0, label: "Off", short: "Off"),
        Option(seconds: 30, label: "30 seconds", short: "30 s"),
        Option(seconds: 300, label: "5 minutes", short: "5 min"),
        Option(seconds: 3600, label: "1 hour", short: "1 h"),
        Option(seconds: 28800, label: "8 hours", short: "8 h"),
        Option(seconds: 86400, label: "1 day", short: "1 day"),
        Option(seconds: 604800, label: "1 week", short: "1 week"),
        Option(seconds: 2419200, label: "4 weeks", short: "4 weeks"),
    ]

    public static func isOption(_ seconds: Int) -> Bool { options.contains { $0.seconds == seconds } }

    /// "Off", "30 seconds", "1 hour" …
    public static func label(_ seconds: Int?) -> String {
        let value = seconds ?? 0
        return options.first { $0.seconds == value }?.label ?? "\(value) seconds"
    }

    /// The line at the top of the chat history.
    public static func topLine(_ seconds: Int?) -> String {
        (seconds ?? 0) != 0 ? "Messages disappear \(label(seconds)) after they’re sent." : "Disappearing messages are off."
    }

    public static let title = "Disappearing messages"
    public static let note = "New messages in this chat disappear for everyone this long after they’re sent. Messages sent before a change keep their timer."
    public static let adminsOnly = "Only admins can change this."
    public static let tapToChange = "Tap to change."
    public static let changeFailed = "Couldn’t change disappearing messages. Try again."

    /// The system line of a change: "Marco set disappearing messages to 1 hour".
    public static func systemText(who: String, seconds: Int?) -> String {
        (seconds ?? 0) != 0 ? "\(who) set disappearing messages to \(label(seconds))" : "\(who) turned off disappearing messages"
    }

    /// Who may change it: both people in a one-to-one chat; admins in a group. Accounts: the core says.
    public static func canChange(_ chat: Conversation) -> Bool {
        if let known = chat.disappearingCanChange { return known }
        return chat.group.map { $0.admins.contains("me") } ?? true
    }

    /// "Disappears in 59 min" (the timer glyph's label).
    public static func disappearsIn(expiresAt: Date, now: Date = Date()) -> String {
        let left = max(0, expiresAt.timeIntervalSince(now))
        if left < 60 { return "Disappears in \(max(1, Int(left.rounded(.up)))) s" }
        if left < 3600 { return "Disappears in \(Int((left / 60).rounded(.up))) min" }
        if left < 86400 { return "Disappears in \(Int((left / 3600).rounded(.up))) h" }
        let days = Int((left / 86400).rounded(.up))
        return "Disappears in \(days) \(days == 1 ? "day" : "days")"
    }

    /// Messages that vanish with the timer (not system lines).
    static func timed(_ message: Message) -> Bool { message.system == nil }

    /// The demo: a message sent while the timer is on vanishes that long after it was sent.
    public static func stampDemoMessage(_ message: inout Message, seconds: Int?, now: Date = Date()) {
        guard let seconds, seconds > 0, message.expiresAt == nil, timed(message) else { return }
        message.expiresAt = (message.sentAt ?? now).addingTimeInterval(TimeInterval(seconds))
    }

    /// The demo: stamp every message after the newest timer change (yours, theirs, media) that
    /// has no expiry yet. True when something changed (web `stampDemoChat`).
    @discardableResult
    public static func stampDemoChat(_ chat: inout Conversation, now: Date = Date()) -> Bool {
        guard let seconds = chat.disappearing, seconds > 0 else { return false }
        let from = chat.messages.lastIndex { $0.system?.type == .timer } ?? -1
        var changed = false
        for index in chat.messages.indices where index > from {
            let message = chat.messages[index]
            if message.expiresAt != nil || message.upload != nil || !timed(message) { continue }
            stampDemoMessage(&chat.messages[index], seconds: seconds, now: now)
            changed = true
        }
        return changed
    }

    /// Remove messages whose time is up; true when something went (web `pruneExpired`).
    @discardableResult
    public static func pruneExpired(_ chat: inout Conversation, now: Date = Date()) -> Bool {
        let kept = chat.messages.filter { $0.expiresAt.map { $0 > now } ?? true }
        guard kept.count != chat.messages.count else { return false }
        chat.messages = kept
        return true
    }

    /// When the next message in these chats vanishes, if any.
    public static func nextExpiry(_ chats: [Conversation]) -> Date? {
        chats.flatMap(\.messages).compactMap(\.expiresAt).min()
    }

    /// The core's history field `expires_at` (RFC 3339, with or without fractions).
    public static func parseExpiry(_ raw: String?) -> Date? {
        guard let raw, !raw.isEmpty else { return nil }
        let plain = ISO8601DateFormatter()
        if let date = plain.date(from: raw) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: raw)
    }
}

public extension DemoState {
    /// The demo: change a chat's setting, with the system line every member sees. Messages
    /// already sent keep their timer; new ones are stamped when sent (web `setDemoDisappearing`).
    mutating func setDemoDisappearing(_ id: String, seconds: Int, at date: Date = Date()) throws {
        guard DisappearingTimer.isOption(seconds) else { throw CoreError("400: invalid_disappearing_timer") }
        guard let index = conversations.firstIndex(where: { $0.id == id }) else { throw CoreError("404: chat_not_found") }
        guard DisappearingTimer.canChange(conversations[index]) else { throw CoreError("403: admin_required") }
        guard (conversations[index].disappearing ?? 0) != seconds else { return }
        conversations[index].disappearing = seconds == 0 ? nil : seconds
        conversations[index].messages.append(Message(id: UUID().uuidString, authorId: "me", text: "", time: ChatMessages.clock(date),
                                                     sentAt: date, system: GroupEvent(type: .timer, seconds: seconds)))
    }

    /// The demo's 1-second tick: stamp messages after the newest timer change (demo chats only)
    /// and drop every message whose time is up. True when something changed.
    @discardableResult
    mutating func tickDisappearing(stamp: Bool, now: Date = Date()) -> Bool {
        var changed = false
        for index in conversations.indices {
            if stamp { changed = DisappearingTimer.stampDemoChat(&conversations[index], now: now) || changed }
            changed = DisappearingTimer.pruneExpired(&conversations[index], now: now) || changed
        }
        return changed
    }
}
