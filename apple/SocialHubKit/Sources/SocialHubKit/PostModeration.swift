// The composer's moderation and posting wording: the account's standing (`moderation_status`,
// or `moderation.strikes` of a `post` result; strikes themselves are private and never shown in
// the composer, owner decision 30 Nov 2026), the blocked-post warning with what was flagged
// (`moderation.flagged`), the paused/suspended notes ("You can post again on <date>" only while
// restricted), the error sentences and the single posting progress bar (preparing → uploading →
// checking → done). Exact web strings.
//
// Web counterparts: frontend/src/lib/components/PostComposer.tsx (VIOLATION_LABELS, flagLabel,
// blockedHint, postingBar, failure, restriction, pausedNote), frontend/src/lib/backend/types.ts
// (ModerationStanding, ModerationNotice, PostModeration, PublishProgress, MediaUploadState)
import Foundation

public struct ModerationStrike: Codable, Hashable, Sendable {
    public var id: String?
    /// The post or comment the strike is for (its appeal goes there).
    public var postId: String?
    public var category: String
    public var reason: String
    public var createdAt: Date?
    public var expiresAt: Date?
    /// The latest appeal's state ("pending", "upheld", "rejected"), if any.
    public var appeal: String?
    /// When a person decided that appeal (never who).
    public var appealDecidedAt: Date?
    public var statement: ModerationStatement?
    /// What it came from: repeated rejected posts (`attempt`), a confirmed report, or an interest tag.
    public var source: String?
    /// Attempt strikes: how many rejected posts it stands for (3 within 7 days, or 1 for a threat).
    public var attemptsCounted: Int?

    public init(id: String? = nil, postId: String? = nil, category: String, reason: String, createdAt: Date? = nil,
                expiresAt: Date? = nil, appeal: String? = nil, statement: ModerationStatement? = nil,
                source: String? = nil, attemptsCounted: Int? = nil, appealDecidedAt: Date? = nil) {
        self.id = id; self.postId = postId; self.category = category; self.reason = reason
        self.createdAt = createdAt; self.expiresAt = expiresAt; self.appeal = appeal; self.statement = statement
        self.source = source; self.attemptsCounted = attemptsCounted; self.appealDecidedAt = appealDecidedAt
    }

    public init(_ json: JSONValue) {
        self.init(id: json["id"].text, postId: json["post_id"].text, category: json["category"].string ?? "",
                  reason: json["reason"].string ?? "", createdAt: json["created_at"].string.flatMap(LivePosts.date),
                  expiresAt: json["expires_at"].string.flatMap(LivePosts.date), appeal: json["appeal"].string,
                  statement: ModerationStatement(json["statement"]), source: json["source"].string,
                  attemptsCounted: json["attempts_counted"].int,
                  appealDecidedAt: json["appeal_decided_at"].string.flatMap(LivePosts.date))
    }
}

/// A post or comment of yours was reported and hidden (docs/specs/posting.md "Strikes"). Never
/// names who reported it (web `ModerationNotice`).
public struct ModerationNotice: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    /// `post_hidden` or `comment_hidden`.
    public var kind: String
    public var postId: String
    public var category: String
    public var reason: String?
    public var createdAt: Date?
    public var seen: Bool
    /// Where it opens: the own profile with the post pinned, or Settings → Moderation status.
    public var link: String

    public init(id: String, kind: String = "post_hidden", postId: String, category: String, reason: String? = nil,
                createdAt: Date? = nil, seen: Bool = false, link: String) {
        self.id = id; self.kind = kind; self.postId = postId; self.category = category; self.reason = reason
        self.createdAt = createdAt; self.seen = seen; self.link = link
    }

    public init?(_ json: JSONValue) {
        guard let id = json["id"].text, !id.isEmpty else { return nil }
        self.init(id: id, kind: json["kind"].string ?? "post_hidden", postId: json["post_id"].text ?? "",
                  category: json["category"].string ?? "", reason: json["reason"].string,
                  createdAt: json["created_at"].string.flatMap(LivePosts.date), seen: json["seen"].bool ?? false,
                  link: json["link"].string ?? "")
    }

    public var isComment: Bool { kind == "comment_hidden" }
}

public struct ModerationStanding: Equatable, Sendable {
    public var activeStrikes: Int
    public var strikes: [ModerationStrike]
    public var publicPostsUntil: Date?
    public var suspendedUntil: Date?
    public var next: String
    /// Suspended after a third strike, until a person has reviewed it (`suspended`).
    public var suspendedFlag: Bool
    public var reviewPending: Bool
    /// Statements of reasons for the account's restrictions (public pause, suspension).
    public var restrictions: [ModerationStatement]
    /// The next step for the active strikes in plain words (the server's; nil from older servers).
    public var nextStep: String?
    /// Hidden posts and comments of the last 30 days (a confirmed report): announced in-app once.
    public var notices: [ModerationNotice]

