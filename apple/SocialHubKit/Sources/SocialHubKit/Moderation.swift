// The moderation UI's data and wording (docs/specs/posting.md "Strikes", "Reports", "Editing",
// "Comments", "Paid partnership"): statements of reasons, the report sheet's categories and
// answers, edit and comment results, the plain-text rule for links in comments, the edited mark,
// blocked people, and the fixture demo's stand-in for the server's check (a few fixed phrases,
// answers per post version and strikes on this device). The live app gets every decision from
// the server through the shared core (LiveModeration.swift); nothing here decides for it.
//
// Web counterparts: frontend/src/lib/components/StatementOfReasons.tsx (CATEGORY_LABELS,
// decided, appealState), ReportSheet.tsx (REPORT_CATEGORIES and copy), PostEditDialog.tsx,
// PostComments.tsx (CommentText, LINK), PostCard.tsx (edited mark, paid partnership),
// PostComposer.tsx (suspended notice, paid question), frontend/src/lib/demo-moderation.ts,
// frontend/src/lib/blocks.ts, frontend/src/lib/legal/LegalDocument.tsx (slug, GUIDELINE_SECTIONS),
// frontend/src/lib/types.ts (ModerationStatement), frontend/src/lib/backend/types.ts
// (ReportAnswer, EditResult, ReplyResult, ModerationStrike)
import Foundation

// MARK: Statement of reasons

/// How to appeal a decision (`route` only when the app can send the appeal itself).
public struct ModerationAppealInfo: Codable, Hashable, Sendable {
    public var route: String?
    public var how: String
    public init(route: String? = nil, how: String) { self.route = route; self.how = how }
}

/// A statement of reasons (strikes.rs `statement`): what was decided, why, that it was automatic,
/// and how to appeal. Shown only to the person it is about.
public struct ModerationStatement: Codable, Hashable, Sendable {
    /// removed, not_published, held, strike, public_pause, suspended, …
    public var decision: String
    public var category: String
    public var reason: String
    /// `/legal/guidelines#<category>`.
    public var guideline: String
    public var automated: Bool
    public var automatedNote: String?
    public var appeal: ModerationAppealInfo?

    enum CodingKeys: String, CodingKey {
        case decision, category, reason, guideline, automated, appeal
        case automatedNote = "automated_note"
    }

    public init(decision: String, category: String, reason: String, guideline: String, automated: Bool,
                automatedNote: String? = nil, appeal: ModerationAppealInfo? = nil) {
        self.decision = decision; self.category = category; self.reason = reason; self.guideline = guideline
        self.automated = automated; self.automatedNote = automatedNote; self.appeal = appeal
    }

    public init?(_ json: JSONValue) {
        guard json.object != nil, let decision = json["decision"].string else { return nil }
        self.decision = decision
        category = json["category"].string ?? ""
        reason = json["reason"].string ?? ""
        guideline = json["guideline"].string ?? ""
        automated = json["automated"].bool ?? true
        automatedNote = json["automated_note"].string
        appeal = json["appeal"]["how"].string.map { ModerationAppealInfo(route: json["appeal"]["route"].string, how: $0) }
    }

    /// The category to name, or "" (none / account restrictions).
    public var shownCategory: String { category == "none" ? "" : category }
}

/// The appeal against an own post's removal (web `appeal`).
public struct PostAppeal: Codable, Hashable, Sendable {
    public var id: String?
    /// pending, upheld, rejected
    public var status: String
    /// When a person decided it (never who; the server's moderator audit log keeps that).
    public var decidedAt: Date?
    public init(id: String? = nil, status: String, decidedAt: Date? = nil) {
        self.id = id; self.status = status; self.decidedAt = decidedAt
    }
}

/// What a statement is about (wording only).
public enum StatementNoun: String, Sendable { case post, comment, edit, account }

/// The statement of reasons' wording (web StatementOfReasons.tsx), exact strings.
public enum StatementCopy {
    /// Guideline categories in plain words (web `CATEGORY_LABELS`).
    public static var categoryLabels: [String: String] {
        [
            "harassment": L10n.Moderation.labelHarassment,
            "hate": L10n.Moderation.labelHate,
            "violence": L10n.Moderation.labelViolence,
            "threat": L10n.Moderation.labelThreat,
            "sexual": L10n.Moderation.labelSexual,
            "child_safety": L10n.Moderation.labelChildSafety,
            "sextortion": L10n.Moderation.labelSextortion,
            "intimate_image": L10n.Moderation.labelIntimateImage,
            "fake_image": L10n.Moderation.labelFakeImage,
            "impersonation": L10n.Moderation.labelImpersonation,
            "self_harm": L10n.Moderation.labelSelfHarm,
            "disinformation": L10n.Moderation.labelDisinformation,
            "toxic": L10n.Moderation.labelToxic,
            "illegal": L10n.Moderation.labelIllegal,
            "spam": L10n.Moderation.labelSpam,
            "other": L10n.Moderation.labelOther,
        ]
    }
    public static var fallbackCategory: String { L10n.Moderation.labelGuidelines }
    public static var region: String { L10n.Moderation.a11yWhy }
    public static var why: String { L10n.Moderation.why }
    public static var howDecided: String { L10n.Moderation.howDecided }
    public static var mistake: String { L10n.Moderation.ifMistake }
    public static var appeal: String { L10n.Moderation.appeal }
    public static var sending: String { L10n.Moderation.sending }
    public static var sent: String { L10n.Moderation.appealSent }
    public static var automatedFallback: String { L10n.Moderation.decidedAutomatically }
    public static var personDecided: String { L10n.Moderation.decidedByPerson }

