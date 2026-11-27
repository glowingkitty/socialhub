// Posts on the live core: the account's feed, publishing with photos and videos (each file,
// its preview and a video's keyframes are encrypted per file by the core), deleting one's own
// post, reporting, a person's posts page and the decrypted media. Plus the wording the post
// card, composer and report dialog show for moderation outcomes, kept here so it is testable.
// The ops and their JSON are the web worker's (crates/socialhub-web-core `Session::call`).
//
// Web counterparts: frontend/src/lib/backend/real.ts (toPost, uploadMedia, refreshFeed,
// posts.publish/remove/report/authorPosts), frontend/src/lib/backend/types.ts (CorePost,
// ReportReason, ReportTarget), frontend/src/lib/components/PostCard.tsx (status note, delete
// dialog), frontend/src/lib/components/ReportDialog.tsx, frontend/src/lib/components/PostComposer.tsx
import Foundation

// MARK: Moderation state of own posts

/// The server's state of an own post (web `PostStatus`); published posts carry none.
public enum PostStatus: String, CaseIterable, Sendable {
    case published
    case pendingModeration = "pending_moderation"
    case held, blocked, restricted, removed

    /// A known state other than published (what an own post stores in `Post.status`).
    public static func unpublished(_ raw: String?) -> PostStatus? {
        guard let raw, let status = PostStatus(rawValue: raw), status != .published else { return nil }
        return status
    }

    /// Held or waiting for the automatic check: it may still be published.
    public var waitsForReview: Bool { self == .held || self == .pendingModeration }
}

/// The tinted note under an own post's header (web PostCard `.post-status`): a bold title, the
/// reason (not while waiting), who can see it, then the "Community Guidelines" link.
public struct PostStatusNote: Equatable, Sendable {
    public var status: PostStatus
    public var title: String
    public var detail: String
    public static let link = "Community Guidelines"

    /// The note for a post, nil for published posts and for other people's posts.
    public static func make(_ post: Post, own: Bool) -> PostStatusNote? {
        guard own, let status = PostStatus.unpublished(post.status) else { return nil }
        let title: String = switch status {
        case .blocked: "Not published."
        case .restricted: "Hidden while a person reviews a report."
        case .removed: "Removed by a reviewer."
        default: "Waiting for review."
        }
        var parts: [String] = []
        if let reason = post.moderationReason, !reason.isEmpty, !status.waitsForReview { parts.append(reason) }
        parts.append(status.waitsForReview ? "Only you can see it until then." : "Only you can see it.")
        return PostStatusNote(status: status, title: title, detail: parts.joined(separator: " "))
    }

    /// The whole note as one sentence (accessibility label).
    public var text: String { "\(title) \(detail) \(Self.link)" }
}

/// What the composer says after publishing on the live core (web PostComposer `shared`).
public struct PublishOutcome: Equatable, Sendable {
    public var id: String
    /// The server's status ("published" when it sent none).
    public var status: String
    public var reason: String?

    public init(id: String, status: String = "published", reason: String? = nil) {
        self.id = id; self.status = status; self.reason = reason
    }

    public var toast: String {
        if status == PostStatus.blocked.rawValue {
            return "Your post wasn’t published. \(reason.flatMap { $0.isEmpty ? nil : $0 } ?? "It may break the Community Guidelines.")"
        }
        if !status.isEmpty && status != PostStatus.published.rawValue {
            return "Your post is waiting for review. Only you can see it until then."
        }
        return "Post shared."
    }
}

/// The composer's note while the audience is Everyone (web `.composer-public-note`).
public enum PublicPostNote {
    public static let before = "Public posts are checked against the"
    public static let link = "Community Guidelines"
    public static let after = "before others can see them."
    public static var text: String { "\(before) \(link) \(after)" }
}

/// The delete confirmation and its toasts (web PostCard delete dialog).
public enum DeletePostCopy {
    public static let title = "Delete this post?"
    public static let body = "It’s removed for everyone, with its photos and videos. People who already saw it may have kept a copy."
    public static let keep = "Keep post"
    public static let confirm = "Delete post"
    public static let deleting = "Deleting…"
    public static let done = "Post deleted."
    public static let failed = "Couldn’t delete the post. Try again."
}

