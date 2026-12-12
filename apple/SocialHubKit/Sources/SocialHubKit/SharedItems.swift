// Posts, events, spaces and projects shared into a chat (docs/specs/chat-shared-items.md).
//
// Sharing sends the item's link as the message text and a reference with a minimal snapshot
// inside the encrypted message (`shared`). The card is built on the reader's device: accounts ask
// the core (`shared_post`), which opens the post only with the reader's audience key; the demo
// looks the post up with the feed's audience rule. Met and close-friends posts carry no content.
//
// Web counterpart: frontend/src/lib/shared-items.ts; core: crates/socialhub-client-core/src/shared_items.rs.
import Foundation

/// The reference a chat message carries: a post (with the sender's snapshot) or an event, space
/// or project (its name, date and area as the sender saw them).
public struct SharedItem: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Hashable, Sendable { case post, event, space, project }
    public enum MediaKind: String, Codable, Hashable, Sendable { case image, video }

    public var kind: Kind
    public var id: String
    // Posts
    /// "public" | "met" | "close".
    public var audience: String?
    public var author: String?
    public var authorId: String?
    public var createdAt: String?
    /// Public posts only: an excerpt (at most `SharedItems.maxExcerpt` characters).
    public var text: String?
    public var location: String?
    public var mediaCount: Int?
    public var mediaKind: MediaKind?
    public var ai: Bool?
    // Events, spaces, projects
    public var name: String?
    public var startsAt: String?
    public var area: String?

    public init(kind: Kind, id: String, audience: String? = nil, author: String? = nil, authorId: String? = nil,
                createdAt: String? = nil, text: String? = nil, location: String? = nil, mediaCount: Int? = nil,
                mediaKind: MediaKind? = nil, ai: Bool? = nil, name: String? = nil, startsAt: String? = nil, area: String? = nil) {
        self.kind = kind; self.id = id; self.audience = audience; self.author = author; self.authorId = authorId
        self.createdAt = createdAt; self.text = text; self.location = location; self.mediaCount = mediaCount
        self.mediaKind = mediaKind; self.ai = ai; self.name = name; self.startsAt = startsAt; self.area = area
    }

    /// A core history row's `shared` (snake_case, already cleaned by the core); anything
    /// malformed is dropped, and met or close-friends posts keep no content (web `sharedFromWire`).
    public init?(wire: JSONValue) {
        guard let kind = wire["kind"].text.flatMap(Kind.init(rawValue:)),
              let id = wire["id"].text, SharedItems.validId(id) else { return nil }
        self.init(kind: kind, id: id)
        if kind == .post {
            guard let audience = wire["audience"].text, SharedItems.audiences.contains(audience) else { return nil }
            self.audience = audience
            author = wire["author"].text
            authorId = wire["author_id"].text
            createdAt = wire["created_at"].text
            guard audience == "public" else { return }
            text = wire["text"].text.map { String($0.prefix(SharedItems.maxExcerpt * 2)) }
            location = wire["location"].text
            let count = min(SharedItems.maxMedia, max(0, wire["media_count"].int ?? 0))
            if count > 0 {
                mediaCount = count
                mediaKind = wire["media_kind"].text == MediaKind.video.rawValue ? .video : .image
            }
            if wire["ai"].bool == true { ai = true }
        } else {
            name = wire["name"].text
            if kind != .space { startsAt = wire["starts_at"].text }
            area = wire["area"].text
        }
    }

    /// The wire form inside the encrypted body (the core cleans it again on both ends).
    public var wire: JSONValue {
        var value: [String: JSONValue] = ["kind": .string(kind.rawValue), "id": .string(id)]
        func put(_ key: String, _ text: String?) { if let text, !text.isEmpty { value[key] = .string(text) } }
        if kind == .post {
            put("audience", audience); put("author", author); put("author_id", authorId); put("created_at", createdAt)
            if audience == "public" {
                put("text", text); put("location", location)
                if let mediaCount, mediaCount > 0 {
                    value["media_count"] = .number(Double(mediaCount))
                    value["media_kind"] = .string((mediaKind ?? .image).rawValue)
                }
                if ai == true { value["ai"] = .bool(true) }
            }
        } else {
            put("name", name); if kind != .space { put("starts_at", startsAt) }; put("area", area)
        }
        return .object(value)
    }

    /// Whether the reference came with a snapshot (a bare link doesn't; web `hasSnapshot`).
    public var hasSnapshot: Bool {
        kind == .post ? (author?.isEmpty == false || createdAt?.isEmpty == false) : name?.isEmpty == false
    }

    public var isPost: Bool { kind == .post }

    /// An event, space or project as the mention card shows it (nil for posts and nameless links).
    public var mention: ChatMention? {
        guard let mentionKind = ChatMention.Kind(rawValue: kind.rawValue), let name, !name.isEmpty else { return nil }
        return ChatMention(kind: mentionKind, id: id, name: name, startsAt: startsAt, area: area)
    }
}