    public static func categoryLabel(_ category: String?) -> String {
        guard let category, let label = categoryLabels[category] else { return fallbackCategory }
        return label
    }

    /// The bold first line (web `decided`).
    public static func decided(_ statement: ModerationStatement, noun: StatementNoun) -> String {
        switch statement.decision {
        case "removed": return noun == .comment ? L10n.Moderation.decidedRemovedComment : L10n.Moderation.decidedRemovedPost
        case "not_published":
            return noun == .edit ? L10n.Moderation.decidedEditNotPublished
                : noun == .comment ? L10n.Moderation.decidedCommentNotPublished
                : L10n.Moderation.decidedPostNotPublished
        case "held":
            return noun == .edit ? L10n.Moderation.decidedEditHeld : L10n.Moderation.decidedHeld
        case "strike": return L10n.Moderation.decidedStrike
        case "public_pause": return L10n.Moderation.decidedPublicPause
        case "suspended": return L10n.Moderation.decidedSuspended
        default: return L10n.Moderation.decidedOther
        }
    }

    /// "Harassment or bullying. It looks like … " before the guideline link ("" without either).
    public static func why(_ statement: ModerationStatement) -> String {
        let category = statement.shownCategory
        var text = ""
        if !category.isEmpty { text += L10n.Moderation.categorySentence(category: categoryLabel(category)) + " " }
        if !statement.reason.isEmpty { text += statement.reason + " " }
        return text
    }

    /// Whether the "Why" row is shown.
    public static func hasWhy(_ statement: ModerationStatement) -> Bool {
        !statement.shownCategory.isEmpty || !statement.reason.isEmpty
    }

    /// "Read the guideline: Harassment or bullying" (or just "Read the guideline").
    public static func guidelineLink(_ statement: ModerationStatement) -> String {
        let category = statement.shownCategory
        return category.isEmpty ? L10n.Moderation.readGuideline : L10n.Moderation.readGuidelineNamed(category: categoryLabel(category))
    }

    /// The guideline section the link opens (a category, or "rules").
    public static func guidelineSection(_ statement: ModerationStatement) -> String {
        statement.shownCategory.isEmpty ? "rules" : statement.shownCategory
    }

    public static func howItWasDecided(_ statement: ModerationStatement) -> String {
        statement.automatedNote ?? (statement.automated ? automatedFallback : personDecided)
    }

    /// The appeal's state in words (web `appealState`); with the decision date, "A person
    /// reviewed your appeal on 7 December 2026 …" (never who decided).
    public static func appealState(_ status: String, decidedAt: Date? = nil) -> String {
        let date = decidedAt.map { appealDate($0) }
        switch status {
        case "upheld": return date.map { L10n.Moderation.appealAcceptedOn(date: $0) } ?? L10n.Moderation.appealAccepted
        case "rejected": return date.map { L10n.Moderation.appealRejectedOn(date: $0) } ?? L10n.Moderation.appealRejected
        default: return L10n.Moderation.appealPending
        }
    }

    /// "7 December 2026" in the UI language (web `longDate`).
    public static func appealDate(_ date: Date, timeZone: TimeZone = .current) -> String {
        ComposerCopy.date(date, timeZone: timeZone)
    }

    /// The Appeal button is offered (the app can send it, nothing sent yet).
    public static func appealable(_ statement: ModerationStatement, canAppeal: Bool, sent: String?) -> Bool {
        canAppeal && statement.appeal?.route != nil && sent == nil
    }

    public static func appealFailure(_ error: Error) -> String {
        let raw = (error as? CoreError)?.raw ?? String(describing: error)
        return raw.contains("429") || raw.contains("rate") ? L10n.Moderation.appealRateLimited : L10n.Moderation.appealError
    }
}

// MARK: Reports

/// Report categories (the DSA reason; docs/specs/posting.md "Reports"), in the sheet's order.
/// The priority reasons follow "Sexual content"; impersonation is reported on the profile.
public enum ReportCategory: String, CaseIterable, Sendable {
    case harassment, hate, threat, violence, sexual
    case intimateImage = "intimate_image"
    case sextortion
    case fakeImage = "fake_image"
    case childSafety = "child_safety"
    case spam, other

    /// A person reviews these first; the check never dismisses them.
    public var isPriority: Bool { self == .threat || self == .hate || PriorityReasons.all.contains(rawValue) }

    public var label: String {
        switch self {
        case .harassment: L10n.Moderation.categoryHarassmentShort
        case .hate: L10n.Moderation.categoryHateShort
        case .threat: L10n.Moderation.reasonThreat
        case .violence: L10n.Moderation.categoryViolenceShort
        case .sexual: L10n.Moderation.categorySexualShort
        case .intimateImage: L10n.Moderation.reasonIntimateImage
        case .sextortion: L10n.Moderation.reasonSextortion
        case .fakeImage: L10n.Moderation.reasonFakeImage
        case .childSafety: L10n.Moderation.reasonChildSafety
        case .spam: L10n.Moderation.categorySpamShort
        case .other: L10n.Moderation.categoryOtherShort
        }
    }
}

/// The immediate answer to a report of a post or comment (`report` with a category).
public struct ReportAnswer: Codable, Hashable, Sendable {
    public enum Result: String, Codable, Sendable { case removed, allowed, review, unavailable }
    public var id: String
    public var result: Result
    public var category: String?
    public var reason: String?
    /// The same version was checked before: this is that answer (no new check).
    public var stored: Bool
    public var hidden: Bool
    public var reportedAt: Date?