    public init(activeStrikes: Int, strikes: [ModerationStrike] = [], publicPostsUntil: Date? = nil,
                suspendedUntil: Date? = nil, next: String = "warning", suspendedFlag: Bool = false,
                reviewPending: Bool = false, restrictions: [ModerationStatement] = [],
                nextStep: String? = nil, notices: [ModerationNotice] = []) {
        self.activeStrikes = activeStrikes; self.strikes = strikes; self.publicPostsUntil = publicPostsUntil
        self.suspendedUntil = suspendedUntil; self.next = next
        self.suspendedFlag = suspendedFlag; self.reviewPending = reviewPending; self.restrictions = restrictions
        self.nextStep = nextStep; self.notices = notices
    }

    public init?(_ json: JSONValue) {
        guard json.object != nil else { return nil }
        activeStrikes = json["active_strikes"].int ?? 0
        strikes = (json["strikes"].array ?? []).map(ModerationStrike.init)
        publicPostsUntil = json["public_posts_until"].string.flatMap(LivePosts.date)
        suspendedUntil = json["suspended_until"].string.flatMap(LivePosts.date)
        next = json["next"].string ?? "warning"
        suspendedFlag = json["suspended"].bool ?? false
        reviewPending = json["review_pending"].bool ?? false
        restrictions = (json["restrictions"].array ?? []).compactMap(ModerationStatement.init)
        nextStep = json["next_step"].string
        notices = (json["notices"].array ?? []).compactMap(ModerationNotice.init)
    }

    public func suspended(now: Date = Date()) -> Bool { suspendedFlag || (suspendedUntil.map { $0 > now } ?? false) }
    public func publicPaused(now: Date = Date()) -> Bool {
        !suspended(now: now) && (publicPostsUntil.map { $0 > now } ?? false)
    }
}

/// What the check flagged in a blocked post: the text and/or media by index in the order they
/// were sent (`moderation.flagged`; each part checked on its own, only for blocked posts).
public struct ModerationFlagged: Equatable, Sendable {
    public var text: Bool
    public var media: [Int]
    public init(text: Bool, media: [Int] = []) { self.text = text; self.media = media }

    public init?(_ json: JSONValue) {
        guard json.object != nil else { return nil }
        text = json["text"].bool ?? false
        media = (json["media"].array ?? []).compactMap(\.int)
    }
}

public struct PostModeration: Equatable, Sendable {
    public var outcome: String?
    public var category: String?
    public var reason: String?
    public var violation: Bool?
    /// The account's standing (never shown in the composer: strikes are private, see Settings).
    public var strikes: ModerationStanding?
    /// The statement of reasons for a rejected post or edit.
    public var statement: ModerationStatement?
    /// What was flagged (nil from older servers).
    public var flagged: ModerationFlagged?
    /// Whether this rejected attempt added a strike (`attempt.strike`; never shown in the composer).
    public var attemptStrike: Bool?

    public init(outcome: String? = nil, category: String? = nil, reason: String? = nil, violation: Bool? = nil,
                strikes: ModerationStanding? = nil, statement: ModerationStatement? = nil,
                flagged: ModerationFlagged? = nil, attemptStrike: Bool? = nil) {
        self.outcome = outcome; self.category = category; self.reason = reason; self.violation = violation; self.strikes = strikes
        self.statement = statement; self.flagged = flagged; self.attemptStrike = attemptStrike
    }

    public init?(_ json: JSONValue) {
        guard json.object != nil else { return nil }
        outcome = json["outcome"].string
        category = json["category"].string
        reason = json["reason"].string
        violation = json["violation"].bool
        strikes = ModerationStanding(json["strikes"])
        statement = ModerationStatement(json["statement"])
        flagged = ModerationFlagged(json["flagged"])
        attemptStrike = json["attempt"]["strike"].bool
    }
}

public struct MediaUploadState: Equatable, Sendable {
    public enum Phase: String, Sendable { case waiting, uploading, uploaded, failed }
    public var phase: Phase
    /// Chunks sent / chunks of the file (1 MiB each).
    public var done: Int
    public var total: Int
    public var error: String?

    public init(phase: Phase, done: Int = 0, total: Int = 0, error: String? = nil) {
        self.phase = phase; self.done = done; self.total = total; self.error = error
    }

