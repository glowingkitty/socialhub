// Chat list filtering and grouping, message creation, emoji search and "recently used"
// emoji: the Foundation-only logic behind the native Chats screens.
//
// Web counterparts: frontend/src/lib/pages/ChatsPage.tsx (filter, recent/earlier split, send),
// frontend/src/lib/chat-filter.ts (who/unread, in ChatFilter.swift),
// frontend/src/lib/components/ChatListItem.tsx (preview text), frontend/src/lib/emoji.ts
// (searchEmoji, recentEmoji, rememberEmoji), frontend/src/lib/demo.ts (startChat)
import Foundation

public enum ChatList {
    /// One list of all chats, narrowed by the chat filter (who, unread only; `ChatFilter.swift`)
    /// and the search text (title or last message). Evaluated on this device only.
    /// `met`: where you met the chat's person (`ChatMet`), so searching "X-Sign" finds Dave.
    public static func filter(_ conversations: [Conversation], search: String, filter: ChatFilter = ChatFilter(),
                              person: (String) -> Person? = { _ in nil },
                              met: (Conversation) -> String? = { _ in nil }) -> [Conversation] {
        conversations.filter { chat in
            filter.matches(chat, person: person) && SearchText.matches(search, chat.title, chat.community?.title, chat.messages.last?.text, met(chat))
        }
    }

    public struct Row: Identifiable, Sendable {
        public var chat: Conversation
        public var channels: [Conversation] = []
        public var id: String { chat.community.map { "community:" + $0.id } ?? chat.id }
    }

    /// Put a community at its highest-ranked channel. Preserve the list order inside the row.
    public static func rows(_ conversations: [Conversation]) -> [Row] {
        var result: [Row] = []
        var communityIndexes: [String: Int] = [:]
        for chat in conversations {
            guard let community = chat.community else {
                result.append(Row(chat: chat))
                continue
            }
            if let index = communityIndexes[community.id] {
                result[index].channels.append(chat)
            } else {
                communityIndexes[community.id] = result.count
                result.append(Row(chat: chat, channels: [chat]))
            }
        }
        return result
    }

    /// "Chats from the last month": the last activity is more than a week ago (web
    /// `isEarlierChat`); pinned chats never. Demo fixtures mark their older chats with the day
    /// label "Monday" instead.
    public static func isEarlier(_ chat: Conversation, now: Date = Date()) -> Bool {
        if chat.pinned == true { return false }
        let last = chat.messages.last
        if last?.sentAt == nil && chat.lastActivityAt == nil { return last?.time == "Monday" }
        guard let at = ChatActions.activity(chat) else { return false }
        return now.timeIntervalSince(at) > 7 * 24 * 3600
    }

    /// "Recent chats from the past week" (pinned chats always stay up here).
    public static func recent(_ conversations: [Conversation], now: Date = Date()) -> [Conversation] {
        conversations.filter { !isEarlier($0, now: now) }
    }

    /// "Chats from the last month. Maybe a good idea to follow up?"
    public static func earlier(_ conversations: [Conversation], now: Date = Date()) -> [Conversation] {
        conversations.filter { isEarlier($0, now: now) }
    }

    /// The excerpt: the last message, a group event's line, or the empty-chat hint. A voice
    /// message shows its transcript ("🎤 0:07 · Hey, are we…"); `transcript` gives this account's
    /// saved one for voice message `index` of a message (the receiver's fallback).
    public static func preview(_ chat: Conversation, name: (String) -> String = { $0 },
                               transcript: (Message, Int) -> String? = { _, _ in nil }) -> String {
        // A shared AI summary is never the excerpt: it shows on its message.
        guard let last = MessageSummaries.lastVisible(chat.messages) else {
            if chat.previewPending == true { return L10n.Common.loading }
            return GroupChats.isGroup(chat) ? L10n.Chats.newGroupHello : L10n.Chats.startHello
        }
        let voiceIndex = lastVoiceIndex(chat)
        let preview = GroupChats.preview(last, name: name, transcript: voiceIndex.flatMap { transcript(last, $0) })
        return voiceIndex != nil && last.details?.deleted != true && !preview.hasPrefix("🎤") ? "🎤 " + preview : preview
    }

    /// The index of the voice message in the chat's last message (a voice message without text).
    public static func lastVoiceIndex(_ chat: Conversation) -> Int? {
        guard let last = MessageSummaries.lastVisible(chat.messages), last.text.isEmpty else { return nil }
        return last.media?.firstIndex(where: { $0.kind == .audio })
    }

    public static func time(_ chat: Conversation, now: Date = .now) -> String {
        MessageSummaries.lastVisible(chat.messages).map { ChatMessages.sentTime($0, now: now) } ?? (chat.previewPending == true ? "" : L10n.Chats.newBadge)
    }