    public init(id: String, result: Result, category: String? = nil, reason: String? = nil, stored: Bool = false, hidden: Bool = false, reportedAt: Date? = nil) {
        self.id = id; self.result = result; self.category = category; self.reason = reason; self.stored = stored; self.hidden = hidden; self.reportedAt = reportedAt
    }

    public init?(_ json: JSONValue) {
        guard let raw = json["result"].string else { return nil }
        id = json["id"].text ?? ""
        result = Result(rawValue: raw) ?? .unavailable
        category = json["category"].string
        reason = json["reason"].string
        stored = json["stored"].bool ?? false
        hidden = json["hidden"].bool ?? false
        reportedAt = json["reported_at"].string.flatMap(SharedFormatters.parseISO)
    }
}

public enum ReportNoun: String, Sendable {
    case post, comment
    public var capitalized: String { self == .post ? "Post" : "Comment" } // i18n-ignore: identifier-style name, not shown
}

/// The report sheet's wording (web ReportSheet.tsx), exact strings.
public enum ReportSheetCopy {
    public static var checking: String { L10n.Moderation.checking }
    public static var guidelines: String { L10n.Composer.communityGuidelines }
    public static var close: String { L10n.Common.close }
    public static var done: String { L10n.Common.done }
    public static var cancel: String { L10n.Common.cancel }
    public static var block: String { L10n.Moderation.block }
    public static var requestReview: String { L10n.Moderation.requestReview }
    public static var reviewRequested: String { L10n.Moderation.reviewRequested }
    public static var sending: String { L10n.Moderation.sending }
    public static var reviewSent: String { L10n.Moderation.reviewSent }
    public static var reviewFailed: String { L10n.Moderation.reviewFailed }
    public static var actionsLabel: String { L10n.Moderation.a11yWhatYouCanDo }

    public static func label(_ noun: ReportNoun) -> String { noun == .post ? L10n.Moderation.reportPost : L10n.Moderation.reportComment }

    public static func title(_ answer: ReportAnswer?, noun: ReportNoun) -> String {
        guard let answer else { return label(noun) }
        switch answer.result {
        case .removed: return L10n.Moderation.reportRemovedTitle
        case .allowed: return noun == .post ? L10n.Moderation.reportAllowedPost : L10n.Moderation.reportAllowedComment
        default: return L10n.Moderation.reportReviewTitle
        }
    }

    public static func hint(_ noun: ReportNoun) -> String { noun == .post ? L10n.Moderation.reportHintPost : L10n.Moderation.reportHintComment }

    /// The note under the categories, before the "Community Guidelines" link.
    public static func note(encrypted: Bool, noun: ReportNoun, author: String) -> String {
        let first = encrypted
            ? (noun == .post ? L10n.Moderation.reportEncryptedPostSheet : L10n.Moderation.reportEncryptedCommentSheet) + " "
            : ""
        return first + L10n.Moderation.reportNotTold(name: author) + " "
    }

    /// A category label inside a sentence: lowercase, except in German (web `inSentence`).
    public static func inSentence(_ label: String) -> String { L10n.language == "de" ? label : label.lowercased() }

    public static func answer(_ answer: ReportAnswer) -> String {
        switch answer.result {
        case .removed:
            guard let category = answer.category, !category.isEmpty else { return L10n.Moderation.reportRemoved }
            let label = inSentence(StatementCopy.categoryLabel(category))
            return L10n.Moderation.reportRemovedCategory(category: label)
        case .allowed: return L10n.Moderation.reportAllowed
        default: return L10n.Moderation.reportPending
        }
    }

    public static func stored(_ noun: ReportNoun) -> String { noun == .post ? L10n.Moderation.reportStoredPost : L10n.Moderation.reportStoredComment }

    /// "Hide this post" / "Post hidden": offered unless it was removed.
    public static func hide(_ noun: ReportNoun, hidden: Bool) -> String {
        hidden ? (noun == .post ? L10n.Moderation.postHidden : L10n.Moderation.commentHidden)
            : (noun == .post ? L10n.Moderation.hidePost : L10n.Moderation.hideComment)
    }
    public static func offersHide(_ answer: ReportAnswer) -> Bool { answer.result != .removed }
    /// Human review: offered when the check decided (removed or allowed), not when a person already will.
    public static func offersReview(_ answer: ReportAnswer) -> Bool {
        !answer.id.isEmpty && (answer.result == .removed || answer.result == .allowed)
    }

    public static func blockButton(_ author: String, blocked: Bool) -> String { blocked ? L10n.Moderation.personBlocked(name: author) : L10n.Moderation.blockPerson(name: author) }
    public static func blockQuestion(_ author: String) -> String { L10n.Moderation.blockQuestion(name: author) }
    public static func blockConfirm(_ author: String) -> String { L10n.Moderation.blockConfirm(name: author) }
    public static func blockedStatus(_ author: String) -> String { L10n.Moderation.personIsBlocked(name: author) }

    public static func failure(_ error: Error) -> String {
        let raw = (error as? CoreError)?.raw ?? String(describing: error)
        return raw.contains("429") || raw.contains("rate") ? L10n.Moderation.reportRateLimited : L10n.Moderation.reportError
    }

    /// The reported item leaves this account's lists when the sheet closes (hidden, removed or blocked).
    public static func gone(answer: ReportAnswer?, hidden: Bool, blocked: Bool) -> Bool {
        hidden || blocked || answer?.result == .removed
    }
}

// MARK: Editing

/// What `post_edit` answers: `applied: false` keeps the previous version.
public struct EditResult: Hashable, Sendable {
    public var status: String
    public var applied: Bool
    public var revision: Int?
    public var statement: ModerationStatement?