// MARK: Reports

public enum ReportKind: String, CaseIterable, Sendable {
    case post, profile, message
    public var noun: String { rawValue }
}

/// What a person can report and why (matches the server's reasons, web `REPORT_REASONS`).
public enum ReportReason: String, CaseIterable, Sendable {
    case harassment, hate, threat, violence, sexual
    case childSafety = "child_safety"
    case selfHarm = "self_harm"
    case disinformation, toxic, spam, other

    public var label: String {
        switch self {
        case .harassment: "Harassment or bullying"
        case .hate: "Hate or racism"
        case .threat: "Threat of violence"
        case .violence: "Graphic violence"
        case .sexual: "Sexual content"
        case .childSafety: "Endangers a child"
        case .selfHarm: "Encourages self-harm"
        case .disinformation: "False conspiracy claims"
        case .toxic: "Insulting or abusive"
        case .spam: "Spam or advertising"
        case .other: "Something else"
        }
    }
}

/// One report (web `ReportTarget`). `id` is the app's id (a profile's "acct:<core id>").
public struct ReportRequest: Equatable, Sendable {
    public var kind: ReportKind
    public var id: String
    public var reason: ReportReason
    public var note: String
    public var text: String?
    public var chatId: String?

    public init(kind: ReportKind, id: String, reason: ReportReason, note: String = "", text: String? = nil, chatId: String? = nil) {
        self.kind = kind; self.id = id; self.reason = reason; self.note = note; self.text = text; self.chatId = chatId
    }

    /// The `report` op's arguments: `{kind, id, reason, note, text?, chat_id?}`; a profile is
    /// reported by its core id.
    public var args: JSONValue {
        let target = kind == .profile && id.hasPrefix(LiveMirror.personPrefix) ? String(id.dropFirst(LiveMirror.personPrefix.count)) : id
        var object: [String: JSONValue] = [
            "kind": .string(kind.rawValue), "id": .string(target), "reason": .string(reason.rawValue),
            "note": .string(note.trimmingCharacters(in: .whitespacesAndNewlines)),
        ]
        if let text { object["text"] = .string(text) }
        if let chatId { object["chat_id"] = .string(chatId) }
        return .object(object)
    }
}

/// The report dialog's wording (web ReportDialog.tsx), exact strings.
public enum ReportCopy {
    public static let legend = "What’s wrong with it?"
    public static let noteLabel = "Anything else we should know? (optional)"
    public static let noteLimit = 1000
    public static let cancel = "Cancel"
    public static let send = "Send report"
    public static let sending = "Sending…"
    public static let link = "Community Guidelines"

    public static func title(_ kind: ReportKind) -> String { "Report \(kind.noun)" }

    /// What leaves the device, before the "Community Guidelines" link.
    public static func disclosure(_ kind: ReportKind, encrypted: Bool) -> String {
        let noun = kind.noun
        let first = encrypted
            ? "This \(noun) is end-to-end encrypted. To report it, your device sends this \(noun)’s text and photos to SocialHub so they can be checked automatically and by a person. Nothing else is shared."
            : "SocialHub checks it automatically and a person reviews your report."
        let hidden = kind == .post ? "It’s hidden for you straight away. " : ""
        return "\(first) \(hidden)The person you report isn’t told who reported them."
    }

    /// The toast after a post report was sent.
    public static func toast(restricted: Bool) -> String {
        restricted ? "Thanks. The post is hidden while a person reviews it." : "Thanks for reporting. The post is hidden for you."
    }

    /// The dialog's error when sending failed.
    public static func failure(_ error: Error) -> String {
        let raw = (error as? CoreError)?.raw ?? String(describing: error)
        return raw.contains("429") || CoreErrors.code(error).contains("rate_limited")
            ? "You sent many reports recently. Try again later." : "Couldn’t send the report. Try again."
    }
}

// MARK: Core posts

