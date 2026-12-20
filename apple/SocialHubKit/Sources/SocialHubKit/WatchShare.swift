// What the watch's Share screen may show for a post, event or space: the same rules as the
// iPhone share panels (PostShare, GatheringShareButton). Public items have a plain link
// everyone may open; a met or close-friends post has a key link only its author makes; other
// non-public items have no link at all, so private content never becomes viewable by strangers.
import Foundation

public enum WatchShareOutcome: Equatable, Sendable {
    /// A link anyone may open (no key).
    case publicLink(String)
    /// The author's own met or close-friends post: the link carries the key, made by the core.
    case keyLink
    /// Not shareable by link from this account; the reason is `kind`.
    case withheld(WatchShareWithheld)
}

public enum WatchShareWithheld: Equatable, Sendable {
    /// A met or close-friends post by someone else: only its author makes the link.
    case onlyAuthor
    /// A non-public event: only chats of its audience, never a link.
    case notPublic
}

public enum WatchShare {
    public static func postLink(id: String, origin: String) -> String {
        ShareLinks.url(origin: origin, path: "/p/\(id)", key: nil)
    }

    /// `?panel=event:<id>#events`, the address the iPhone shares for an event or space.
    public static func gatheringLink(kind: String, id: String, origin: String) -> String {
        let base = origin.hasSuffix("/") ? String(origin.dropLast()) : origin
        return "\(base)/?panel=\(kind):\(id)#\(kind)s" // i18n-ignore: url
    }

    public static func post(_ post: Post, own: Bool, origin: String) -> WatchShareOutcome {
        if post.audience == "public" { return .publicLink(postLink(id: post.id, origin: origin)) }
        return own ? .keyLink : .withheld(.onlyAuthor)
    }

    public static func gathering(kind: String, id: String, audience: ItemAudience?, origin: String) -> WatchShareOutcome {
        (audience ?? .everyone) == .everyone
            ? .publicLink(gatheringLink(kind: kind, id: id, origin: origin))
            : .withheld(.notPublic)
    }
}