    public init(status: String, applied: Bool, revision: Int? = nil, statement: ModerationStatement? = nil) {
        self.status = status; self.applied = applied; self.revision = revision; self.statement = statement
    }

    public init(_ json: JSONValue) {
        status = json["status"].text ?? "published"
        applied = json["applied"].bool ?? (status == "published")
        revision = json["revision"].int
        statement = ModerationStatement(json["moderation"]["statement"]) ?? ModerationStatement(json["statement"])
    }

    public var held: Bool { !applied && status == "held" }
}

/// Edit post's wording (web PostEditDialog.tsx), exact strings.
public enum EditCopy {
    public static var title: String { L10n.Posts.editTitle }
    public static var textLabel: String { L10n.Posts.editTextLabel }
    public static var menuItem: String { L10n.Posts.editTitle }
    public static var noPlace: String { L10n.Posts.editNoPlace }
    public static var addPlace: String { L10n.Posts.editAddPlace }
    public static var changePlace: String { L10n.Posts.editChangePlace }
    public static var removePlace: String { L10n.Posts.editRemovePlace }
    public static var placeGroup: String { L10n.Posts.editPlaceGroup }
    public static var cancel: String { L10n.Common.cancel }
    public static var save: String { L10n.Common.save }
    public static var saving: String { L10n.Posts.saving }
    public static var checking: String { L10n.Posts.checking }
    public static var held: String { L10n.Posts.editHeld }
    public static var notPublished: String { L10n.Posts.editNotPublished }
    public static var updated: String { L10n.Posts.editUpdated }

    public static func disclosure(public isPublic: Bool) -> String {
        isPublic ? L10n.Posts.editDisclosurePublic : L10n.Posts.editDisclosurePrivate
    }

    public static func failure(_ error: Error) -> String {
        let raw = (error as? CoreError)?.raw ?? String(describing: error)
        if raw.contains("post_edit_window_expired") { return L10n.Posts.editWindowExpired }
        if raw.contains("post_edit_engagement_locked") { return L10n.Posts.editEngagementLocked }
        if raw.contains("post_edit_changes_meaning") { return L10n.Posts.editChangesMeaning }
        if raw.contains("moderation_unavailable") || raw.contains("post_edit_meaning_unavailable") || raw.contains("503") { return L10n.Posts.editUnavailable }
        if raw.contains("rate_limited") || raw.contains("429") { return L10n.Posts.editRateLimited }
        if raw.contains("account_suspended") { return L10n.Posts.editSuspended }
        return L10n.Posts.editError
    }

    /// "2,050 / 2,200" past 2,000 characters (web `post-edit-count`), nil below.
    public static func count(_ text: String) -> String? {
        let count = PostTextLimit.characters(text)
        guard count > PostTextLimit.limit - 200 else { return nil }
        return L10n.Posts.editCount(count: L10nFormat.number(count), limit: L10nFormat.number(PostTextLimit.limit))
    }

    /// Save is possible: something changed, not empty (media count), within the limit.
    public static func canSave(text: String, location: PostLocation?, post: Post, saving: Bool) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let changed = trimmed != post.text || location != post.location
        let hasMedia = post.image != nil || post.video != nil || !(post.attachments ?? []).isEmpty || (post.mediaCount ?? 0) > 0
        return !saving && changed && (!trimmed.isEmpty || hasMedia) && !PostTextLimit.isOver(text)
    }
}

/// "· edited" with its tooltip (web PostCard `post-edited` title, en-GB with day, short month,
/// year, hour and minute: "Edited 30 Nov 2026, 09:12").
public enum EditedMark {
    public static var text: String { L10n.Posts.editedMark }

    /// A date in the UI language; English keeps British day-month order (web `dayFirstDate`).
    static func dayFirst(_ date: Date, template: String, timeZone: TimeZone) -> String {
        SharedFormatters.string(date, .template(template), locale: L10n.language == "en" ? Locale(identifier: "en_GB") : L10n.locale,
                                timeZone: timeZone)
    }

    public static func title(_ date: Date, timeZone: TimeZone = .current) -> String {
        // Day and time joined by a comma like the web (newer ICU data would put "at" between them).
        L10n.Posts.editedAt(date: "\(dayFirst(date, template: "dMMMyyyy", timeZone: timeZone)), \(dayFirst(date, template: "HHmm", timeZone: timeZone))")
    }

    /// Comments (web `dayFirstDate` with 2-digit day/month and seconds: "30/11/2026, 09:12:00").
    public static func commentTitle(_ date: Date, timeZone: TimeZone = .current) -> String {
        L10n.Posts.commentEditedAt(date: dayFirst(date, template: "ddMMyyyyHHmmss", timeZone: timeZone))
    }
}

// MARK: Comments

/// A comment sent: public ones are checked before they appear.
public struct ReplyResult: Hashable, Sendable {
    public var id: String
    /// published, pending_moderation, held, blocked
    public var status: String
    public var statement: ModerationStatement?

    public init(id: String, status: String = "published", statement: ModerationStatement? = nil) {
        self.id = id; self.status = status; self.statement = statement
    }

    public init(_ json: JSONValue) {
        id = json["id"].text ?? ""
        status = json["status"].text ?? "published"
        statement = ModerationStatement(json["moderation"]["statement"])
    }
}

/// A comment sent from this device that isn't in the list (yet): being checked, held or stopped.
public struct LocalComment: Hashable, Identifiable, Sendable {
    public enum State: String, Sendable { case pending, held, blocked }
    public var comment: Comment
    public var state: State
    public var statement: ModerationStatement?
    public var id: String { comment.id }

