// Changing who can see a post afterwards and share links for single posts
// (docs/specs/posting.md "Share links"): the wording, the link format and the live ops.
//
// A met or close-friends post is shared as `https://<host>/s/<token>#k=<content key>`. The key
// lives only in the URL fragment: it is read into memory when the link opens and never logged
// or saved (`ShareLinkTarget` prints without it). The ops are the web worker's
// (crates/socialhub-web-core `Session::call`: post_audience, post_share_link,
// post_stop_sharing, shared_post_open; media through post_media).
//
// Web counterparts: frontend/src/lib/share-link.ts, frontend/src/lib/shared-post.ts,
// frontend/src/lib/components/PostAudienceDialog.tsx (AUDIENCE_CHOICES, audienceChangeNote,
// audienceChangeResult), PostShare.tsx, PostCard.tsx (StopSharingDialog),
// frontend/src/lib/pages/SharedPostPage.tsx, frontend/src/lib/backend/real.ts
// (changeAudience, shareLink, stopSharing, openShared), frontend/src/lib/backend/fixtures.ts
import Foundation

// MARK: Who can see a post

/// One choice of the "Who can see this post?" dialog (web `AUDIENCE_CHOICES`).
public struct AudienceChoice: Equatable, Sendable, Identifiable {
    public var value: String
    public var label: String
    public var hint: String
    public var id: String { value }
}

public enum PostAudienceCopy {
    public static let menuItem = "Change who can see this"
    public static let title = "Who can see this post?"
    public static let label = "Who can see this post"
    public static let legend = "Audience"
    public static let cancel = "Cancel"
    public static let change = "Change"
    public static let checking = "Checking…"
    public static let saving = "Saving…"

    public static let choices: [AudienceChoice] = [
        AudienceChoice(value: "public", label: "Public", hint: "Anyone can see it. It’s checked against the community guidelines first."),
        AudienceChoice(value: "met", label: "People you’ve met", hint: "End-to-end encrypted for the people you’ve met."),
        AudienceChoice(value: "close", label: "Close friends", hint: "End-to-end encrypted for your close friends only."),
    ]

    private static func only(_ to: String) -> String { to == "close" ? "your close friends" : "the people you’ve met" }

    /// What the author is told before changing who can see a post (web `audienceChangeNote`).
    public static func note(from: String, to: String) -> String {
        let seen = "People who could see it before may already have seen it or kept a copy."
        if to == "public" { return "\(seen) Once it’s public, anyone can see it, also without an account." }
        if from == "public" { return "\(seen) From now on only \(only(to)) can see it; the public copy is removed." }
        return "\(seen) From now on only \(only(to)) can see it."
    }

    /// The toast after a change, or why it didn't happen (web `audienceChangeResult`).
    public static func result(_ outcome: PublishOutcome, to: String) -> String {
        if outcome.blocked {
            return "It stays as it was: \(outcome.reason.flatMap { $0.isEmpty ? nil : $0 } ?? "it breaks the community guidelines.")"
        }
        if outcome.status == PostStatus.held.rawValue || outcome.status == PostStatus.pendingModeration.rawValue {
            return "It’s public once a person has reviewed it. Until then only you can see it."
        }
        return to == "public" ? "Your post is public now."
            : to == "close" ? "Only your close friends can see your post now." : "Only people you’ve met can see your post now."
    }

    /// The dialog's error when the change failed (web PostAudienceDialog `setError`).
    public static func failure(_ error: Error) -> String {
        let raw = (error as? CoreError)?.raw ?? String(describing: error)
        if raw.contains("503") { return "The check isn’t available right now. Try again in a few minutes." }
        if raw.contains("429") { return "You changed posts often recently. Try again later." }
        if raw.contains("quota") { return "You’ve reached this month’s public posts." }
        return "Couldn’t change who can see it. Try again."
    }
}

// MARK: Share links