/// A media item of a live post as the core describes it.
public struct LivePostMedia: Equatable, Sendable {
    public var index: Int
    public var mime: String
    public var size: Int
    public var preview: Bool
    public var isVideo: Bool { mime.hasPrefix("video/") }

    public init(index: Int, mime: String, size: Int, preview: Bool) {
        self.index = index; self.mime = mime; self.size = size; self.preview = preview
    }
}

/// A composer attachment ready for upload: the file, its preview and (videos) JPEG keyframes.
public struct PostUpload: Sendable, Equatable {
    public var file: Data
    public var thumbnail: Data
    public var keyframes: [Data]
    public init(file: Data, thumbnail: Data, keyframes: [Data] = []) {
        self.file = file; self.thumbnail = thumbnail; self.keyframes = keyframes
    }
}

public enum LivePosts {
    public static let feedLimit = 30
    public static let authorLimit = 50
    /// Video keyframes for the public-post check: shares of the duration (web demo-post-media.ts).
    public static let keyframeShares: [Double] = [0.15, 0.4, 0.65, 0.9]
    /// Longest edge of a keyframe JPEG.
    public static let keyframeMaxEdge = 1024

    static func date(_ text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: text) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: text)
    }

    /// A core post as the app's `Post` (web `toPost`): nil when this device cannot read it.
    public static func post(_ json: JSONValue, authorId: String) -> Post? {
        guard json["body_access"].string == "available", let text = json["text"].string, let id = json["id"].text else { return nil }
        let created = json["created_at"].string ?? ""
        let audience = json["visibility"].string == "public" ? "public" : (json["audience_kind"].text ?? "met")
        var location: PostLocation?
        let place = json["location"]
        if let precision = place["precision"].text, let lat = place["lat_e6"].double, let lon = place["lon_e6"].double {
            location = PostLocation(precision: precision, label: place["label"].string ?? "",
                                    latitude: lat / 1e6, longitude: lon / 1e6)
        }
        var post = Post(id: id, authorId: authorId, text: text, time: created, audience: audience, image: nil,
                        imageAlt: nil, video: nil, mediaLayout: nil, ai: nil, liked: json["liked"].bool ?? false,
                        likes: json["likes"].int ?? 0, comments: [], location: location)
        post.createdAt = date(created)
        post.live = true
        if let status = PostStatus.unpublished(json["status"].string) {
            post.status = status.rawValue
            post.moderationReason = json["moderation"]["reason"].text
        }
        return post
    }

    /// The media descriptors of a core post.
    public static func media(_ json: JSONValue) -> [LivePostMedia] {
        (json["media"].array ?? []).compactMap { item in
            guard let index = item["index"].int else { return nil }
            return LivePostMedia(index: index, mime: item["mime"].string ?? "", size: item["size"].int ?? 0,
                                 preview: item["preview"].bool ?? false)
        }
    }

    /// The `post` op's arguments (web real.ts `publish`).
    public static func publishArgs(text: String, audience: String, location: PostLocation?, handles: [String]) -> JSONValue {
        let place: JSONValue = location.map { location in
            [
                "precision": .string(location.precision), "label": .string(location.label),
                "lat_e6": .number((location.latitude * 1e6).rounded()), "lon_e6": .number((location.longitude * 1e6).rounded()),
            ]
        } ?? .null
        return ["text": .string(text), "audience": .string(audience), "location": place, "media": .array(handles.map(JSONValue.string))]
    }
}

extension LiveSession {
    /// Core posts → app posts; remembers authors and media descriptors.
    func mapPosts(_ rows: [JSONValue]) -> [Post] {
        rows.compactMap { row in
            guard let author = row["author_id"].text else { return nil }
            let authorId = remember(["id": .string(author), "username": row["author"]])
            guard let post = LivePosts.post(row, authorId: authorId) else { return nil }
            let media = LivePosts.media(row)
            if !media.isEmpty { postMediaItems[post.id] = media }
            return post
        }
    }