    public init(comment: Comment, state: State, statement: ModerationStatement? = nil) {
        self.comment = comment; self.state = state; self.statement = statement
    }

    /// The local entries after `reply` answered for `pendingId` (web PostComments `send`).
    public static func settle(_ list: [LocalComment], pendingId: String, result: ReplyResult) -> [LocalComment] {
        var rest = list.filter { $0.id != pendingId }
        guard let pending = list.first(where: { $0.id == pendingId }) else {
            return rest
        }
        var settled = pending
        settled.comment.id = result.id.isEmpty ? pendingId : result.id
        switch result.status {
        case "blocked":
            settled.state = .blocked
            settled.statement = result.statement
            rest.append(settled)
        case "held", "pending_moderation":
            settled.state = .held
            rest.append(settled)
        default: break
        }
        return rest
    }
}

/// The comments' wording (web PostComments.tsx), exact strings.
public enum CommentCopy {
    public static var report: String { L10n.Posts.reportComment }
    public static var delete: String { L10n.Posts.deleteComment }
    public static var deleteTitle: String { L10n.Posts.deleteCommentTitle }
    public static var keep: String { L10n.Posts.keepComment }
    public static var deleting: String { L10n.Posts.deleting }
    public static var deleted: String { L10n.Posts.commentDeleted }
    public static var deleteFailed: String { L10n.Posts.commentDeleteError }
    public static var checking: String { L10n.Posts.commentChecking }
    public static var held: String { L10n.Posts.commentHeld }
    public static var notPublished: String { L10n.Posts.commentNotPublished }
    public static var dismiss: String { L10n.Posts.dismiss }
    public static var plainLinkHint: String { L10n.Posts.commentPlainLinkHint }

    public static func options(_ author: String) -> String { L10n.Posts.a11yCommentOptions(name: author) }

    public static func deleteBody(own: Bool, author: String) -> String {
        own ? L10n.Posts.deleteCommentOwn : L10n.Posts.deleteCommentOther(name: author)
    }

    public static func failure(_ error: Error) -> String {
        let raw = (error as? CoreError)?.raw ?? String(describing: error)
        if raw.contains("rate_limited") || raw.contains("429") { return L10n.Posts.commentRateLimited }
        if raw.contains("account_suspended") { return L10n.Posts.commentSuspended }
        return CoreErrors.message(error)
    }

    /// The comment is yours (live: your id; demo: your id, or your name on an old comment).
    public static func isOwn(_ comment: Comment, meId: String, meName: String) -> Bool {
        comment.authorId == meId || comment.authorId == "me" || (comment.authorId == nil && comment.author == meName)
    }

    /// Report (others' comments) and Delete (the post's author any, a commenter their own).
    public static func actions(own: Bool, ownPost: Bool) -> [String] {
        var items: [String] = []
        if !own { items.append("report") }
        if ownPost || own { items.append("delete") }
        return items
    }
}

/// Links in a comment (web PostComments `CommentText`): `https://…`, `www.…` or a bare
/// `name.tld/…`; from people who have met the post's author they open, from everyone else they
/// stay plain, non-clickable text.
public enum CommentLinks {
    public struct Segment: Hashable, Sendable {
        public var text: String
        /// The address to open (`https://` added to bare ones); nil for plain text.
        public var url: URL?
        public var isLink: Bool
    }

    private static let pattern = try? NSRegularExpression(
        pattern: #"\b((?:https?://|www\.)[^\s<>]+|[a-z0-9-]+(?:\.[a-z0-9-]+)*\.[a-z]{2,}/[^\s<>]*)"#,
        options: [.caseInsensitive])

    /// Links open only for comments from people who have met the post's author (absent: met).
    public static func opens(_ comment: Comment) -> Bool { comment.metAuthor != false }

    public static func segments(_ text: String) -> [Segment] {
        guard let pattern else { return [Segment(text: text, url: nil, isLink: false)] }
        var out: [Segment] = []
        var last = text.startIndex
        for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let range = Range(match.range, in: text) else { continue }
            var url = String(text[range])
            // Sentence punctuation after a link is not part of it.
            while let tail = url.last, ".,;:!?)".contains(tail) { url.removeLast() }
            guard !url.isEmpty else { continue }
            if range.lowerBound > last { out.append(Segment(text: String(text[last..<range.lowerBound]), url: nil, isLink: false)) }
            let lower = url.lowercased()
            let href = lower.hasPrefix("http://") || lower.hasPrefix("https://") ? url : "https://\(url)"
            out.append(Segment(text: url, url: URL(string: href), isLink: true))
            last = text.index(range.lowerBound, offsetBy: url.count)
        }
        if last < text.endIndex { out.append(Segment(text: String(text[last...]), url: nil, isLink: false)) }
        return out
    }
}

// MARK: Paid partnership

/// Paid partnership wording (web PostCard.tsx and PostComposer.tsx), exact strings.
public enum PaidPartnershipCopy {
    public static var label: String { L10n.Posts.paidLabel }
    public static var mark: String { L10n.Posts.paidMark }
    public static var remove: String { L10n.Posts.paidRemove }
    public static var marked: String { L10n.Posts.paidMarked }
    public static var removed: String { L10n.Posts.paidRemoved }
    public static var changeFailed: String { L10n.Posts.paidChangeError }
    public static var question: String { L10n.Composer.paidQuestion }
    public static var cardNote: String { L10n.Posts.paidCardNote }
    public static var composerNote: String { L10n.Composer.paidExplain }
    public static var yes: String { L10n.Composer.paidYes }
    public static var no: String { L10n.Common.no }
    public static var answerFailed: String { L10n.Composer.answerError }
    public static var heldThanks: String { L10n.Posts.paidHeldThanks }
    public static var shared: String { L10n.Composer.shared }
    public static var sharedLabelled: String { L10n.Composer.sharedPaid }