/// The wording of the share panel, the stop dialog and the link viewer (exact web strings).
public enum ShareLinkCopy {
    // Share panel (web PostShare.tsx)
    public static let warningLead = "Anyone with the link can read this post"
    public static let warningRest = ", including whoever it’s forwarded to, until you stop sharing. They don’t need an account."
    public static var warning: String { warningLead + warningRest }
    /// Closes the one-time warning beside the link (web "Got it").
    public static let gotIt = "Got it"
    /// After Stop sharing: one tap makes a new link (web PostShare).
    public static let makeNew = "Make a new link"
    public static let making = "Making a link…"
    public static let makeFailed = "Couldn’t make a link. Check your connection and try again."
    public static let tryAgain = "Try again"
    public static let active = "Shared by link: anyone with it can read this post."
    public static let stop = "Stop sharing"
    public static let onlyAuthor = "Only the author can share a link to this post."
    // Post card (web PostCard.tsx)
    public static let sharedByLink = "· Shared by link"
    public static let sharedByLinkHint = "Anyone with the link can read this post"
    public static let menuItem = "Stop sharing link"
    // Stop dialog (web StopSharingDialog)
    public static let stopLabel = "Stop sharing link"
    public static let stopTitle = "Stop sharing this post by link?"
    public static let stopBody = "Every link to this post stops working. Your post is encrypted again with a new key: the people who can see it keep it, but nobody can open it from an old link. People who opened it before may have kept a copy."
    public static let keep = "Keep sharing"
    public static let stopping = "Stopping…"
    public static let stopped = "Stopped sharing. Old links no longer work."
    public static let stopFailed = "Couldn’t stop sharing. Try again."
    // Link viewer (web SharedPostPage.tsx)
    public static let brand = "SocialHub"
    public static let opening = "Opening the post…"
    public static let sharedWithYou = "Shared with you via link"
    public static let expiredTitle = "This link doesn’t work anymore"
    public static let expiredBody = "The person who shared it may have stopped sharing, or the link was cut off. Ask them for a new link."
    public static let inviteTitle = "Stay close to the people you meet"
    public static let inviteBody = "SocialHub keeps posts for the people you’ve met end-to-end encrypted."
    public static let join = "Join SocialHub"
}

/// A share link as it arrived: the token and the post's content key from the fragment (nil when
/// the link came without one, e.g. cut off). Printing it never shows the key.
public struct ShareLinkTarget: Equatable, Hashable, Sendable, Identifiable, CustomStringConvertible,
    CustomDebugStringConvertible, CustomReflectable {
    public var token: String
    public var key: String?
    public var id: String { token }

    public init(token: String, key: String?) {
        self.token = token
        self.key = key
    }

    public var description: String { "ShareLinkTarget(/s/\(token), key: \(key == nil ? "none" : "redacted"))" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children: ["token": token, "key": key == nil ? "none" : "redacted"]) }
}

public enum ShareLinks {
    /// The live web build (and the universal-link host, `applinks:` in apple/project.yml).
    public static let liveOrigin = "https://socialhub.glowingkitty.com"
    /// The fixture demo's web origin.
    public static let demoOrigin = "https://socialhub-ui-demo.vercel.app"
    /// Hosts whose `/s/<token>` links the app opens itself.
    public static let hosts: Set<String> = ["socialhub.glowingkitty.com", "socialhub-ui-demo.vercel.app", "localhost", "127.0.0.1"]
    /// The longest key the app accepts from a fragment (web `key.length <= 200`).
    public static let maxKeyLength = 200

    /// `/s/<token>` with a 16–64 character token of `A–Z a–z 0–9 _ -` (web `SHARE_PATH`).
    public static func isSharePath(_ path: String) -> Bool { token(inPath: path) != nil }

    static func token(inPath path: String) -> String? {
        var parts = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        if parts.last == "" && parts.count == 4 { parts.removeLast() }
        guard parts.count == 3, parts[0].isEmpty, parts[1] == "s" else { return nil }
        let token = parts[2]
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-")
        guard (16...64).contains(token.count), token.allSatisfy(allowed.contains) else { return nil }
        return token
    }

    /// The share link in a URL the app opened (universal link, in-app link, QR code): nil for
    /// anything else. The key comes from `#k=` only, in memory; nothing here logs the URL.
    public static func target(_ url: URL) -> ShareLinkTarget? {
        guard url.scheme == "https" || url.scheme == "http", let host = url.host?.lowercased(), hosts.contains(host),
              let token = token(inPath: url.path) else { return nil }
        return ShareLinkTarget(token: token, key: key(fragment: url.fragment))
    }