/// The card state of a shared post, as this reader may see it now.
public enum SharedPostState: Hashable, Sendable {
    case loading
    case available(Post)
    /// The author deleted it.
    case deleted
    /// Not shared with this reader (or hidden, held, missing).
    case unavailable
    /// The post couldn't be asked for (offline): the card keeps the snapshot.
    case offline

    public var post: Post? { if case .available(let post) = self { return post }; return nil }
}

/// What a post card shows: the current post when it loaded, else the sender's snapshot (web
/// SharedPostCard `View`).
public struct SharedPostCardContent: Hashable, Sendable {
    public var author: String
    public var authorId: String?
    public var avatar: String?
    public var created: Date?
    public var location: String?
    public var text: String
    public var audience: String
    public var mediaCount: Int
    public var video: Bool
    public var ai: Bool

    public init(snapshot item: SharedItem) {
        author = item.author ?? ""
        authorId = item.authorId
        avatar = nil
        created = ChatMentions.date(item.createdAt)
        location = item.location
        text = item.text ?? ""
        audience = item.audience ?? "public"
        mediaCount = item.mediaCount ?? 0
        video = item.mediaKind == .video
        ai = item.ai == true
    }

    public init(post: Post, authorName: String, avatar: String?) {
        author = authorName
        authorId = post.authorId
        self.avatar = avatar
        created = post.createdAt
        location = post.location.map(PostLocations.text)
        text = post.text
        audience = post.audience
        mediaCount = SharedItems.mediaCount(post)
        video = SharedItems.firstIsVideo(post)
        ai = PostAI.hasAi(post)
    }

    /// "+N" on the thumbnail: the media after the first.
    public var extraMedia: Int { max(0, mediaCount - 1) }
}

public enum SharedItems {
    public static let maxExcerpt = 280
    public static let maxMedia = 50
    static let audiences: Set<String> = ["public", "met", "close"]

    /// `A–Z a–z 0–9 : _ . -`, at most 128 characters (core `valid_id`).
    public static func validId(_ id: String) -> Bool {
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789:_.-")
        return !id.isEmpty && id.count <= 128 && id.allSatisfy(allowed.contains)
    }

    static func mediaCount(_ post: Post) -> Int {
        if let attachments = post.attachments, !attachments.isEmpty { return attachments.count }
        if let count = post.mediaCount, count > 0 { return count }
        return post.image != nil || post.video != nil ? 1 : 0
    }

    static func firstIsVideo(_ post: Post) -> Bool {
        if let first = post.attachments?.first { return first.isVideo }
        return post.video != nil
    }


    /// The reference a share sends for a post: met and close-friends posts carry no content
    /// (author and audience only; web `postSnapshot`).
    public static func postSnapshot(_ post: Post, author: String?) -> SharedItem {
        let audience = audiences.contains(post.audience) ? post.audience : "met"
        var item = SharedItem(kind: .post, id: post.id, audience: audience,
                              author: author.flatMap { $0.isEmpty ? nil : $0 },
                              authorId: validId(post.authorId) ? post.authorId : nil,
                              createdAt: post.createdAt.map { ISO8601DateFormatter().string(from: $0) })
        guard audience == "public" else { return item }
        let text = post.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { item.text = String(text.prefix(maxExcerpt)) }
        item.location = post.location.map(PostLocations.text)
        let count = min(maxMedia, mediaCount(post))
        if count > 0 {
            item.mediaCount = count
            item.mediaKind = firstIsVideo(post) ? .video : .image
        }
        if PostAI.hasAi(post) { item.ai = true }
        return item
    }