    public static func menuItem(paid: Bool) -> String { paid ? remove : mark }
}

// MARK: Strikes

/// Strikes are private (owner decision, 30 Nov 2026): listed only in Settings → Moderation status
/// (ModerationStatus.swift `ModerationCopy`), never in the composer, on posts or on the profile.
public enum StrikesCopy {
    /// A strike without a statement (older servers).
    public static func plain(_ strike: ModerationStrike) -> String { strike.reason }

    /// The title of a rejected post's statement of reasons in the composer.
    public static var blockedTitle: String { L10n.Composer.whatThisMeans }
}

// MARK: Blocked people

/// Blocked people (offered after a report): their posts and comments are no longer shown to you.
/// They are not told. Remembered on this device and, for accounts, in the private settings record
/// like the AI media filter (web blocks.ts). The server has no block of its own yet.
public enum BlockedPeople {
    /// Key in the sealed private settings (`PrivatePrefs`; the web's localStorage key; older
    /// builds kept it in UserDefaults).
    public static let storageKey = "socialhub-blocked-people"
    /// The account's synced private setting.
    public static let preferenceKey = "blocked_people"

    public static func adding(_ id: String, to list: [String]) -> [String] {
        list.contains(id) ? list : list + [id]
    }

    /// After signing in: the account's synced list joins this device's (web `syncBlocks`).
    public static func merged(_ local: [String], synced preferences: JSONValue?) -> [String]? {
        guard let synced = preferences?[preferenceKey].array else { return nil }
        var out = local
        for case .string(let id) in synced where !out.contains(id) { out.append(id) }
        return out
    }

    public static func preference(_ list: [String]) -> JSONValue { .array(list.map(JSONValue.string)) }
}

// MARK: Guideline sections

/// Where each moderation category is explained in the Community Guidelines (web
/// LegalDocument.tsx `GUIDELINE_SECTIONS`, `slug`).
public enum GuidelineSections {
    public static let sections: [String: String] = [
        "harassment": "harassment-and-bullying",
        "hate": "hate",
        "violence": "threats-and-violence",
        "threat": "threats-and-violence",
        "sexual": "nudity-and-sexual-content",
        "child_safety": "sexual-content-involving-minors",
        "self_harm": "self-harm",
        "disinformation": "obvious-disinformation",
        "toxic": "toxic-content",
        "illegal": "illegal-content-and-trade",
        "privacy": "other-people-s-private-images-and-data",
        "spam": "ads-and-spam",
        "strikes": "strikes",
        "appeals": "reasons-and-appeals",
        "rules": "the-same-rules-for-everyone-and-everything",
    ]

    /// "Harassment and bullying." → "harassment-and-bullying".
    public static func slug(_ text: String) -> String {
        let lower = text.lowercased().replacingOccurrences(of: "**", with: "")
        var out = ""
        var dash = false
        for scalar in lower.unicodeScalars {
            if ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) {
                out.unicodeScalars.append(scalar)
                dash = false
            } else if !dash {
                out.append("-")
                dash = true
            }
        }
        while out.hasPrefix("-") { out.removeFirst() }
        while out.hasSuffix("-") { out.removeLast() }
        return out
    }

    /// The section id for a category (or a `…#category` hash).
    public static func section(_ category: String?) -> String {
        let key = (category ?? "").components(separatedBy: "#").last ?? ""
        if let known = sections[key] { return known }
        return key.isEmpty || key == "none" ? sections["rules"]! : key
    }

    /// The anchor of a list item that starts with a bold name ("**Hate.** …" → "hate").
    public static func itemAnchor(_ item: String) -> String? {
        guard item.hasPrefix("**"), let end = item.dropFirst(2).range(of: "**") else { return nil }
        return slug(String(item[item.index(item.startIndex, offsetBy: 2)..<end.lowerBound]))
    }
}

// MARK: Demo moderation

/// The fixture demo's stand-in for the server's moderation (web demo-moderation.ts): a few fixed
/// phrases instead of the model, answers and strikes kept on this device. Never used live.
public enum DemoModeration {
    /// Demo phrases per guideline category (lower case; a post or comment containing one breaks it).
    public static let rules: [(String, [String])] = [
        ("harassment", ["idiot", "moron", "loser"]),
        ("hate", ["subhuman"]),
        ("threat", ["i know where you live", "i will hurt you", "watch your back"]), // i18n-ignore: demo stand-in for the server's moderation (phrases, reasons, ids)
        ("violence", ["watch him bleed"]), // i18n-ignore: demo stand-in for the server's moderation (phrases, reasons, ids)
        ("sexual", ["nude pics", "explicit sex"]), // i18n-ignore: demo stand-in for the server's moderation (phrases, reasons, ids)
        ("spam", ["buy now", "limited offer", "free followers", "click this link", "dm me for crypto"]), // i18n-ignore: demo stand-in for the server's moderation (phrases, reasons, ids)
    ]
    /// Comments have stricter spam rules: no self-promotion.
    public static let selfPromotion = ["follow me", "check out my", "my shop", "use my code"] // i18n-ignore: demo stand-in for the server's moderation (phrases, reasons, ids)
    /// Looks like paid promotion: a nudge to label the post, never a block.
    public static let promotion = ["sponsored by", "use my code", "#ad ", "paid partnership with"] // i18n-ignore: demo stand-in for the server's moderation (phrases, reasons, ids)
    /// The same generic reasons the server gives (moderation.rs `reason`).
    public static let reasons: [String: String] = [
        "harassment": "It looks like harassment or bullying of a person.", // i18n-ignore: demo stand-in for the server's moderation (phrases, reasons, ids)
        "hate": "It looks like hate or discrimination against people for who they are.", // i18n-ignore: demo stand-in for the server's moderation (phrases, reasons, ids)
        "violence": "It shows or glorifies graphic violence.", // i18n-ignore: demo stand-in for the server's moderation (phrases, reasons, ids)
        "threat": "It looks like a threat of violence.", // i18n-ignore: demo stand-in for the server's moderation (phrases, reasons, ids)
        "sexual": "Public posts can't contain sexual content.", // i18n-ignore: demo stand-in for the server's moderation (phrases, reasons, ids)
        "spam": "It looks like ad spam, or self-promotion in a comment.", // i18n-ignore: demo stand-in for the server's moderation (phrases, reasons, ids)
        "toxic": "It is insulting or abusive.", // i18n-ignore: demo stand-in for the server's moderation (phrases, reasons, ids)
    ]
    /// The demo's check takes a moment, like the real one (so "Checking…" can be seen).
    public static let checkDelay: Duration = .milliseconds(350)
    public static let storageKey = "socialhub-demo-moderation-v1"