    public static func target(_ text: String) -> ShareLinkTarget? {
        URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap(target)
    }

    /// `k` of a fragment like `k=<percent-encoded key>` (web `URLSearchParams(hash).get("k")`).
    static func key(fragment: String?) -> String? {
        guard let fragment, !fragment.isEmpty else { return nil }
        for pair in fragment.split(separator: "&", omittingEmptySubsequences: true) {
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard WebURL.formDecode(String(parts[0])) == "k" else { continue }
            let value = parts.count > 1 ? WebURL.formDecode(String(parts[1])) : ""
            return value.isEmpty || value.count > maxKeyLength ? nil : value
        }
        return nil
    }

    /// `encodeURIComponent`: everything but `A–Z a–z 0–9 - _ . ! ~ * ' ( )` is percent-encoded.
    public static func encodeComponent(_ text: String) -> String {
        let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()")
        return text.addingPercentEncoding(withAllowedCharacters: unreserved) ?? text
    }

    /// The full link to show, copy or encode as a QR code (web `shareUrl`):
    /// `<origin><url_path>` plus `#k=<key>` when there is a key.
    public static func url(origin: String, path: String, key: String?) -> String {
        let base = origin.hasSuffix("/") ? String(origin.dropLast()) : origin
        let url = base + (path.hasPrefix("/") ? path : "/" + path)
        guard let key, !key.isEmpty else { return url }
        return "\(url)#k=\(encodeComponent(key))"
    }

    // MARK: Fixture demo

    /// Demo share links name the sample post (there is no server to issue a token; web
    /// `demoShareToken`).
    public static func demoToken(postId: String) -> String {
        let token = "demo_\(demoClean(postId))"
        return token.count >= 16 ? token : token + String(repeating: "_", count: 16 - token.count)
    }

    static func demoClean(_ id: String) -> String {
        String(id.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") ? $0 : "-" })
    }

    /// The sample key of demo links (the demo post never leaves this device).
    public static let demoKey = "demo-sample-key"

    /// Opens a demo link: the sample post when it is still shared and not public (web
    /// `demoOpen`); nil means "This link doesn't work anymore".
    public static func demoOpen(_ target: ShareLinkTarget, posts: [Post]) -> Post? {
        guard target.key != nil, target.token.hasPrefix("demo_") else { return nil }
        var id = Substring(target.token.dropFirst(5))
        while id.hasSuffix("_") { id = id.dropLast() }
        guard let post = posts.first(where: { demoClean($0.id) == id }),
              post.sharedByLink == true, post.audience != "public" else { return nil }
        return post
    }

    /// The post as a link viewer sees it: no audience, likes, comments or account state (web
    /// `viewOf`). `authorId` stays the author's so the demo can show their name and photo.
    public static func viewerPost(_ post: Post) -> Post {
        var view = Post(id: post.id, authorId: post.authorId, text: post.text, time: post.time, audience: "public",
                        image: post.image, imageAlt: post.imageAlt, video: post.video, mediaLayout: post.mediaLayout,
                        ai: post.ai, liked: false, likes: 0, comments: [], location: post.location)
        view.createdAt = post.createdAt
        view.attachments = post.attachments
        view.aiMedia = post.aiMedia
        view.mediaCount = post.mediaCount
        return view
    }
}

/// The one-time warning before the first share link (web `shareLinkWarned` /
/// `rememberShareLinkWarning`, kept in UserDefaults on this device).
/// Share links made in this app session, by post (web PostShare `sessionLinks`): opening Share
/// again shows the same link instead of making a new token each time. In memory only (the link
/// carries the post's key); Stop sharing, from the panel or the post menu, forgets it.
public struct ShareLinkCache: Sendable {
    private var links: [String: String] = [:]

    public init() {}

    public func link(for postID: String) -> String? { links[postID] }
    public mutating func remember(_ link: String, for postID: String) { links[postID] = link }
    public mutating func forget(_ postID: String) { links.removeValue(forKey: postID) }
    public mutating func forgetAll() { links.removeAll() }
}

/// What the share panel shows for a link-only (met or close-friends) post of one's own: the
/// cached link at once, else it makes one as it opens; after Stop sharing, "Make a new link".
public enum ShareLinkPhase: Equatable, Sendable {
    case making, ready(String), failed, stopped

