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
    /// A public post that looks like paid promotion waits for the author's yes or no (a nudge).
    case awaitingPaidAnswer = "awaiting_paid_answer"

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
    public static var link: String { L10n.Composer.communityGuidelines }

    /// The note for a post, nil for published posts and for other people's posts.
    public static func make(_ post: Post, own: Bool) -> PostStatusNote? {
        guard own, let status = PostStatus.unpublished(post.status), status != .awaitingPaidAnswer else { return nil }
        let title: String = switch status {
        case .blocked: L10n.Posts.statusNotPublished
        case .restricted: L10n.Posts.statusRestricted
        case .removed: L10n.Posts.statusRemoved
        // The automatic check (seconds; a person takes over if it can't finish) vs a person.
        case .pendingModeration: L10n.Posts.statusChecking
        default: L10n.Posts.statusHeld
        }
        var parts: [String] = []
        if let reason = post.moderationReason, !reason.isEmpty, !status.waitsForReview { parts.append(reason) }
        parts.append(status.waitsForReview ? L10n.Posts.onlyYouUntilThen : L10n.Posts.onlyYou)
        return PostStatusNote(status: status, title: title, detail: parts.joined(separator: " "))
    }

    /// The whole note as one sentence (accessibility label).
    public var text: String { [title, detail, Self.link].joined(separator: " ") }
}

/// Why comments are closed on your own post that isn't public yet (web PostComments `closedCopy`):
/// nobody can comment, so nothing is loaded (owner bug, 3 Dec 2026: it showed "404 unavailable").
public enum CommentsClosed {
    public static func copy(status raw: String?, own: Bool) -> String? {
        guard own, let raw, raw != PostStatus.published.rawValue else { return nil }
        switch raw {
        case "pending_moderation": return L10n.Posts.closedChecking
        case "held": return L10n.Posts.closedHeld
        case "restricted": return L10n.Posts.closedRestricted
        case "removed": return L10n.Posts.closedRemoved
        case "blocked": return L10n.Posts.closedBlocked
        default: return L10n.Posts.closedUnpublished
        }
    }
}

/// What the composer says after publishing on the live core (web PostComposer `shared`).
public struct PublishOutcome: Equatable, Sendable {
    /// Empty for a blocked post (it isn't stored).
    public var id: String
    public var status: String
    public var reason: String?
    /// The public check's result (category, reason, strikes).
    public var moderation: PostModeration?

    public init(id: String, status: String = "published", reason: String? = nil, moderation: PostModeration? = nil) {
        self.id = id; self.status = status; self.reason = reason; self.moderation = moderation
    }

    public var blocked: Bool { status == PostStatus.blocked.rawValue }
    /// Looks like paid promotion: the composer asks "Is this a paid partnership or ad?" first.
    public var needsPaidAnswer: Bool { status == Self.needsPaidPromotionAnswer }
    public static let needsPaidPromotionAnswer = "needs_paid_promotion_answer"
    /// Kept for review: the composer clears and says so (web `held`).
    public var scheduled: Bool { status == "scheduled" }
    public var held: Bool { !status.isEmpty && status != PostStatus.published.rawValue && !scheduled && !blocked && !needsPaidAnswer }

    public var toast: String {
        if blocked {
            guard let reason, !reason.isEmpty else { return L10n.Composer.toastBlockedGeneric }
            return L10n.Composer.toastBlocked(reason: reason)
        }
        if held { return L10n.Composer.held }
        return L10n.Composer.shared
    }
}

/// The delete confirmation and its toasts (web PostCard delete dialog).
public enum DeletePostCopy {
    public static var title: String { L10n.Posts.deletePostTitle }
    public static var body: String { L10n.Posts.deletePostBody }
    public static var keep: String { L10n.Posts.keepPost }
    public static var confirm: String { L10n.Posts.deletePost }
    public static var deleting: String { L10n.Posts.deleting }
    public static var done: String { L10n.Posts.postDeleted }
    public static var failed: String { L10n.Posts.deletePostError }
}

// MARK: Reports

public enum ReportKind: String, CaseIterable, Sendable {
    case post, profile, message
    /// A message request's first message (docs/specs/message-requests.md; web ReportDialog NOUN).
    case messageRequest = "message_request"
    public var noun: String { self == .messageRequest ? "message request" : rawValue } // i18n-ignore: wording key (ReportCopy maps it to messages)
}