    public struct Check: Equatable, Sendable {
        public var breaks: Bool
        public var category: String
        public var reason: String
    }

    public enum Context: Sendable { case post, comment }

    public static func check(_ text: String, context: Context = .post) -> Check {
        let lower = text.lowercased() + " "
        for (category, phrases) in rules where phrases.contains(where: { lower.contains($0) }) {
            return Check(breaks: true, category: category, reason: reasons[category] ?? "")
        }
        if context == .comment && selfPromotion.contains(where: { lower.contains($0) }) {
            return Check(breaks: true, category: "spam", reason: reasons["spam"] ?? "")
        }
        return Check(breaks: false, category: "none", reason: "")
    }

    public static func looksLikePaidPromotion(_ text: String) -> Bool {
        let lower = text.lowercased() + " "
        return promotion.contains(where: { lower.contains($0) })
    }

    /// A statement of reasons in the server's shape (strikes.rs `statement`).
    public static func statement(_ decision: String, category: String, reason: String, postId: String? = nil,
                                 automated: Bool = true) -> ModerationStatement {
        ModerationStatement(
            decision: decision, category: category, reason: reason,
            guideline: "/legal/guidelines#\(!category.isEmpty && category != "none" ? category : "rules")",
            automated: automated,
            automatedNote: automated
                ? "This decision was made automatically by our moderation system. A person reviews it if you appeal." // i18n-ignore: demo stand-in for the server's moderation (phrases, reasons, ids)
                : "A person made this decision.", // i18n-ignore: demo stand-in for the server's moderation (phrases, reasons, ids)
            appeal: postId.map {
                ModerationAppealInfo(route: "/posts/\($0)/appeal", how: "Tap Appeal and tell us why you think this is a mistake. A person will review it.") // i18n-ignore: demo stand-in for the server's moderation (phrases, reasons, ids)
            } ?? ModerationAppealInfo(how: "Appeal the strikes that led to this, or reply to the email from the moderation team. A person will review it.")) // i18n-ignore: demo stand-in for the server's moderation (phrases, reasons, ids)
    }
}

/// What the demo keeps on this device (web demo-moderation.ts `DemoModeration`).
public struct DemoModerationStore: Codable, Equatable, Sendable {
    public struct StoredAnswer: Codable, Equatable, Sendable {
        public var result: ReportAnswer.Result
        public var category: String
        public var reason: String
        public var id: String? = nil
        public var reportedAt: Date? = nil
        public var priority: Bool? = nil
    }

    /// Report answers per post version (`id:revision`), as the server stores them.
    public var answers: [String: StoredAnswer] = [:]
    public var strikes: [ModerationStrike] = []
    /// Report ids sent for human review.
    public var reviews: [String] = []
    /// A rejected attempt: when, the category, and whether a strike already counted it.
    public struct Attempt: Codable, Equatable, Sendable {
        public var at: Date
        public var category: String
        public var counted: Bool
        public init(at: Date, category: String, counted: Bool) { self.at = at; self.category = category; self.counted = counted }
    }
    /// Rejected attempts (kept 30 days).
    public var attempts: [Attempt] = []
    /// Hidden posts of yours (a confirmed report).
    public var notices: [ModerationNotice] = []

    public init() {}

    enum CodingKeys: String, CodingKey { case answers, strikes, reviews, attempts, notices }