    /// Reloads the newest page of the account's feed (web `refreshFeed`).
    public func refreshFeed() async throws {
        guard phase == .signedIn else { return }
        feedRevision += 1
        let revision = feedRevision
        let page = try await call("feed_page", ["limit": .number(Double(LivePosts.feedLimit))])
        guard revision == feedRevision else { return }
        posts = mapPosts(page["posts"].array ?? [])
        feedCursor = page["next_cursor"].int
        onChange?()
    }

    /// The next older page of the feed (web `loadOlder`).
    public func loadOlderPosts() async throws {
        guard phase == .signedIn, let before = feedCursor else { return }
        let revision = feedRevision
        let page = try await call("feed_page", ["before": .number(Double(before)), "limit": .number(Double(LivePosts.feedLimit))])
        guard revision == feedRevision, before == feedCursor else { return }
        let known = Set((posts ?? []).map(\.id))
        posts = (posts ?? []) + mapPosts(page["posts"].array ?? []).filter { !known.contains($0.id) }
        feedCursor = page["next_cursor"].int
        onChange?()
    }

    /// Publishes a post with its media (accounts only). Every file goes up first
    /// (`media_prepare` → handle, `media_preview`, `media_keyframe` per video still); a failure
    /// discards the handles already prepared.
    public func publishPost(text: String, audience: String, location: PostLocation?, media: [PostUpload]) async throws -> PublishOutcome {
        guard phase == .signedIn else { throw CoreError.accountRequired }
        var handles: [String] = []
        do {
            for item in media {
                guard let handle = try await call("media_prepare", [:], bytes: item.file)["handle"].text else {
                    throw CoreError("invalid_media_handle")
                }
                handles.append(handle)
                try await call("media_preview", ["handle": .string(handle)], bytes: item.thumbnail)
                for frame in item.keyframes {
                    try await call("media_keyframe", ["handle": .string(handle)], bytes: frame)
                }
            }
            let result = try await call("post", LivePosts.publishArgs(text: text, audience: audience, location: location, handles: handles))
            guard let id = result["id"].text else { throw CoreError("invalid_post") }
            try? await refreshFeed()
            return PublishOutcome(id: id, status: result["status"].text ?? PostStatus.published.rawValue,
                                  reason: result["moderation"]["reason"].text)
        } catch {
            for handle in handles { _ = try? await call("media_discard", ["handle": .string(handle)]) }
            throw error
        }
    }

    /// Like or unlike a live post (web `posts.like`).
    public func likePost(_ id: String, like: Bool) async throws {
        try await call("post_like", ["id": .string(id), "like": .bool(like)])
        guard let index = posts?.firstIndex(where: { $0.id == id }), posts?[index].liked != like else { return }
        posts?[index].toggleLike()
        onChange?()
    }

    /// Deletes one's own post for everyone (with its media).
    public func deletePost(_ id: String) async throws {
        try await call("post_delete", ["id": .string(id)])
        posts?.removeAll { $0.id == id }
        postMediaItems[id] = nil
        onChange?()
    }

    /// Sends a report; a reported post is hidden for the reporter. Returns whether the target
    /// is now hidden for everyone while a person reviews it.
    public func report(_ request: ReportRequest) async throws -> Bool {
        let result = try await call("report", request.args)
        if request.kind == .post {
            posts?.removeAll { $0.id == request.id }
            onChange?()
        }
        return result["restricted"].bool ?? false
    }

    /// One person's posts as this account may see them (profile Posts tab): "me" or "acct:<id>".
    public func authorPosts(_ personId: String) async throws -> [Post] {
        guard phase == .signedIn else { return [] }
        let author: String? = personId == "me" ? status?.accountId
            : personId.hasPrefix(LiveMirror.personPrefix) ? String(personId.dropFirst(LiveMirror.personPrefix.count)) : nil
        guard let author else { return [] }
        let page = try await call("author_page", ["id": .string(author), "limit": .number(Double(LivePosts.authorLimit))])
        let found = mapPosts(page["posts"].array ?? [])
        onChange?()
        return found
    }

    /// Decrypted bytes of a post's media item ("full" or "preview").
    public func postMedia(post: String, index: Int, part: String) async throws -> Data {
        try await client.postMedia(post: post, index: index, part: part)
    }
}
