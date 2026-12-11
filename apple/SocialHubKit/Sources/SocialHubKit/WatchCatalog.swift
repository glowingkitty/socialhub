// The watch's encrypted offline presentation records.
import Foundation

public enum WatchSection: String, Codable, Hashable, Sendable, CaseIterable, Identifiable {
    case people, posts, events, spaces, chats
    public var id: String { rawValue }
    /// The section's name in the UI language (the same words as the app's tabs).
    public var title: String {
        switch self {
        case .people: L10n.Common.people
        case .posts: L10n.Common.posts
        case .events: L10n.Common.events
        case .spaces: L10n.Common.spaces
        case .chats: L10n.Common.chats
        }
    }
    public var symbol: String {
        switch self {
        case .people: "person.2.fill"
        case .posts: "globe"
        case .events: "calendar"
        case .spaces: "mappin"
        case .chats: "bubble.left.and.bubble.right.fill"
        }
    }
}

public struct WatchCard: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var title: String
    public var detail: String
    public var body: String
    public var point: GeoPoint?
    public var canCall: Bool
    public var listingSource: ListingSource?

    public var mediaIndex: Int? = nil
    public var cover: String? = nil

    public init(id: String, title: String, detail: String = "", body: String = "", point: GeoPoint? = nil, canCall: Bool = false, listingSource: ListingSource? = nil) {
        self.id = id
        self.title = title
        self.detail = detail
        self.body = body
        self.point = point
        self.canCall = canCall
        self.listingSource = listingSource
    }
}

public struct WatchChatMessage: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var text: String
    public var time: String
    public var outgoing: Bool
    /// "me" or "acct:<core id>", as on the phone and the watch alike (older phones leave it out).
    public var authorId: String? = nil
    public var sentAt: Date? = nil

    public init(id: String, text: String, time: String, outgoing: Bool, authorId: String? = nil, sentAt: Date? = nil) {
        self.id = id; self.text = text; self.time = time; self.outgoing = outgoing; self.authorId = authorId; self.sentAt = sentAt
    }

    public init?(message: LiveMessage) {
        guard message.details?.expiry == nil else { return nil }
        let text = message.call.map { CallText.line($0) } ?? message.displayText
        guard !text.isEmpty else { return nil }
        id = message.id
        self.text = text
        time = ListGrouper.postDate(message.createdAt).map { ChatMessages.clock($0) } ?? ""
        outgoing = message.call?.outgoing ?? (message.authorId == "me")
        authorId = message.authorId
        sentAt = message.sentDate
    }
}

/// Device-owned history on the watch (docs/specs/chat-history.md "New device"): the watch reads a
/// chat's earlier messages from the iPhone over WatchConnectivity, not from the server, which in
/// relay-only mode only queues packets for the devices that existed when they were sent.
public enum WatchPhoneHistory {
    /// The newest messages the phone sends for one chat.
    public static let limit = 200

    /// What the phone answers for a chat (no disappearing messages, no media or keys): nothing
    /// unless the watch is signed in to the phone's own account.
    public static func messages(_ chat: LiveChat?, phoneAccount: String?, watchAccount: String) -> [WatchChatMessage] {
        guard let chat, let phoneAccount, phoneAccount == watchAccount else { return [] }
        return Array(chat.messages.compactMap(WatchChatMessage.init(message:)).suffix(limit))
    }

    /// The watch's own messages plus the phone's it doesn't have, in time order; the watch's
    /// copies win, and messages still sending (no time yet) stay last.
    public static func merge(_ local: [Message], phone: [WatchChatMessage]) -> [Message] {
        let known = Set(local.map(\.id))
        let added = phone.filter { !known.contains($0.id) }.map {
            Message(id: $0.id, authorId: $0.authorId ?? ($0.outgoing ? "me" : ""), text: $0.text, time: $0.time, sentAt: $0.sentAt)
        }
        guard !added.isEmpty else { return local }
        return (local + added).enumerated()
            .sorted { ($0.element.sentAt ?? .distantFuture, $0.offset) < ($1.element.sentAt ?? .distantFuture, $1.offset) }
            .map(\.element)
    }
}

public enum WatchCommand: Codable, Sendable {
    case pair(String)
    case callOnPhone(String)
    /// A chat's messages from the phone's history (`WatchPhoneHistory`), for the watch's
    /// account; answered as JSON.
    case history(String, account: String)
}