    /// Still on its way (the tile shows a bar).
    public var sending: Bool { phase == .waiting || phase == .uploading }
    public var share: Double { total > 0 ? Double(done) / Double(total) : 0 }
}

/// Where pressing Post has got to.
public enum PostingStage: Equatable, Sendable {
    case preparing
    case uploading(done: Int, total: Int, file: Int, files: Int)
    case checking
    case sending
    case done
}

/// A tile still being prepared on this device.
public struct PreparingShare: Equatable, Sendable {
    public var video: Bool
    public var progress: Double
    public init(video: Bool, progress: Double) { self.video = video; self.progress = progress }
}

public struct PostingBar: Equatable, Sendable {
    public var value: Int
    public var label: String
}

public enum ComposerCopy {
    public static let placeholder = "What’s on your mind?"
    public static let restored = "Your post wasn’t finished. It’s still here."
    public static let discardDraft = "Discard draft"
    public static let held = "Your post is waiting for review. Only you can see it until then."
    public static let editAndRetry = "Edit and try again"
    public static let discardPost = "Discard post"
    public static let guidelines = "Community Guidelines"
    public static let shared = "Post shared."
    public static let posting = "Posting…"
    public static let post = "Post"
    /// Upload-time AI check of a public draft's tile (docs/specs/posting.md "AI labels").
    public static let aiChecking = "Checking whether it is AI generated"
    public static let aiHint = "This looks AI-generated. It will be labelled as AI on your post."
    public static let guestDraft = "Create an account to share posts. Your draft stays here."
    /// Second line of the paused note (strikes stay private: only where the details are).
    public static let pausedSecond = "Met and Close friends posts work as usual. Details are in Settings → Account and profile → Moderation status."
    /// Second line of the suspended notice.
    public static let restrictionDetail = "You can still read posts and chat. Details are in Settings → Account and profile → Moderation status."
    public static let waiting = "Waiting…"
    public static let uploading = "Uploading…"
    public static let uploadPaused = "Upload paused"
    public static let selection = "Choose up to eight photos or one video per post."
    public static let tooManyPhotos = "Choose up to eight photos per post."

    /// Community Guidelines categories as the composer names them.
    public static let violationLabels: [String: String] = [
        "threat": "threat of violence",
        "hate": "hate or racism",
        "harassment": "harassment or bullying",
        "violence": "graphic violence",
        "sexual": "sexual content",
        "child_safety": "endangering a child",
        "self_harm": "encouraging self-harm",
        "disinformation": "false conspiracy claims",
        "toxic": "insulting or abusive content",
        "spam": "spam or advertising",
    ]
    public static let unknownViolation = "content that isn’t allowed"

    public static func violationLabel(_ category: String?) -> String {
        category.flatMap { violationLabels[$0] } ?? unknownViolation
    }

    public static func blockedHeading(_ moderation: PostModeration) -> String {
        "This post violates the community guidelines: \(violationLabel(moderation.category))"
    }

    /// "4 December 2026" (web `toLocaleDateString("en-GB", {day, month: long, year})`).
    public static func date(_ date: Date?, timeZone: TimeZone = .current) -> String {
        guard let date else { return "" }
        return SharedFormatters.string(date, .format("d MMMM yyyy"), locale: Locale(identifier: "en_GB"), timeZone: timeZone)
    }

    /// The composer's sentence while suspended ("" otherwise). Strikes stay private (owner decision,
    /// 30 Nov 2026): only when posting works again.
    public static func restriction(_ standing: ModerationStanding?, now: Date = Date(), timeZone: TimeZone = .current) -> String {
        guard let standing, standing.suspended(now: now) else { return "" }
        if standing.reviewPending {
            let notBefore = (standing.suspendedUntil.map { $0 > now } ?? false) ? ", not before \(date(standing.suspendedUntil, timeZone: timeZone))" : ""
            return "Posting is paused for your account. You can post again once a person has reviewed it\(notBefore)."
        }
        return "Posting is paused for your account. You can post again on \(date(standing.suspendedUntil, timeZone: timeZone))."
    }

    /// First line of the note under the audience choice while public posting is paused.
    public static func pausedFirst(_ standing: ModerationStanding?, timeZone: TimeZone = .current) -> String {
        "Public posting is paused for your account. You can post publicly again on \(date(standing?.publicPostsUntil, timeZone: timeZone))."
    }

