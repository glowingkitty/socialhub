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
        public var id: Int { seconds }

        public var label: String {
            switch seconds {
            case 0: L10n.Common.off
            case 30: L10n.Chats.disappear30s
            case 300: L10n.Chats.disappear5m
            case 3600: L10n.Chats.disappear1h
            case 28800: L10n.Chats.disappear8h
            case 86400: L10n.Chats.disappear1d
            case 604800: L10n.Chats.disappear1w
            case 2419200: L10n.Chats.disappear4w
            default: L10n.Chats.disappearSeconds(count: seconds)
            }
        }

        public var short: String {
            switch seconds {
            case 0: L10n.Common.off
            case 30: L10n.Chats.disappear30sShort
            case 300: L10n.Chats.disappear5mShort
            case 3600: L10n.Chats.disappear1hShort
            case 28800: L10n.Chats.disappear8hShort
            case 86400: L10n.Chats.disappear1dShort
            case 604800: L10n.Chats.disappear1wShort
            case 2419200: L10n.Chats.disappear4wShort
            default: L10n.Chats.disappearSeconds(count: seconds)
            }
        }
    }

    /// Off, 30 seconds … 4 weeks (web `DISAPPEARING_OPTIONS`, same order and wording).
    public static let options: [Option] = [0, 30, 300, 3600, 28800, 86400, 604800, 2419200].map { Option(seconds: $0) }

    public static func isOption(_ seconds: Int) -> Bool { options.contains { $0.seconds == seconds } }

    /// "Off", "30 seconds", "1 hour" …
    public static func label(_ seconds: Int?) -> String {
        let value = seconds ?? 0
        return Option(seconds: value).label
    }

    /// The line at the top of the chat history.
    public static func topLine(_ seconds: Int?) -> String {
        (seconds ?? 0) != 0 ? L10n.Chats.disappearTopOn(duration: label(seconds)) : L10n.Chats.disappearTopOff
    }

    public static var title: String { L10n.Chats.disappearingTitle }
    public static var note: String { L10n.Chats.disappearNote }
    public static var adminsOnly: String { L10n.Chats.disappearAdminsOnly }
    public static var tapToChange: String { L10n.Chats.disappearingTapToChange }
    public static var changeFailed: String { L10n.Chats.disappearingError }

    /// The system line of a change: "Marco set disappearing messages to 1 hour"; `who` nil = you.
    public static func systemText(who: String?, seconds: Int?) -> String {
        let on = (seconds ?? 0) != 0
        guard let who else { return on ? L10n.Chats.sysTimerSetYou(duration: label(seconds)) : L10n.Chats.sysTimerOffYou }
        return on ? L10n.Chats.sysTimerSet(name: who, duration: label(seconds)) : L10n.Chats.sysTimerOff(name: who)
    }

    /// Who may change it: both people in a one-to-one chat; admins in a group. Accounts: the core says.
    public static func canChange(_ chat: Conversation) -> Bool {
        if let known = chat.disappearingCanChange { return known }
        return chat.group.map { $0.admins.contains("me") } ?? true
    }

    /// "Disappears in 59 min" (the timer glyph's label).
    public static func disappearsIn(expiresAt: Date, now: Date = Date()) -> String {
        let left = max(0, expiresAt.timeIntervalSince(now))
        func count(_ unit: Double) -> Int { max(1, Int((left / unit).rounded(.up))) }
        if left < 60 { return L10n.Chats.disappearsInSeconds(count: count(1)) }
        if left < 3600 { return L10n.Chats.disappearsInMinutes(count: count(60)) }
        if left < 86400 { return L10n.Chats.disappearsInHours(count: count(3600)) }
        return L10n.Chats.disappearsInDays(count: count(86400))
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