    /// The last message is still loading (docs/specs/chat-list.md): a placeholder line, not the
    /// "Say hello" hint (web ChatListItem `.excerpt-pending`).
    public static func previewLoading(_ chat: Conversation) -> Bool {
        chat.messages.isEmpty && chat.previewPending == true
    }

    /// VoiceOver label of a list row, like the web button's aria-label.
    public static func accessibilityLabel(_ chat: Conversation, muted: Bool = false, met: String? = nil) -> String {
        var label = L10n.Chats.a11yOpenConversation(name: chat.title)
        if GroupChats.isGroup(chat) { label += L10n.Chats.a11yRowGroup }
        if let met { label += L10n.Chats.a11yRowMet(place: met) }
        if chat.unread > 0 { label += L10n.Chats.a11yRowUnread(count: chat.unread) }
        if ReplyReminders.isUnanswered(chat) { label += L10n.Chats.a11yRowWaiting }
        if chat.pinned == true { label += L10n.Chats.a11yRowPinned }
        if muted { label += L10n.Chats.a11yRowMuted }
        return label
    }
}

public enum ChatMessages {
    public static func senderColorSlots(_ ids: [String]) -> [String: Int] {
        var used = Set<Int>()
        var slots = [String: Int]()
        for id in Set(ids).sorted() {
            var slot = used.count
            if slot < 8 {
                slot = Int(DemoMedia.hash(id) % 8)
                while used.contains(slot) { slot = (slot + 1) % 8 }
            }
            used.insert(slot)
            slots[id] = slot
        }
        return slots
    }