    /// The reference a share sends for an event, space or project (web `gatheringSnapshot`).
    public static func gatheringSnapshot(_ mention: ChatMention) -> SharedItem {
        let kind: SharedItem.Kind = switch mention.kind {
        case .event: .event
        case .space: .space
        case .project: .project
        }
        return SharedItem(kind: kind, id: mention.id, name: mention.name,
                          startsAt: mention.kind == .space ? nil : mention.startsAt, area: mention.area)
    }

    /// An event, space or project known only by its link (no name yet).
    public static func gatheringReference(kind: String, id: String) -> SharedItem? {
        guard let kind = SharedItem.Kind(rawValue: kind), kind != .post, validId(id) else { return nil }
        return SharedItem(kind: kind, id: id)
    }

    private static func recognizes(_ url: URL) -> Bool {
        guard url.user == nil, url.password == nil, let host = url.host?.lowercased(), ShareLinks.hosts.contains(host) else { return false }
        return url.scheme == "https" || (url.scheme == "http" && ["localhost", "127.0.0.1"].contains(host))
    }

    /// A message that is only a link of this app to a post (`/p/<id>`) or to an event, space or
    /// project (`/?panel=event:<id>`): older shares, sent before references existed (web
    /// `sharedFromLink`). No snapshot.
    public static func fromLink(_ text: String) -> SharedItem? {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !clean.contains(where: \.isWhitespace),
              let url = URL(string: clean), recognizes(url),
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let path = url.pathComponents
        if path.count == 3, path[1] == "p", components.fragment == nil, components.query == nil {
            return validId(path[2]) ? SharedItem(kind: .post, id: path[2], audience: "public") : nil
        }
        guard ["", "/"].contains(components.path),
              let panel = components.queryItems?.first(where: { $0.name == "panel" })?.value else { return nil }
        let parts = panel.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, ["event", "space", "project"].contains(parts[0]) else { return nil }
        if let fragment = components.fragment, !fragment.isEmpty, fragment != parts[0] + "s" { return nil }
        return gatheringReference(kind: parts[0], id: parts[1])
    }

    /// What a bubble shows as a card: the reference, else a bare link of this app (web
    /// `messageShared`). Deleted messages, stickers, files, media and expiring media show none.
    public static func messageShared(_ message: Message) -> SharedItem? {
        guard message.details?.deleted != true, message.sticker == nil, message.attachment == nil,
              message.media?.isEmpty != false, message.details?.expiry == nil,
              message.system == nil, message.call == nil else { return nil }
        return message.details?.shared ?? fromLink(message.text)
    }

    /// Text longer than this (or with more line breaks) gets "Show more" (web `needsShowMore`).
    public static func needsShowMore(_ text: String, lines: Int = 4, perLine: Int = 42) -> Bool {
        let rows = text.components(separatedBy: "\n").reduce(0) { sum, line in
            sum + max(1, Int((Double(line.count) / Double(perLine)).rounded(.up)))
        }
        return rows > lines
    }

    /// Demo: the post as this device has it, with the feed's audience rule (web `demoSharedPost`).
    /// A post that isn't there is "deleted" when the message had a snapshot, else "unavailable".
    public static func demoState(_ item: SharedItem, post: Post?, author: Person?, own: Bool) -> SharedPostState {
        guard let post else { return item.hasSnapshot ? .deleted : .unavailable }
        guard let author, PostCircles.canViewPost(post, author: author, own: own) else { return .unavailable }
        return .available(post)
    }

    /// The core's `shared_post` answer; `map` turns the core post into the app's post.
    public static func state(_ result: JSONValue, map: (JSONValue) -> Post?) -> SharedPostState {
        switch result["state"].text {
        case "available": return map(result["post"]).map(SharedPostState.available) ?? .unavailable
        case "deleted": return .deleted
        default: return .unavailable
        }
    }
}
