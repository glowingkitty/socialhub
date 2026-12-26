// The Chats filter: who (all, close friends, people you've met, groups), unread only and
// unanswered (waiting for your reply, `ReplyReminders`). One
// list of all chats by default; no profile sections.
//
// The choice lives in memory only (`AppModel.chatFilter`): it stays while you move around the
// app and resets to All on every launch, so a filter you forgot about never hides chats the next
// time you open it. Close-friend status is read from your own data on this device; nothing about
// it is sent anywhere.
//
// Web counterparts: frontend/src/lib/chat-filter.ts (CHAT_WHO, chatMatches, activeChatFilters,
// chatFilterLabel; tests: frontend/tests/flows/chats-filter.spec.ts)
import Foundation

public struct ChatFilter: Equatable, Sendable {
    /// Whose chats to show (web `ChatWho`).
    public enum Who: String, Sendable, CaseIterable {
        case all, close, met, groups

        /// Web `CHAT_WHO` labels, in the same order as `allCases`.
        public var label: String {
            switch self {
            case .all: L10n.Chats.filterAll
            case .close: L10n.Chats.filterClose
            case .met: L10n.Chats.filterMet
            case .groups: L10n.Chats.filterGroups
            }
        }
    }

    public var who: Who
    public var unread: Bool
    public var unanswered: Bool

    public init(who: Who = .all, unread: Bool = false, unanswered: Bool = false) {
        self.who = who
        self.unread = unread
        self.unanswered = unanswered
    }

    /// Close friends: everyone in the chat is one. People you've met: everyone is met or a close
    /// friend (demo filler never counts, `CircleOrder.relation`). Groups: group chats.
    public static func matches(_ chat: Conversation, who: Who, person: (String) -> Person?) -> Bool {
        switch who {
        case .all: return true
        // A group may have just one other member; one-to-one chats never carry `group`.
        case .groups: return GroupChats.isGroup(chat)
        case .close, .met:
            let relations = chat.personIds.map { CircleOrder.relation(person($0)) }
            guard !relations.isEmpty else { return false }
            return who == .close ? relations.allSatisfy { $0 == .close } : relations.allSatisfy { $0 != .other }
        }
    }

    /// Who and unread together (the search text is applied separately by `ChatList.filter`).
    public func matches(_ chat: Conversation, person: (String) -> Person?) -> Bool {
        Self.matches(chat, who: who, person: person) && (!unread || chat.unread > 0)
            && (!unanswered || ReplyReminders.isUnanswered(chat))
    }

    /// How many filters are on (the number on the filter button): who ≠ All, unread, unanswered.
    public var activeCount: Int { (who != .all ? 1 : 0) + (unread ? 1 : 0) + (unanswered ? 1 : 0) }

    public var isActive: Bool { activeCount > 0 }

    /// "Close friends · Unread", for the "Filtered: … · Clear" hint; empty when nothing is on.
    public var label: String {
        [who != .all ? who.label : "", unread ? L10n.Chats.filterUnread : "", unanswered ? L10n.Chats.filterUnanswered : ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// Back to All (the hint's Clear and the panel's Reset filters).
    public mutating func clear() { self = ChatFilter() }
}