    private static let webAddress = try? NSRegularExpression(
        pattern: #"(?i)(?<![\p{L}\p{N}_@/])(?:https?://|www\.)[^\s<>"`]+"#)

    /// Matches the link and punctuation rules of the web message renderer.
    public static func textParts(_ text: String) -> [(text: String, url: URL?)] {
        let matches = webAddress?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []
        var result: [(String, URL?)] = []
        var end = text.startIndex
        for match in matches {
            guard let range = Range(match.range, in: text) else { continue }
            var label = text[range].replacingOccurrences(of: #"[.,!?;:'’”]+$"#, with: "", options: .regularExpression)
            while label.last == ")" && label.filter({ $0 == ")" }).count > label.filter({ $0 == "(" }).count {
                label.removeLast()
            }
            label = label.replacingOccurrences(of: #"[\]}]+$"#, with: "", options: .regularExpression)
            let value = label.lowercased().hasPrefix("www.") ? "https://" + label : label
            guard let url = URL(string: value), let host = url.host, !host.isEmpty,
                  url.user == nil, url.password == nil else { continue }
            if range.lowerBound > end { result.append((String(text[end..<range.lowerBound]), nil)) }
            result.append((label, url))
            end = text.index(range.lowerBound, offsetBy: label.count)
        }
        if end < text.endIndex { result.append((String(text[end...]), nil)) }
        return result
    }

    public static func sentTime(_ message: Message, now: Date = .now,
                                locale: Locale = .current, timeZone: TimeZone = .current) -> String {
        guard let sent = message.sentAt else { return message.time }
        let style: SharedFormatters.Style = now.timeIntervalSince(sent) > 86_400 ? .mediumDateShortTime : .shortTime
        return SharedFormatters.string(sent, style, locale: locale, timeZone: timeZone)
    }

    public static func editLabel(_ message: Message, now: Date = .now) -> String {
        let sent = sentTime(message, now: now)
        return message.details?.edited == true || message.details?.editedAt != nil
            ? sent + " · " + L10n.Chats.edited : sent
    }

    public static func editDate(_ message: Message) -> Date? {
        message.details?.editedAt.map { Date(timeIntervalSince1970: Double($0) / 1000) }
    }

    /// Message time as the web shows it for new messages: 24-hour "HH:mm".
    public static func clock(_ date: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    /// The text that is sent for a draft plus an optional local attachment; nil when empty.
    public static func compose(draft: String, attachment: String?) -> String? {
        var parts: [String] = []
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { parts.append(text) }
        if let attachment, !attachment.isEmpty {
            parts.append(L10n.Chats.localAttachmentText(file: attachment))
        }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    public static func recipients(_ chats: [Conversation]) -> [Conversation] {
        func activity(_ chat: Conversation) -> Date {
            guard let last = chat.messages.last else { return .distantPast }
            return last.sentAt ?? ListGrouper.postDate(last.time) ?? .distantPast
        }
        return chats.filter { $0.archived != true && $0.request == nil }.sorted { activity($0) > activity($1) }
    }

    /// What chat previews show for a sticker message.
    public static func stickerText(_ sticker: MessageSticker) -> String { "Sticker: \(sticker.alt)" } // i18n-ignore: stored sticker fallback

    public static func make(text: String, sticker: MessageSticker? = nil, at date: Date = Date(),
                            id: String = UUID().uuidString) -> Message {
        Message(id: id, authorId: "me", text: text, time: clock(date), sticker: sticker, sentAt: date)
    }
}

public extension DemoState {
    /// Append one of my messages to a conversation; false when the conversation does not exist.
    @discardableResult
    mutating func sendMessage(_ message: Message, to conversationId: String) -> Bool {
        guard let index = conversations.firstIndex(where: { $0.id == conversationId }) else { return false }
        conversations[index].messages.append(message)
        return true
    }

    /// Opening a chat reads it. Returns true when something changed.
    @discardableResult
    mutating func markRead(_ conversationId: String) -> Bool {
        guard let index = conversations.firstIndex(where: { $0.id == conversationId }),
              conversations[index].unread != 0 else { return false }
        conversations[index].unread = 0
        return true
    }

    /// The one-to-one chat with a person, created (at the top) when there is none yet.
    mutating func startChat(with person: Person) -> String {
        if let chat = conversations.first(where: { $0.group == nil && $0.personIds.count == 1 && $0.personIds.first == person.id }) {
            return chat.id
        }
        let chat = Conversation(id: person.id, personIds: [person.id], title: person.name, unread: 0, messages: [])
        conversations.insert(chat, at: 0)
        return chat.id
    }
}

/// The unread boundary is frozen when the chat opens, before the device advances its read position.
public enum ChatUnread {
    public static func isIncoming(_ message: Message) -> Bool {
        message.authorId != "me" && message.system == nil && message.call == nil && message.details?.deleted != true
    }

    public static func first(in messages: [Message], count: Int, through: Int? = nil) -> String? {
        let incoming = messages.filter(isIncoming)
        if let through, let first = incoming.first(where: { ($0.details?.sequence ?? 0) > through }) {
            return first.id
        }
        return incoming.suffix(max(0, count)).first?.id
    }
}

public enum EmojiLookup {
    public static let recentLimit = 24

    /// Emoji whose name words or keywords start with every word of the query.
    public static func search(_ query: String, in categories: [EmojiCategory]) -> [EmojiItem] {
        let words = query.lowercased().split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !words.isEmpty else { return [] }
        return categories.flatMap(\.items).filter { item in
            let nameTerms = item.name.lowercased()
                .split(whereSeparator: { $0.isWhitespace || $0 == "-" }).map(String.init)
            let terms = nameTerms + item.keywords.map { $0.lowercased() }
            return words.allSatisfy { word in terms.contains { $0.hasPrefix(word) } }
        }
    }

    /// Newest first, without duplicates, at most `recentLimit`.
    public static func remember(_ char: String, in recent: [String], limit: Int = recentLimit) -> [String] {
        Array(([char] + recent.filter { $0 != char }).prefix(limit))
    }

    /// Known emoji for stored characters (unknown ones are dropped).
    public static func items(for chars: [String], in categories: [EmojiCategory]) -> [EmojiItem] {
        var byChar: [String: EmojiItem] = [:]
        for item in categories.flatMap(\.items) where byChar[item.char] == nil { byChar[item.char] = item }
        return chars.compactMap { byChar[$0] }
    }
}

/// Where you met someone, shown in Chats to help remember who they are (Marco, 30 Nov 2026;
/// docs/specs/chat-where-met.md; web `frontend/src/lib/chat-met.ts`): the list's muted
/// "· X-Sign" after the name in the chat list, and in Chats search.
/// Your own private note, read on this device only from the private record linked to their profile
/// (or the demo person's meeting place); never sent, never shown to them. One-to-one chats only.
public enum ChatMet {
    /// The venue's name, else its city; nothing when neither is saved.
    public static func label(_ place: MeetingPlace?) -> String? {
        let name = place?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !name.isEmpty { return name }
        let city = place?.city?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return city.isEmpty ? nil : city
    }

    private static func meetingPlace(_ chat: Conversation, people: [Person], contacts: [SavedContact]) -> MeetingPlace? {
        guard !GroupChats.isGroup(chat), chat.personIds.count == 1, let id = chat.personIds.first else { return nil }
        if let place = PrivateMessengers.record(for: id, in: contacts)?.meetingPlace { return place }
        guard let person = people.first(where: { $0.id == id }), person.connected, person.dummy != true else { return nil }
        return person.meetingPlace
    }

    public static func place(_ chat: Conversation, people: [Person], contacts: [SavedContact]) -> String? {
        label(meetingPlace(chat, people: people, contacts: contacts))
    }

    public static func historyLine(_ chat: Conversation, people: [Person], contacts: [SavedContact]) -> String? {
        let place = meetingPlace(chat, people: people, contacts: contacts)
        guard let name = label(place) else { return nil }
        let date = (place?.date).flatMap { $0.count > 10 ? MeetingDate.detail($0) : nil }
        return L10n.Chats.youMetAt(place: name) + (date.map { " · \($0)" } ?? "")
    }

}