/// What a person can report and why (matches the server's reasons, web `REPORT_REASONS`).
/// The priority reasons (intimate images, fake images, impersonation, child safety) come after
/// "Sexual content", in the web order (`frontend/src/lib/report-reasons.ts`).
public enum ReportReason: String, CaseIterable, Sendable {
    case harassment, hate, threat, violence, sexual
    case intimateImage = "intimate_image"
    case sextortion
    case fakeImage = "fake_image"
    case impersonation
    case childSafety = "child_safety"
    case selfHarm = "self_harm"
    case disinformation, toxic, spam, other

    /// The reasons offered for `kind`: impersonation is about an account, so not for posts.
    public static func offered(for kind: ReportKind) -> [ReportReason] {
        allCases.filter { $0 != .impersonation || kind != .post }
    }

    /// A person reviews these first (the server's `reports::PRIORITY`).
    public var isPriority: Bool { PriorityReasons.all.contains(rawValue) }

    public var label: String {
        switch self {
        case .harassment: L10n.Moderation.reasonHarassment
        case .hate: L10n.Moderation.reasonHate
        case .threat: L10n.Moderation.reasonThreat
        case .violence: L10n.Moderation.reasonViolence
        case .sexual: L10n.Moderation.reasonSexual
        case .intimateImage: L10n.Moderation.reasonIntimateImage
        case .sextortion: L10n.Moderation.reasonSextortion
        case .fakeImage: L10n.Moderation.reasonFakeImage
        case .impersonation: L10n.Moderation.reasonImpersonation
        case .childSafety: L10n.Moderation.reasonChildSafety
        case .selfHarm: L10n.Moderation.reasonSelfHarm
        case .disinformation: L10n.Moderation.reasonDisinformation
        case .toxic: L10n.Moderation.reasonToxic
        case .spam: L10n.Moderation.reasonSpamAdvertising
        case .other: L10n.Moderation.reasonSomethingElse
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
    /// Message reports: decrypted images as evidence (base64 PNG/JPEG/WebP, at most four; a
    /// sticker's still frame).
    public var images: [String]

    public init(kind: ReportKind, id: String, reason: ReportReason, note: String = "", text: String? = nil, chatId: String? = nil,
                images: [String] = []) {
        self.kind = kind; self.id = id; self.reason = reason; self.note = note; self.text = text; self.chatId = chatId
        self.images = Array(images.prefix(4))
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
        if !images.isEmpty { object["images"] = .array(images.map(JSONValue.string)) }
        return .object(object)
    }
}

/// The report dialog's wording (web ReportDialog.tsx), exact strings.
public enum ReportCopy {
    public static var legend: String { L10n.Moderation.whatsWrong }
    public static var noteLabel: String { L10n.Moderation.reportNote }
    public static let noteLimit = 1000
    public static var cancel: String { L10n.Common.cancel }
    public static var send: String { L10n.Moderation.sendReport }
    public static var sending: String { L10n.Moderation.sending }
    public static var link: String { L10n.Composer.communityGuidelines }

    /// "Report post" per thing reported (web ReportDialog `COPY`); `noun` names it when it is not
    /// the kind itself ("event", "project", "sticker").
    public static func title(_ kind: ReportKind, noun: String? = nil) -> String {
        switch noun ?? kind.noun {
        case "profile": L10n.Moderation.reportProfile
        case "message": L10n.Moderation.reportMessage
        case "message request": L10n.Moderation.reportMessageRequest // i18n-ignore: noun key
        case "sticker": L10n.Moderation.reportSticker
        case "event": L10n.Moderation.reportEvent
        case "project": L10n.Moderation.reportProject
        default: L10n.Moderation.reportPost
        }
    }

    static func encrypted(_ noun: String) -> String {
        switch noun {
        case "profile": L10n.Moderation.encryptedProfile
        case "message": L10n.Moderation.encryptedMessage
        case "message request": L10n.Moderation.encryptedMessageRequest // i18n-ignore: noun key
        case "sticker": L10n.Moderation.encryptedSticker
        case "event": L10n.Moderation.encryptedEvent
        case "project": L10n.Moderation.encryptedProject
        default: L10n.Moderation.encryptedPost
        }
    }

    /// What leaves the device, before the "Community Guidelines" link.
    /// `noun`: what is reported when it is not a plain post ("event", "project"; web `noun`).
    public static func disclosure(_ kind: ReportKind, encrypted isEncrypted: Bool, noun named: String? = nil) -> String {
        let first = isEncrypted ? encrypted(named ?? kind.noun) : L10n.Moderation.checkedAutomatically
        let parts = kind == .post ? [first, L10n.Moderation.hiddenForYou, L10n.Moderation.reportedNotTold] : [first, L10n.Moderation.reportedNotTold]
        return parts.joined(separator: " ")
    }

    /// The toast after a post report was sent.
    public static func toast(restricted: Bool) -> String {
        restricted ? L10n.Moderation.reportThanksRestricted : L10n.Moderation.reportThanksHidden
    }

    /// The dialog's error when sending failed.
    public static func failure(_ error: Error) -> String {
        let raw = (error as? CoreError)?.raw ?? String(describing: error)
        return raw.contains("429") || CoreErrors.code(error).contains("rate_limited")
            ? L10n.Moderation.reportRateLimited : L10n.Moderation.reportError
    }
}

// MARK: Core posts

/// A media item of a live post as the core describes it.
public struct LivePostMedia: Codable, Hashable, Sendable {
    public var index: Int
    public var mime: String
    public var size: Int
    /// Has a thumb (≈480 px; "thumb", alias "preview").
    public var preview: Bool
    /// Has a feed size (≈1280 px).
    public var feed: Bool
    /// Videos: has a full-size poster.
    public var poster: Bool
    public var document: PostDocument?
    public var audioClip: PostAudioClip?
    public var isVideo: Bool { mime.hasPrefix("video/") }

    public init(index: Int, mime: String, size: Int, preview: Bool, feed: Bool = false, poster: Bool = false, document: PostDocument? = nil, audioClip: PostAudioClip? = nil) {
        self.index = index; self.mime = mime; self.size = size; self.preview = preview; self.feed = feed; self.poster = poster; self.document = document; self.audioClip = audioClip
    }
}

/// The part of a post's media item `sh_core_post_media` returns.
public enum PostMediaPart: String, Sendable {
    case thumb, feed, poster, full, document
}

/// What the app loads for a live post's media item, in order (web demo-post-store.ts
/// `registerRemoteMedia` / `loadFullMedia`): the thumb first (grid; its size reserves the card's
/// space), then the feed size for cards; the full photo or the video (and its full poster) only
/// when the viewer opens it. Posts from before the variants: the full photo stands in.
public enum LivePostMediaPlan {
    /// The item has small variants (or is a video): the full file waits for the viewer.
    public static func hasSmallVariants(_ item: LivePostMedia) -> Bool { item.preview || item.feed || item.isVideo }

    /// Loaded with the feed: the thumb (or a stand-in), then the feed size when it exists.
    public static func card(_ item: LivePostMedia) -> [PostMediaPart] {
        guard hasSmallVariants(item) else { return [.full] }
        var parts: [PostMediaPart] = [item.preview ? .thumb : .feed]
        if item.feed && item.preview { parts.append(.feed) }
        return parts
    }

    /// Loaded when the viewer opens the post (nothing when the card load already had the full photo).
    public static func viewer(_ item: LivePostMedia) -> [PostMediaPart] {
        guard hasSmallVariants(item) else { return [] }
        return item.isVideo && item.poster ? [.poster, .full] : [.full]
    }
}

public enum LivePosts {
    public static let feedLimit = 30
    public static let authorLimit = 50
    /// Video keyframes for the public-post check: shares of the duration (web demo-post-media.ts).
    public static let keyframeShares: [Double] = [0.15, 0.4, 0.65, 0.9]
    /// Longest edge of a keyframe JPEG.
    public static let keyframeMaxEdge = 1024

    /// `post_replies` entries as comments: only readable text replies, oldest first (the core
    /// returns newest first; web real.ts `replies`).
    /// `personId` maps the core's `author_id` to the app's person id ("me" or "acct:<id>"). The
    /// core says whether the commenter has met the post's author (`met_author`); links from
    /// others stay plain text.
    public static func comments(_ entries: [JSONValue], personId: (String) -> String = { $0 }) -> [Comment] {
        entries.compactMap { entry -> Comment? in
            guard entry["body_access"].string == "available", let text = entry["text"].string,
                  let id = entry["id"].text else { return nil }
            return Comment(id: id, author: entry["author"].text ?? "", text: text,
                           authorId: entry["author_id"].text.map(personId), metAuthor: entry["met_author"].bool == true,
                           editedAt: entry["edited_at"].string.flatMap(date), createdAt: entry["created_at"].string.flatMap(date))
        }.reversed()
    }

    /// `post` arguments for a reply: a comment inherits the post's audience (the core seals it for
    /// the post's own audience; docs/specs/posting.md "Comments").
    public static func replyArgs(parent: String, audience: String, text: String) -> JSONValue {
        ["text": .string(String(text.prefix(1000))), "audience": .string(audience), "parent": .string(parent)]
    }

    static func date(_ text: String) -> Date? {
        SharedFormatters.parseISO(text)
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
        let media = Self.media(json)
        let visual = media.filter { $0.audioClip == nil }
        if !visual.isEmpty { post.mediaCount = visual.count }
        post.audioClip = media.compactMap(\.audioClip).first
        let ai = PostAI.positions(labels: json["labels"], media: visual)
        if !ai.isEmpty {
            post.ai = true
            post.aiMedia = ai
        }
        if let status = PostStatus.unpublished(json["status"].string) {
            post.status = status.rawValue
            post.moderationReason = json["moderation"]["reason"].text
        }
        if json["shared_by_link"].bool == true { post.sharedByLink = true }
        // Own public posts: the Buffer cross-posts' results (only the author gets them).
        let crossposts = CrosspostRow.list(json["crossposts"])
        if !crossposts.isEmpty { post.crossposts = crossposts }
        post.crosspostLinks = json["crosspost_links"].array?.compactMap { row in
            guard let service = row["service"].string, let url = row["url"].string else { return nil }
            return PublicCrosspostLink(service: service, url: url)
        }
        // Edits, paid partnership, the statement of reasons and the appeal (posting.md "Editing", "Strikes").
        if let revision = json["revision"].int, revision > 0 { post.revision = revision }
        post.editedAt = json["edited_at"].string.flatMap(date)
        post.profilePinnedAt = json["profile_pinned_at"].string.flatMap(date)
        post.poll = PostPollDefinition(json["poll"])
        if json["paid_partnership"].bool == true { post.paidPartnership = true }
        post.statement = ModerationStatement(json["moderation"]["statement"])
        if let status = json["appeal"]["status"].string {
            post.appeal = PostAppeal(id: json["appeal"]["id"].text, status: status,
                                     decidedAt: json["appeal"]["decided_at"].string.flatMap(LivePosts.date))
        }
        return post
    }

    /// The media descriptors of a core post.
    public static func media(_ json: JSONValue) -> [LivePostMedia] {
        (json["media"].array ?? []).compactMap { item in
            guard let index = item["index"].int else { return nil }
            return LivePostMedia(index: index, mime: item["mime"].string ?? "", size: item["size"].int ?? 0,
                                 preview: item["preview"].bool ?? false, feed: item["feed"].bool ?? false,
                                 poster: item["poster"].bool ?? false, document: item["document"]["filename"].text.map {
                                     PostDocument(filename: $0, size: item["document"]["size"].int ?? 0, mime: item["document"]["mime"].text ?? "", pages: item["document"]["pages"].int)
                                 }, audioClip: item["mime"].string == "audio/wav"
                                   ? PostAudioClip(transcript: PostAudioTranscript(item["transcript"]),
                                                   duration: item["duration"].double ?? 0, index: index) : nil)
        }
    }

    /// The `post` op's arguments (web real.ts `publish`).
    public static func publishArgs(text: String, audience: String, location: PostLocation?, handles: [String],
                                   videoMinutes: Int = 0, paidPartnership: Bool? = nil) -> JSONValue {
        let place: JSONValue = location.map { location in
            [
                "precision": .string(location.precision), "label": .string(location.label),
                "lat_e6": .number((location.latitude * 1e6).rounded()), "lon_e6": .number((location.longitude * 1e6).rounded()),
            ]
        } ?? .null
        var args: JSONValue = ["text": .string(text), "audience": .string(audience), "location": place,
                               "media": .array(handles.map(JSONValue.string)), "video_minutes": .number(Double(videoMinutes))]
        if let paidPartnership { args["paid_partnership"] = .bool(paidPartnership) }
        return args
    }
}

extension LiveSession {
    /// Core posts → app posts; remembers authors and media descriptors.
    func mapPosts(_ rows: [JSONValue]) -> [Post] {
        rows.compactMap { row in
            guard let author = row["author_id"].text else { return nil }
            let authorId = remember(["id": .string(author), "username": row["author"], "signing_public_key": row["author_key"]])
            guard let post = LivePosts.post(row, authorId: authorId) else { return nil }
            let media = LivePosts.media(row)
            if !media.isEmpty { postMediaItems[post.id] = media }
            return post
        }
    }

    /// Opens a chat or public post reference through the same audience checks as the feed.
    public func referencedPost(_ id: String) async throws -> Post? {
        let response = try await call("post_get", ["id": .string(id)])
        return mapPosts(response["posts"].array ?? []).first
    }

    /// A post shared into a chat, as this reader may see it now (core `shared_post`,
    /// docs/specs/chat-shared-items.md). Throws on network errors: the card keeps its snapshot.
    public func sharedPost(_ id: String) async throws -> SharedPostState {
        let result = try await call("shared_post", ["id": .string(id)])
        return SharedItems.state(result) { self.mapPosts([$0]).first }
    }

    /// Reloads the newest page of the account's feed (web `refreshFeed`).
    public func refreshFeed() async throws {
        guard phase == .signedIn else { return }
        feedRevision += 1
        let revision = feedRevision
        let page = try await call("feed_page", ["limit": .number(Double(LivePosts.feedLimit))])
        guard revision == feedRevision else { return }
        let knownPeople = people.count
        posts = mapPosts(page["posts"].array ?? [])
        if people.count > knownPeople { refreshPeerImagesLater() }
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

    /// Strikes and restrictions of the signed-in account; nil without an account.
    public func moderationStatus() async throws -> ModerationStanding? {
        guard phase == .signedIn else { return nil }
        return ModerationStanding(try await call("moderation_status"))
    }

    /// Marks hidden-post notices as seen (`moderation_notices_seen {ids}`).
    public func moderationNoticesSeen(_ ids: [String]) async throws {
        guard phase == .signedIn, !ids.isEmpty else { return }
        _ = try await call("moderation_notices_seen", ["ids": .array(ids.map(JSONValue.string))])
    }

    /// What is left of the plan's posting quotas; nil without an account (web real.ts `quota`).
    public func postQuota() async throws -> PostQuota? {
        guard phase == .signedIn else { return nil }
        return PostQuota(try await call("post_quota"))
    }

    /// Shares a post (web real.ts `publish`). The media usually uploaded already while the post
    /// was written; otherwise this starts or resumes them. On an error the uploads stay, so
    /// trying again doesn't send them again. A blocked post isn't stored: its media upload again
    /// because the draft stays in the composer, except the items the check flagged (never sent
    /// again; docs/specs/posting.md "Strikes").
    public func publishPost(text: String, audience: String, location: PostLocation?, media: [PreparedPostMedia],
                            paidPartnership: Bool? = nil, scheduleAt: Date? = nil, poll: PostPollDefinition? = nil,
                            draftId: String? = nil,
                            progress: (@MainActor (PostingStage) -> Void)? = nil) async throws -> PublishOutcome {
        guard phase == .signedIn else { throw CoreError.accountRequired }
        let handles = try await uploads.ready(media, publicDraft: audience == "public", progress: progress)
        progress?(audience == "public" ? .checking : .sending)
        var args = LivePosts.publishArgs(text: text, audience: audience, location: location, handles: handles,
                                        videoMinutes: QuotaCopy.videoMinutes(media), paidPartnership: paidPartnership)
        if let poll { args["poll"] = poll.coreValue }
        if let scheduleAt { args["schedule_at"] = .string(scheduleAt.ISO8601Format()) }
        // The synced draft this post finishes: removed on every device once posted, and its media
        // copied first where another draft or post still uses them (docs/specs/posting.md "Drafts").
        if let draftId { args["draft"] = .string(draftId) }
        args["drawings"] = .array(media.map { $0.drawing?.encoded.map(JSONValue.string) ?? .null })
        if let clip = media.first(where: \.isAudio) {
            args["audio_transcript"] = (clip.audioTranscript ?? PostAudioTranscript(text: "")).coreValue
        }
        let result = try await call("post", args)
        // `post` used the handles, whatever the outcome.
        uploads.consumed(media.map(\.id))
        let status = result["status"].text ?? PostStatus.published.rawValue
        let outcome = PublishOutcome(id: result["id"].text ?? "", status: status, reason: result["moderation"]["reason"].text,
                                     moderation: PostModeration(result["moderation"]))
        if outcome.blocked {
            let flagged = Set(outcome.moderation?.flagged?.media ?? [])
            for (index, item) in media.enumerated() where !flagged.contains(index) { uploads.add(item) }
        } else if !outcome.needsPaidAnswer {
            try? await refreshFeed()
        }
        return outcome
    }

    public func pollResults(_ id: String) async throws -> PostPollResults {
        let result = try await call("post_poll", ["id": .string(id)])
        return try JSONDecoder().decode(PostPollResults.self, from: Data(result.prettyText.utf8))
    }

    public func voteInPoll(_ id: String, answers: [Int]) async throws -> PostPollResults {
        let result = try await call("post_poll_vote", ["id": .string(id), "answers": .array(answers.map { .number(Double($0)) })])
        return try JSONDecoder().decode(PostPollResults.self, from: Data(result.prettyText.utf8))
    }

    public func likePost(_ id: String, like: Bool) async throws {
        try await call("post_like", ["id": .string(id), "like": .bool(like)])
        guard let index = posts?.firstIndex(where: { $0.id == id }), posts?[index].liked != like else { return }
        posts?[index].toggleLike()
        onChange?()
    }

    /// The readable replies of a post, oldest first (web real.ts `replies`).
    public func replies(_ id: String) async throws -> [Comment] {
        guard phase == .signedIn else { return [] }
        let page = try await call("post_replies", ["id": .string(id)])
        return LivePosts.comments(page["posts"].array ?? [], personId: personId)
    }

    /// Replies to a post with the post's audience (web real.ts `reply`).
    @discardableResult
    public func reply(to id: String, audience: String, text: String) async throws -> ReplyResult {
        guard phase == .signedIn else { throw CoreError.accountRequired }
        return ReplyResult(try await call("post", LivePosts.replyArgs(parent: id, audience: audience, text: text)))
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
        // A guest who met them by QR reads their met posts too (Marco, 6 Dec 2026); the server
        // checks the connection and the audience grant per post. Web: real.ts `authorPosts`.
        guard phase == .signedIn || (phase == .guest && status?.guestOnline == true) else { return [] }
        let author: String? = personId == "me" ? status?.accountId
            : personId.hasPrefix(LiveMirror.personPrefix) ? String(personId.dropFirst(LiveMirror.personPrefix.count)) : nil
        guard let author else { return [] }
        let page = try await call("author_page", ["id": .string(author), "limit": .number(Double(LivePosts.authorLimit))])
        let rows = (page["pinned_posts"].array ?? []) + (page["posts"].array ?? [])
        var seen = Set<String>()
        let found = mapPosts(rows).filter { seen.insert($0.id).inserted }
        onChange?()
        return found
    }

    public func setProfilePin(_ id: String, pinned: Bool) async throws -> Date? {
        let reply = try await call("post_profile_pin", ["id": .string(id), "pinned": .bool(pinned)])
        let at = reply["profile_pinned_at"].string.flatMap(SharedFormatters.parseISO)
        if let index = posts?.firstIndex(where: { $0.id == id }) {
            posts?[index].profilePinnedAt = at
            onChange?()
        }
        return at
    }

    /// Decrypted bytes of a post's media item ("full" or "preview").
    public func postMedia(post: String, index: Int, part: String) async throws -> Data {
        try await client.postMedia(post: post, index: index, part: part)
    }

    public func postMedia(post: String, index: Int, part: PostMediaPart) async throws -> Data {
        try await client.postMedia(post: post, index: index, part: part.rawValue)
    }
}

extension PostAttachment {
    /// The duration to show: nil for photos and for a live video whose file hasn't loaded yet (0).
    public var shownDuration: Double? { duration.flatMap { $0 > 0 ? $0 : nil } }
}
