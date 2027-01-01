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
    /// `post_hidden`, `comment_hidden` or `account_frozen`.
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
    public var isFreeze: Bool { kind == "account_frozen" }
}

/// The account is frozen for a verified threat until a person lifts it (web `AccountFreeze`).
public struct AccountFreeze: Equatable, Sendable {
    public var id: String
    public var category: String
    /// The one review request: nil (not asked yet), `open` or `rejected`.
    public var review: String?

    public init(id: String, category: String = "threat", review: String? = nil) {
        self.id = id; self.category = category; self.review = review
    }

    public init?(_ json: JSONValue) {
        guard let id = json["id"].text, !id.isEmpty else { return nil }
        self.init(id: id, category: json["category"].string ?? "threat", review: json["review"].string)
    }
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
    /// Frozen at once for a verified threat, with one review request (docs/specs/posting.md "Freeze").
    public var freeze: AccountFreeze?

    public init(activeStrikes: Int, strikes: [ModerationStrike] = [], publicPostsUntil: Date? = nil,
                suspendedUntil: Date? = nil, next: String = "warning", suspendedFlag: Bool = false,
                reviewPending: Bool = false, restrictions: [ModerationStatement] = [],
                nextStep: String? = nil, notices: [ModerationNotice] = [], freeze: AccountFreeze? = nil) {
        self.activeStrikes = activeStrikes; self.strikes = strikes; self.publicPostsUntil = publicPostsUntil
        self.suspendedUntil = suspendedUntil; self.next = next
        self.suspendedFlag = suspendedFlag; self.reviewPending = reviewPending; self.restrictions = restrictions
        self.nextStep = nextStep; self.notices = notices; self.freeze = freeze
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
        freeze = AccountFreeze(json["freeze"])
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
    public static var placeholder: String { L10n.Composer.placeholder }
    public static var restored: String { L10n.Composer.restored }
    public static var discardDraft: String { L10n.Composer.discardDraft }
    public static var held: String { L10n.Composer.held }
    public static var editAndRetry: String { L10n.Composer.editTryAgain }
    public static var discardPost: String { L10n.Composer.discardPost }
    public static var guidelines: String { L10n.Composer.communityGuidelines }
    public static var shared: String { L10n.Composer.shared }
    public static var posting: String { L10n.Composer.posting }
    public static var post: String { L10n.Composer.post }
    public static var aiChecking: String { L10n.Composer.a11yCheckingAi }
    public static var aiHint: String { L10n.Composer.aiLooksGenerated }
    public static var guestDraft: String { L10n.Composer.errorGuest }
    public static var pausedSecond: String { L10n.Composer.publicPausedPrivateOk }
    public static var restrictionDetail: String { L10n.Composer.restrictionDetails }
    public static var waiting: String { L10n.Composer.tileWaiting }
    public static var uploading: String { L10n.Composer.tileUploading }
    public static var uploadPaused: String { L10n.Composer.uploadPaused }
    public static var selection: String { L10n.Composer.tooManyMixed }
    public static var tooManyPhotos: String { L10n.Composer.tooManyPhotos }

    /// Community Guidelines categories (lowercase, they complete a sentence); web moderation-copy.ts.
    public static var violationLabels: [String: String] {
        [
            "threat": L10n.Moderation.categoryThreat,
            "hate": L10n.Moderation.categoryHate,
            "harassment": L10n.Moderation.categoryHarassment,
            "violence": L10n.Moderation.categoryViolence,
            "sexual": L10n.Moderation.categorySexual,
            "child_safety": L10n.Moderation.categoryChildSafety,
            "self_harm": L10n.Moderation.categorySelfHarm,
            "disinformation": L10n.Moderation.categoryDisinformation,
            "toxic": L10n.Moderation.categoryToxic,
            "spam": L10n.Moderation.categorySpam,
        ]
    }
    public static var unknownViolation: String { L10n.Moderation.categoryOther }

    public static func violationLabel(_ category: String?) -> String {
        category.flatMap { violationLabels[$0] } ?? unknownViolation
    }

    public static func blockedHeading(_ moderation: PostModeration) -> String {
        L10n.Composer.violates(category: violationLabel(moderation.category))
    }

    /// "11 December 2026" in the UI language (English keeps the day-month order; web `longDate`).
    public static func date(_ date: Date?, timeZone: TimeZone = .current, withYear: Bool = true) -> String {
        guard let date else { return "" }
        return SharedFormatters.string(date, .template(withYear ? "dMMMMyyyy" : "dMMMM"),
                                       locale: L10n.language == "en" ? Locale(identifier: "en_GB") : L10n.locale, timeZone: timeZone)
    }

    public static func restriction(_ standing: ModerationStanding?, now: Date = Date(), timeZone: TimeZone = .current) -> String {
        guard let standing, standing.suspended(now: now) else { return "" }
        if standing.freeze != nil { return L10n.Composer.restrictionReview }
        if standing.reviewPending {
            return (standing.suspendedUntil.map { $0 > now } ?? false)
                ? L10n.Composer.restrictionReviewNotBefore(date: date(standing.suspendedUntil, timeZone: timeZone))
                : L10n.Composer.restrictionReview
        }
        return L10n.Composer.restrictionUntil(date: date(standing.suspendedUntil, timeZone: timeZone))
    }

    public static func pausedFirst(_ standing: ModerationStanding?, timeZone: TimeZone = .current) -> String {
        L10n.Composer.publicPaused(date: date(standing?.publicPostsUntil, timeZone: timeZone))
    }

    /// Public posts wait for one connection in person by a scanned code.
    public static var needsMeeting: String { L10n.Composer.needsMeeting }
    public static var needsMeetingDetails: String { L10n.Composer.needsMeetingDetails }

    public static func pausedDetails(_ standing: ModerationStanding?, timeZone: TimeZone = .current) -> String {
        L10n.Composer.publicPausedDetails(date: date(standing?.publicPostsUntil, timeZone: timeZone))
    }

    public static func pausedError(_ standing: ModerationStanding?, timeZone: TimeZone = .current) -> String {
        L10n.Composer.errorPublicPausedUntil(date: date(standing?.publicPostsUntil, timeZone: timeZone))
    }

    public static func blockedHint(media: Bool, text: Bool) -> String {
        if media && text { return L10n.Composer.blockedHintBoth }
        if media { return L10n.Composer.blockedHintMedia }
        if text { return L10n.Composer.blockedHintText }
        return L10n.Composer.blockedHint
    }

    public static func textFlagNote(category: String?, reason: String) -> (heading: String, detail: String) {
        (L10n.Composer.textFlagged(category: violationLabel(category)), joined(reason, L10n.Composer.textFlaggedFix))
    }

    public static func mediaFlagNote(count: Int, category: String?, reason: String) -> (heading: String, detail: String) {
        (L10n.Composer.mediaFlagged(count: count, category: violationLabel(category)),
         joined(reason, L10n.Composer.mediaFlaggedFix(count: count)))
    }

    public static func removeFlagged(video: Bool) -> String { video ? L10n.Composer.removeFlaggedVideo : L10n.Composer.removeFlaggedImage }

    private static func joined(_ first: String, _ second: String) -> String {
        first.isEmpty ? second : "\(first) \(second)" // i18n-ignore: joins two messages
    }

    public static func failure(_ error: Error) -> String {
        let raw = (error as? CoreError)?.raw ?? String(describing: error)
        if raw.contains("public_posting_paused") { return L10n.Composer.errorPublicPaused }
        if raw.contains("public_needs_meeting") { return L10n.Errors.publicNeedsMeeting }
        if raw.contains("account_suspended") { return "" }
        if raw.contains("plan_required") { return L10n.Errors.planRequired }
        if raw.contains("quota_storage") { return L10n.Errors.quotaStorage }
        if raw.contains("post_rate_limited") || raw.contains("429") { return L10n.Composer.errorRateLimited }
        if raw.contains("upload") || raw.contains("media") { return L10n.Composer.errorUpload }
        return L10n.Composer.errorShare
    }

    public static func reloadsStanding(_ error: Error) -> Bool {
        let raw = (error as? CoreError)?.raw ?? String(describing: error)
        return raw.contains("account_suspended") || raw.contains("public_posting_paused")
    }

    public static func preparing(video: Bool) -> String { video ? L10n.Composer.preparingVideo : L10n.Composer.preparingPhoto }

    public static func tileLabel(_ label: String, share: Double) -> String {
        let value = String(percent(share))
        return L10n.Composer.tileProgress(label: label, percent: value)
    }

    public static func percent(_ share: Double) -> Int { Int((max(0, min(1, share)) * 100).rounded()) }

    public static func postingBar(_ stage: PostingStage, preparing: [PreparingShare], media: [Bool], scheduling: Bool = false) -> PostingBar {
        let video = media.contains(true)
        switch stage {
        case .preparing:
            let share = preparing.isEmpty ? 1 : preparing.reduce(0) { $0 + $1.progress } / Double(preparing.count)
            let percent = String(Int((share * 100).rounded()))
            let label = preparing.contains(where: \.video) ? L10n.Composer.barPreparingVideo(percent: percent) : L10n.Composer.barPreparingMedia(percent: percent)
            return PostingBar(value: Int((share * 10).rounded()), label: label)
        case .uploading(let done, let total, let file, let files):
            let share = total > 0 ? Double(done) / Double(total) : 0
            let percent = String(Int((share * 100).rounded()))
            let label: String
            if files > 1 {
                label = video
                    ? L10n.Composer.barUploadingVideoOf(file: String(file), files: String(files), percent: percent)
                    : L10n.Composer.barUploadingPhotoOf(file: String(file), files: String(files), percent: percent)
            } else {
                label = video ? L10n.Composer.barUploadingVideo(percent: percent)
                    : media.count > 1 ? L10n.Composer.barUploadingPhotos(percent: percent) : L10n.Composer.barUploadingPhoto(percent: percent)
            }
            return PostingBar(value: 10 + Int((share * 75).rounded()), label: label)
        // A scheduled post says so instead of sharing or publishing (owner, build 14).
        case .checking: return PostingBar(value: 90, label: scheduling ? L10n.Composer.barScheduling : L10n.Composer.barPublishing)
        case .sending: return PostingBar(value: 90, label: scheduling ? L10n.Composer.barScheduling : L10n.Composer.barSharing)
        case .done: return PostingBar(value: 100, label: L10n.Composer.barPosted)
        }
    }

    public static var backgroundShared: String { L10n.Composer.backgroundShared }
    public static var backgroundFailed: String { L10n.Composer.backgroundFailed }
    public static var backgroundTaskTitle: String { L10n.Composer.backgroundTaskTitle }
    public static var backgroundTaskScheduling: String { L10n.Composer.backgroundTaskScheduling }
    public static var scheduling: String { L10n.Composer.scheduling }

    /// After scheduling (owner, build 14): "Scheduled for today at 19:30", tomorrow, or the date
    /// (web `scheduledFor` in post-schedule-copy.ts).
    public static func scheduledFor(_ date: Date, now: Date = Date(), calendar: Calendar = .current, locale: Locale = .current) -> String {
        let time = date.formatted(Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, calendar: calendar, timeZone: calendar.timeZone)
            .hour(.twoDigits(amPM: .abbreviated)).minute(.twoDigits)) // "09:00", like the web
        if calendar.isDate(date, inSameDayAs: now) { return L10n.Composer.scheduledToday(time: time) }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return L10n.Composer.scheduledTomorrow(time: time)
        }
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        var day = Date.FormatStyle(date: .omitted, time: .omitted, locale: locale, calendar: calendar, timeZone: calendar.timeZone).weekday(.abbreviated).day().month(.abbreviated)
        if !sameYear { day = day.year() }
        return L10n.Composer.scheduledOn(date: date.formatted(day), time: time)
    }
}