    /// The panel opened: a cached link, or start making one (web PostShare `useEffect`).
    public static func opening(cached: String?) -> ShareLinkPhase { cached.map(ShareLinkPhase.ready) ?? .making }

    public var link: String? {
        if case .ready(let link) = self { return link }
        return nil
    }
}

public struct ShareLinkWarning {
    public static let key = "socialhub-share-link-warned"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    public var seen: Bool { defaults.bool(forKey: Self.key) }
    public func remember() { defaults.set(true, forKey: Self.key) }
    public func reset() { defaults.removeObject(forKey: Self.key) }
}

/// A post opened by share link on the live core.
public struct SharedPostView: Equatable, Sendable {
    public var post: Post
    /// The author's username, as the server returns it.
    public var author: String
    /// The core's post id (media are asked for by it through `post_media`).
    public var corePostId: String
    public var media: [LivePostMedia]
}

extension LivePosts {
    /// `post_share_link` result: `{url_path, key?}` (public posts: `/p/<id>` without a key).
    public static func shareLink(_ json: JSONValue, origin: String) -> String? {
        guard let path = json["url_path"].string, !path.isEmpty else { return nil }
        return ShareLinks.url(origin: origin, path: path, key: json["key"].string)
    }

    /// `shared_post_open` result as the plain viewer post (web real.ts `openShared`): id
    /// `shared-<id>`, no audience label, likes or comments.
    public static func sharedPost(_ json: JSONValue) -> SharedPostView? {
        guard let id = json["id"].text else { return nil }
        var row = json
        row["body_access"] = .string("available")
        if row["text"].string == nil { row["text"] = .string("") }
        guard var post = post(row, authorId: "shared") else { return nil }
        post.id = "shared-\(id)"
        post.audience = "public"
        post.liked = false
        post.likes = 0
        post.comments = []
        post.status = nil
        post.moderationReason = nil
        post.sharedByLink = nil
        post.live = nil
        return SharedPostView(post: post, author: json["author"].text ?? "", corePostId: id, media: media(json))
    }
}

extension LiveSession {
    /// Change who can see one's own post, in any direction (web real.ts `changeAudience`); to
    /// public it is checked first. The feed reloads with the new version.
    public func changePostAudience(_ id: String, audience: String) async throws -> PublishOutcome {
        let result = try await call("post_audience", ["id": .string(id), "audience": .string(audience)])
        let outcome = PublishOutcome(id: result["id"].text ?? id, status: result["status"].text ?? PostStatus.published.rawValue,
                                     reason: result["moderation"]["reason"].text, moderation: PostModeration(result["moderation"]))
        postMediaItems[id] = nil
        try? await refreshFeed()
        return outcome
    }

    /// The link to share one's own post (web real.ts `shareLink`): met and close-friends posts
    /// carry the key in the fragment. Never logged.
    public func postShareLink(_ id: String, origin: String = ShareLinks.liveOrigin) async throws -> String {
        let result = try await call("post_share_link", ["id": .string(id)])
        guard let link = LivePosts.shareLink(result, origin: origin) else { throw CoreError("invalid_share_link") }
        if result["key"].string != nil, let index = posts?.firstIndex(where: { $0.id == id }) {
            posts?[index].sharedByLink = true
            onChange?()
        }
        return link
    }

    /// Stops every share link of one's own post; it is re-encrypted with a new key (web real.ts
    /// `stopSharing`).
    public func stopSharingPost(_ id: String) async throws {
        try await call("post_stop_sharing", ["id": .string(id)])
        postMediaItems[id] = nil
        if let index = posts?.firstIndex(where: { $0.id == id }) { posts?[index].sharedByLink = nil }
        try? await refreshFeed()
        onChange?()
    }

    /// Opens a post shared by link; works without an account. nil when the link was stopped,
    /// expired or cut off (one plain answer for all of them, web real.ts `openShared`).
    public func openSharedPost(_ target: ShareLinkTarget) async -> SharedPostView? {
        guard let key = target.key else { return nil }
        guard let json = try? await call("shared_post_open", ["token": .string(target.token), "key": .string(key)]) else { return nil }
        return LivePosts.sharedPost(json)
    }
}
