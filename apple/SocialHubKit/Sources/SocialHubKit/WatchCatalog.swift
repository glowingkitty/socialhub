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

    public init?(message: LiveMessage) {
        guard message.details?.expiry == nil else { return nil }
        let text = message.call.map { CallText.line($0) } ?? message.displayText
        guard !text.isEmpty else { return nil }
        id = message.id
        self.text = text
        time = ListGrouper.postDate(message.createdAt).map { ChatMessages.clock($0) } ?? ""
        outgoing = message.call?.outgoing ?? (message.authorId == "me")
    }
}

public enum WatchCommand: Codable, Sendable {
    case pair(String)
    case callOnPhone(String)
}