    /// Pressing Post on an "Everyone" post while paused.
    public static func pausedError(_ standing: ModerationStanding?, timeZone: TimeZone = .current) -> String {
        "You can post publicly again on \(date(standing?.publicPostsUntil, timeZone: timeZone)). Choose Met or Close friends meanwhile."
    }

    /// The line under the blocked heading: what to change before posting again (web `blockedHint`).
    public static func blockedHint(media: Bool, text: Bool) -> String {
        if media && text { return "It wasn’t published. Change the highlighted text and remove the marked image, then post again." }
        if media { return "It wasn’t published. Remove the marked image and post again." }
        if text { return "It wasn’t published. Change the highlighted text and post again." }
        return "It wasn’t published. You can edit it and try again."
    }

    /// The note under flagged text: the bold sentence and the rest (web `data-flag-note="text"`).
    public static func textFlagNote(category: String?, reason: String) -> (heading: String, detail: String) {
        ("This text breaks the community guidelines: \(violationLabel(category)).", joined(reason, "Change it to post."))
    }

    /// The note under the marked images (web `data-flag-note="media"`).
    public static func mediaFlagNote(count: Int, category: String?, reason: String) -> (heading: String, detail: String) {
        ("\(count == 1 ? "The marked image breaks" : "The marked images break") the community guidelines: \(violationLabel(category)).",
         joined(reason, "Remove \(count == 1 ? "it" : "them") to post."))
    }

    /// The button on a flagged tile.
    public static func removeFlagged(video: Bool) -> String { video ? "Remove this video" : "Remove this image" }

    private static func joined(_ first: String, _ second: String) -> String {
        first.isEmpty ? second : "\(first) \(second)"
    }

    /// The sentence for a failed live post (web `failure`); "" when the restriction note says it.
    public static func failure(_ error: Error) -> String {
        let raw = (error as? CoreError)?.raw ?? String(describing: error)
        if raw.contains("public_posting_paused") {
            return "Public posting is paused for now. Choose Met or Close friends, or post publicly later. Your draft is still here."
        }
        if raw.contains("account_suspended") { return "" }
        if raw.contains("post_rate_limited") || raw.contains("429") {
            return "You’re posting a lot right now. Try again in a few minutes. Your draft is still here."
        }
        if raw.contains("upload") || raw.contains("media") {
            return "Couldn’t upload your media. Check your connection and press Post to try again."
        }
        return "Couldn’t share this post. Your draft is still here."
    }

    /// The error makes the composer reload the account's standing.
    public static func reloadsStanding(_ error: Error) -> Bool {
        let raw = (error as? CoreError)?.raw ?? String(describing: error)
        return raw.contains("account_suspended") || raw.contains("public_posting_paused")
    }

    public static func preparing(video: Bool) -> String { video ? "Preparing video…" : "Preparing photo…" }

    /// "Preparing video… 42%" on a tile.
    public static func tileLabel(_ label: String, share: Double) -> String {
        "\(label) \(percent(share))%"
    }

    public static func percent(_ share: Double) -> Int { Int((max(0, min(1, share)) * 100).rounded()) }

    /// The single bar shown while posting (web `postingBar`). `media` lists the attachments'
    /// kinds (true = video), `preparing` the tiles still being prepared.
    public static func postingBar(_ stage: PostingStage, preparing: [PreparingShare], media: [Bool]) -> PostingBar {
        let noun = media.contains(true) ? "video" : media.count > 1 ? "photos" : "photo"
        switch stage {
        case .preparing:
            let share = preparing.isEmpty ? 1 : preparing.reduce(0) { $0 + $1.progress } / Double(preparing.count)
            let kind = preparing.contains(where: \.video) ? "video" : "media"
            return PostingBar(value: Int((share * 10).rounded()), label: "Preparing \(kind)… \(Int((share * 100).rounded()))%")
        case .uploading(let done, let total, let file, let files):
            let share = total > 0 ? Double(done) / Double(total) : 0
            let which = files > 1 ? "\(noun == "photos" ? "photo" : noun) \(file) of \(files)" : noun
            return PostingBar(value: 10 + Int((share * 75).rounded()), label: "Uploading \(which)… \(Int((share * 100).rounded()))%")
        case .checking: return PostingBar(value: 90, label: "Publishing…")
        case .sending: return PostingBar(value: 90, label: "Sharing your post…")
        case .done: return PostingBar(value: 100, label: "Posted.")
        }
    }

    /// The system notification when a post finished while the app was in the background.
    public static let backgroundShared = "Your post is shared."
    public static let backgroundFailed = "Your post couldn’t be shared."
    public static let backgroundTaskTitle = "Sharing your post"
}