    /// Stores written before the attempt rule have no attempts or notices.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        answers = try container.decodeIfPresent([String: StoredAnswer].self, forKey: .answers) ?? [:]
        strikes = try container.decodeIfPresent([ModerationStrike].self, forKey: .strikes) ?? []
        reviews = try container.decodeIfPresent([String].self, forKey: .reviews) ?? []
        attempts = try container.decodeIfPresent([Attempt].self, forKey: .attempts) ?? []
        notices = try container.decodeIfPresent([ModerationNotice].self, forKey: .notices) ?? []
    }

    public static let day: TimeInterval = 86_400

    public func receipt(id target: String, revision: Int?) -> ReportAnswer? {
        let key = "\(target):\(revision ?? 0)"
        guard let known = answers[key] else { return nil }
        return ReportAnswer(id: known.id ?? "demo-report-\(key)", // i18n-ignore: stable demo identifier
                            result: known.priority == true && known.result != .removed ? .review : known.result,
                            category: known.category, reason: known.reason, stored: true, reportedAt: known.reportedAt)
    }

    /// Report a post or comment: the stored answer for this version, or a fresh demo check.
    public mutating func report(id target: String, text: String, revision: Int?, category: ReportCategory,
                                reportId: String = "demo-report-\(UUID().uuidString)") -> ReportAnswer {
        if let known = receipt(id: target, revision: revision) { return known }
        let check = DemoModeration.check(text)
        let result: ReportAnswer.Result = check.breaks ? .removed : category == .other ? .review : .allowed
        let now = Date()
        let stored = StoredAnswer(result: result, category: check.breaks ? check.category : category.rawValue,
                                  reason: check.reason, id: reportId, reportedAt: now, priority: category.isPriority)
        answers["\(target):\(revision ?? 0)"] = stored
        return ReportAnswer(id: reportId, result: category.isPriority && result != .removed ? .review : result,
                            category: stored.category, reason: stored.reason, reportedAt: now)
    }

    public mutating func humanReview(_ reportId: String) {
        if !reviews.contains(reportId) { reviews.append(reportId) }
    }

    private mutating func addStrike(postId: String, category: String, reason: String, source: String, attempts: Int? = nil, now: Date) {
        strikes.append(ModerationStrike(
            id: "demo-strike-\(UUID().uuidString)", postId: postId, category: category, reason: reason,
            createdAt: now, expiresAt: now.addingTimeInterval(30 * Self.day), appeal: nil,
            statement: DemoModeration.statement("strike", category: category, reason: reason, postId: postId),
            source: source, attemptsCounted: attempts))
    }

    /// One of your posts, comments or edits the demo check stopped before anyone saw it (an
    /// attempt, like strikes.rs): one attempt gives no strike; three within 7 days give one; a
    /// credible threat of violence gives one at once. Returns whether a strike was added.
    @discardableResult
    public mutating func attempt(postId: String, category: String, reason: String, now: Date = Date()) -> Bool {
        attempts.append(Attempt(at: now, category: category, counted: category == "threat"))
        var strike = false
        if category == "threat" {
            addStrike(postId: postId, category: category, reason: reason, source: "attempt", attempts: 1, now: now)
            strike = true
        } else {
            let open = attempts.indices.filter {
                !attempts[$0].counted && attempts[$0].category != "threat" && now.timeIntervalSince(attempts[$0].at) <= 7 * Self.day
            }
            if open.count >= 3 {
                for index in open { attempts[index].counted = true }
                addStrike(postId: postId, category: category, reason: reason, source: "attempt", attempts: open.count, now: now)
                strike = true
            }
        }
        attempts.removeAll { now.timeIntervalSince($0.at) > 30 * Self.day }
        return strike
    }

    /// A report confirmed that one of your posts breaks the guidelines: a strike at once and a notice.
    public mutating func hiddenByReport(postId: String, category: String, reason: String, kind: String = "post_hidden",
                                        now: Date = Date(), noticeId: String = "demo-notice-\(UUID().uuidString)") { // i18n-ignore: demo stand-in for the server's moderation (phrases, reasons, ids)
        addStrike(postId: postId, category: category, reason: reason, source: "report", now: now)
        let encoded = postId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? postId
        notices.append(ModerationNotice(id: noticeId, kind: kind, postId: postId, category: category, reason: reason,
                                        createdAt: now, seen: false,
                                        link: kind == "post_hidden" ? "/profile/own/posts/\(encoded)?notice=\(noticeId)#posts" : "/?moderation=status"))
    }

    public mutating func noticesSeen(_ ids: [String]) {
        for index in notices.indices where ids.contains(notices[index].id) { notices[index].seen = true }
    }

    public mutating func appeal(postId: String) {
        for index in strikes.indices where strikes[index].postId == postId && strikes[index].appeal == nil {
            strikes[index].appeal = "pending"
        }
    }

    /// The one review request for a freeze: kept on the threat's strikes.
    public mutating func freezeReview() {
        for index in strikes.indices where strikes[index].category == "threat" && strikes[index].appeal == nil {
            strikes[index].appeal = "pending"
        }
    }

    /// Strikes and restrictions, computed like strikes.rs `standing` (30-day strikes; 2 pause; 3 suspend;
    /// a threat freezes at once).
    public func standing(now: Date = Date()) -> ModerationStanding {
        let active = strikes.filter { ($0.expiresAt ?? .distantPast) > now }
        let count = active.count
        let threat = active.first { $0.category == "threat" }
        let suspended = count >= 3 || threat != nil
        let pauseUntil = count == 2 ? active.last?.createdAt.map { $0.addingTimeInterval(7 * Self.day) } : nil
        let restrictions: [ModerationStatement] = suspended
            ? [DemoModeration.statement("suspended", category: "", reason: L10n.Moderation.demoReasonSuspended)]
            : pauseUntil != nil ? [DemoModeration.statement("public_pause", category: "", reason: L10n.Moderation.demoReasonPaused)] : []
        return ModerationStanding(activeStrikes: count, strikes: active,
                                  publicPostsUntil: suspended ? nil : pauseUntil,
                                  suspendedUntil: suspended ? now.addingTimeInterval(30 * Self.day) : nil,
                                  next: count == 0 ? "warning" : count == 1 ? "public_pause" : "suspension",
                                  suspendedFlag: suspended, reviewPending: suspended, restrictions: restrictions,
                                  notices: notices.filter { now.timeIntervalSince($0.createdAt ?? now) <= 30 * Self.day },
                                  freeze: threat.map { AccountFreeze(id: "demo-freeze", review: $0.appeal == nil ? nil : "open") })
    }
}
