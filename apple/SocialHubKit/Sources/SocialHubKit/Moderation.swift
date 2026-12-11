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
    public static let categoryLabels: [String: String] = [
        "harassment": "Harassment or bullying",
        "hate": "Hate",
        "violence": "Violence",
        "threat": "Threat of violence",
        "sexual": "Sexual content",
        "child_safety": "Endangering a child",
        "sextortion": "Threatening to share intimate images",
        "intimate_image": "Intimate image shared without consent",
        "fake_image": "Fake or AI image of a real person",
        "impersonation": "Impersonation",
        "self_harm": "Encouraging self-harm",
        "disinformation": "False conspiracy claims",
        "toxic": "Insulting or abusive content",
        "illegal": "Illegal content or trade",
        "spam": "Spam or ads",
        "other": "Something else",
    ]
    public static let fallbackCategory = "Our community guidelines"
    public static let region = "Why this happened"
    public static let why = "Why"
    public static let howDecided = "How it was decided"
    public static let mistake = "If you think this is a mistake"
    public static let appeal = "Appeal"
    public static let sending = "Sending…"
    public static let sent = "Appeal sent. A person will review it."
    public static let automatedFallback = "This decision was made automatically by our moderation system."
    public static let personDecided = "A person made this decision."

    public static func categoryLabel(_ category: String?) -> String {
        guard let category, let label = categoryLabels[category] else { return fallbackCategory }
        return label
    }

    /// The bold first line (web `decided`).
    public static func decided(_ statement: ModerationStatement, noun: StatementNoun) -> String {
        switch statement.decision {
        case "removed": return noun == .comment ? "Your comment was removed. Only you can see it." : "Your post was removed. Only you can see it."
        case "not_published":
            return noun == .edit ? "Your edit wasn’t published. Your post shows the previous version."
                : noun == .comment ? "Your comment wasn’t published. Only you can see it."
                : "Your post wasn’t published."
        case "held":
            return noun == .edit ? "Your edit is waiting for review. Your post shows the previous version until then."
                : "Waiting for review. Only you can see it until then."
        case "strike": return "A strike was added to your account."
        case "public_pause": return "Public posting is paused for your account."
        case "suspended": return "Your account is suspended."
        default: return "A moderation decision was made."
        }
    }

    /// "Harassment or bullying. It looks like … " before the guideline link ("" without either).
    public static func why(_ statement: ModerationStatement) -> String {
        let category = statement.shownCategory
        var text = ""
        if !category.isEmpty { text += "\(categoryLabel(category)). " }
        if !statement.reason.isEmpty { text += "\(statement.reason) " }
        return text
    }

    /// Whether the "Why" row is shown.
    public static func hasWhy(_ statement: ModerationStatement) -> Bool {
        !statement.shownCategory.isEmpty || !statement.reason.isEmpty
    }

    /// "Read the guideline: Harassment or bullying" (or just "Read the guideline").
    public static func guidelineLink(_ statement: ModerationStatement) -> String {
        let category = statement.shownCategory
        return category.isEmpty ? "Read the guideline" : "Read the guideline: \(categoryLabel(category))"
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
        let on = decidedAt.map { " on \(appealDate($0))" } ?? ""
        switch status {
        case "upheld": return on.isEmpty ? "Your appeal was accepted." : "A person reviewed your appeal\(on) and accepted it."
        case "rejected": return "A person reviewed your appeal\(on) and kept the decision."
        default: return "You appealed. A person is reviewing it."
        }
    }

    /// "7 December 2026" (web `toLocaleDateString("en-GB", { day, month: "long", year })`).
    public static func appealDate(_ date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.timeZone = timeZone
        formatter.dateFormat = "d MMMM yyyy"
        return formatter.string(from: date)
    }

    /// The Appeal button is offered (the app can send it, nothing sent yet).
    public static func appealable(_ statement: ModerationStatement, canAppeal: Bool, sent: String?) -> Bool {
        canAppeal && statement.appeal?.route != nil && sent == nil
    }

    public static func appealFailure(_ error: Error) -> String {
        let raw = (error as? CoreError)?.raw ?? String(describing: error)
        return raw.contains("429") || raw.contains("rate") ? "You sent many appeals recently. Try again later." : "Couldn’t send your appeal. Try again."
    }
}

// MARK: Reports

/// Report categories (the DSA reason; docs/specs/posting.md "Reports"), in the sheet's order.
/// The priority reasons follow "Sexual content"; impersonation is reported on the profile.
public enum ReportCategory: String, CaseIterable, Sendable {
    case harassment, hate, violence, sexual
    case intimateImage = "intimate_image"
    case sextortion
    case fakeImage = "fake_image"
    case childSafety = "child_safety"
    case spam, other

    /// A person reviews these first; the check never dismisses them.
    public var isPriority: Bool { PriorityReasons.all.contains(rawValue) }

    public var label: String {
        switch self {
        case .harassment: "Harassment"
        case .hate: "Hate"
        case .violence: "Violence"
        case .sexual: "Sexual content"
        case .intimateImage: PriorityReasons.intimateImage
        case .sextortion: PriorityReasons.sextortion
        case .fakeImage: PriorityReasons.fakeImage
        case .childSafety: PriorityReasons.childSafety
        case .spam: "Spam or ads"
        case .other: "Other"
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
    public var capitalized: String { self == .post ? "Post" : "Comment" }
}

/// The report sheet's wording (web ReportSheet.tsx), exact strings.
public enum ReportSheetCopy {
    public static let checking = "Checking…"
    public static let guidelines = "Community Guidelines"
    public static let close = "Close"
    public static let done = "Done"
    public static let cancel = "Cancel"
    public static let block = "Block"
    public static let requestReview = "Request human review"
    public static let reviewRequested = "Human review requested"
    public static let sending = "Sending…"
    public static let reviewSent = "Sent. A person will look at it and decide."
    public static let reviewFailed = "Couldn’t send it. Try again."
    public static let actionsLabel = "What you can do"

    public static func label(_ noun: ReportNoun) -> String { "Report \(noun.rawValue)" }

    public static func title(_ answer: ReportAnswer?, noun: ReportNoun) -> String {
        guard let answer else { return label(noun) }
        switch answer.result {
        case .removed: return "Removed — it breaks the community guidelines"
        case .allowed: return "This \(noun.rawValue) doesn’t break the community guidelines"
        default: return "We’ll have a person look at it"
        }
    }

    public static func hint(_ noun: ReportNoun) -> String { "What’s wrong with this \(noun.rawValue)? Tap one to send the report." }

    /// The note under the categories, before the "Community Guidelines" link.
    public static func note(encrypted: Bool, noun: ReportNoun, author: String) -> String {
        let first = encrypted
            ? "This \(noun.rawValue) is end-to-end encrypted. Reporting it sends this \(noun.rawValue)’s text and photos to SocialHub to check it. Nothing else is shared. "
            : ""
        return "\(first)\(author) isn’t told who reported it. "
    }

    public static func answer(_ answer: ReportAnswer) -> String {
        switch answer.result {
        case .removed:
            let category = answer.category.map { $0.isEmpty ? "" : " (\(StatementCopy.categoryLabel($0).lowercased()))" } ?? ""
            return "Thanks for reporting. It’s hidden for everyone now\(category)."
        case .allowed: return "Thanks for reporting. We checked it and it stays up."
        default: return "Thanks for reporting. It stays up while a person decides."
        }
    }

    public static func stored(_ noun: ReportNoun) -> String { "This \(noun.rawValue) was checked before. This is the same answer." }

    /// "Hide this post" / "Post hidden": offered unless it was removed.
    public static func hide(_ noun: ReportNoun, hidden: Bool) -> String { hidden ? "\(noun.capitalized) hidden" : "Hide this \(noun.rawValue)" }
    public static func offersHide(_ answer: ReportAnswer) -> Bool { answer.result != .removed }
    /// Human review: offered when the check decided (removed or allowed), not when a person already will.
    public static func offersReview(_ answer: ReportAnswer) -> Bool { answer.result == .removed || answer.result == .allowed }

    public static func blockButton(_ author: String, blocked: Bool) -> String { blocked ? "\(author) blocked" : "Block \(author)" }
    public static func blockQuestion(_ author: String) -> String { "Block \(author)?" }
    public static func blockConfirm(_ author: String) -> String { "You won’t see posts or comments from \(author) anymore. They aren’t told." }
    public static func blockedStatus(_ author: String) -> String { "\(author) is blocked." }

    public static func failure(_ error: Error) -> String {
        let raw = (error as? CoreError)?.raw ?? String(describing: error)
        return raw.contains("429") || raw.contains("rate") ? "You sent many reports recently. Try again later." : "Couldn’t send the report. Try again."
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
    public static let title = "Edit post"
    public static let textLabel = "Post text"
    public static let menuItem = "Edit post"
    public static let noPlace = "No place"
    public static let addPlace = "Add place"
    public static let changePlace = "Change place"
    public static let removePlace = "Remove place"
    public static let placeGroup = "Place"
    public static let cancel = "Cancel"
    public static let save = "Save"
    public static let saving = "Saving…"
    public static let checking = "Checking…"
    public static let held = "Waiting for review. Your post shows the previous version until a person has looked at it."
    public static let notPublished = "Your edit wasn’t published. Your post shows the previous version."
    public static let updated = "Post updated."

    public static func disclosure(public isPublic: Bool) -> String {
        isPublic ? "Photos and videos stay as they are. Public edits are checked before anyone sees them."
            : "Photos and videos stay as they are. Your post shows an “edited” mark."
    }

    public static func failure(_ error: Error) -> String {
        let raw = (error as? CoreError)?.raw ?? String(describing: error)
        if raw.contains("post_edit_window_expired") { return "Posts can only be edited for 12 hours." }
        if raw.contains("post_edit_engagement_locked") { return "Editing closes after 5 likes or 3 comments." }
        if raw.contains("post_edit_changes_meaning") { return "Public edits must keep the original meaning." }
        if raw.contains("moderation_unavailable") || raw.contains("post_edit_meaning_unavailable") || raw.contains("503") { return "Your edit couldn’t be checked right now. Nothing changed. Try again later." }
        if raw.contains("rate_limited") || raw.contains("429") { return "You’re editing a lot right now. Try again in a few minutes." }
        if raw.contains("account_suspended") { return "Your account is suspended, so you can’t edit posts right now." }
        return "Couldn’t save your edit. Try again."
    }

    private nonisolated(unsafe) static let countFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.numberStyle = .decimal
        return formatter
    }()

    /// "2,050 / 2,200" past 2,000 characters (web `post-edit-count`), nil below.
    public static func count(_ text: String) -> String? {
        let count = PostTextLimit.characters(text)
        guard count > PostTextLimit.limit - 200 else { return nil }
        func format(_ value: Int) -> String { countFormatter.string(from: NSNumber(value: value)) ?? "\(value)" }
        return "\(format(count)) / \(format(PostTextLimit.limit))"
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
    public static let text = "· edited"

    public static func title(_ date: Date, timeZone: TimeZone = .current) -> String {
        return "Edited \(SharedFormatters.string(date, .format("d MMM yyyy, HH:mm"), locale: Locale(identifier: "en_GB"), timeZone: timeZone))"
    }

    /// Comments (web `toLocaleString("en-GB")`: "30/11/2026, 09:12:00").
    public static func commentTitle(_ date: Date, timeZone: TimeZone = .current) -> String {
        return "Edited \(SharedFormatters.string(date, .format("dd/MM/yyyy, HH:mm:ss"), locale: Locale(identifier: "en_GB"), timeZone: timeZone))"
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
    public static let report = "Report comment"
    public static let delete = "Delete comment"
    public static let deleteTitle = "Delete this comment?"
    public static let keep = "Keep comment"
    public static let deleting = "Deleting…"
    public static let deleted = "Comment deleted."
    public static let deleteFailed = "Couldn’t delete the comment. Try again."
    public static let checking = "Checking…"
    public static let held = "Waiting for review. Only you can see it until then."
    public static let notPublished = "Your comment wasn’t published."
    public static let dismiss = "Dismiss"
    public static let plainLinkHint = "Links from people who haven’t met the author aren’t clickable"

    public static func options(_ author: String) -> String { "Comment options: \(author)" }

    public static func deleteBody(own: Bool, author: String) -> String {
        own ? "It’s removed for everyone." : "\(author)’s comment is removed from your post for everyone."
    }

    public static func failure(_ error: Error) -> String {
        let raw = (error as? CoreError)?.raw ?? String(describing: error)
        if raw.contains("rate_limited") || raw.contains("429") { return "You’re commenting a lot right now. Try again in a few minutes." }
        if raw.contains("account_suspended") { return "Your account is suspended, so you can’t comment right now." }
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
    public static let label = "Paid partnership"
    public static let mark = "Mark as paid partnership"
    public static let remove = "Remove paid partnership label"
    public static let marked = "Marked as a paid partnership."
    public static let removed = "Paid partnership label removed."
    public static let changeFailed = "Couldn’t change the label. Try again."
    public static let question = "Is this a paid partnership or ad?"
    public static let cardNote = "Only you can see this post until you answer."
    public static let composerNote = "If someone paid you or gave you something for this post, it gets a small “Paid partnership” label. Answering never counts against you."
    public static let yes = "Yes, add the label"
    public static let no = "No"
    public static let answerFailed = "Couldn’t send your answer. Try again."
    public static let heldThanks = "Thanks. Your post is waiting for review."
    public static let shared = "Post shared."
    public static let sharedLabelled = "Post shared with the Paid partnership label."

    public static func menuItem(paid: Bool) -> String { paid ? remove : mark }
}

// MARK: Strikes

/// Strikes are private (owner decision, 30 Nov 2026): listed only in Settings → Moderation status
/// (ModerationStatus.swift `ModerationCopy`), never in the composer, on posts or on the profile.
public enum StrikesCopy {
    /// A strike without a statement (older servers).
    public static func plain(_ strike: ModerationStrike) -> String { strike.reason }

    /// The title of a rejected post's statement of reasons in the composer.
    public static let blockedTitle = "What this means"
}

// MARK: Blocked people

/// Blocked people (offered after a report): their posts and comments are no longer shown to you.
/// They are not told. Remembered on this device and, for accounts, in the private settings record
/// like the AI media filter (web blocks.ts). The server has no block of its own yet.
public enum BlockedPeople {
    /// UserDefaults key (the web's localStorage key).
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
        ("threat", ["i know where you live", "i will hurt you", "watch your back"]),
        ("violence", ["watch him bleed"]),
        ("sexual", ["nude pics", "explicit sex"]),
        ("spam", ["buy now", "limited offer", "free followers", "click this link", "dm me for crypto"]),
    ]
    /// Comments have stricter spam rules: no self-promotion.
    public static let selfPromotion = ["follow me", "check out my", "my shop", "use my code"]
    /// Looks like paid promotion: a nudge to label the post, never a block.
    public static let promotion = ["sponsored by", "use my code", "#ad ", "paid partnership with"]
    /// The same generic reasons the server gives (moderation.rs `reason`).
    public static let reasons: [String: String] = [
        "harassment": "It looks like harassment or bullying of a person.",
        "hate": "It looks like hate or discrimination against people for who they are.",
        "violence": "It shows or glorifies graphic violence.",
        "threat": "It looks like a threat of violence.",
        "sexual": "Public posts can't contain sexual content.",
        "spam": "It looks like ad spam, or self-promotion in a comment.",
        "toxic": "It is insulting or abusive.",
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
                ? "This decision was made automatically by our moderation system. A person reviews it if you appeal."
                : "A person made this decision.",
            appeal: postId.map {
                ModerationAppealInfo(route: "/posts/\($0)/appeal", how: "Tap Appeal and tell us why you think this is a mistake. A person will review it.")
            } ?? ModerationAppealInfo(how: "Appeal the strikes that led to this, or reply to the email from the moderation team. A person will review it."))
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
        return ReportAnswer(id: known.id ?? "demo-report-\(key)",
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
                                        now: Date = Date(), noticeId: String = "demo-notice-\(UUID().uuidString)") {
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

    /// Strikes and restrictions, computed like strikes.rs `standing` (30-day strikes; 2 pause; 3 suspend).
    public func standing(now: Date = Date()) -> ModerationStanding {
        let active = strikes.filter { ($0.expiresAt ?? .distantPast) > now }
        let count = active.count
        let suspended = count >= 3
        let pauseUntil = count == 2 ? active.last?.createdAt.map { $0.addingTimeInterval(7 * Self.day) } : nil
        let restrictions: [ModerationStatement] = suspended
            ? [DemoModeration.statement("suspended", category: "", reason: "Your account reached three strikes, so it is suspended until a person has reviewed it.")]
            : pauseUntil != nil ? [DemoModeration.statement("public_pause", category: "", reason: "Two active strikes pause public posting for a while.")] : []
        return ModerationStanding(activeStrikes: count, strikes: active,
                                  publicPostsUntil: suspended ? nil : pauseUntil,
                                  suspendedUntil: suspended ? now.addingTimeInterval(30 * Self.day) : nil,
                                  next: count == 0 ? "warning" : count == 1 ? "public_pause" : "suspension",
                                  suspendedFlag: suspended, reviewPending: suspended, restrictions: restrictions,
                                  notices: notices.filter { now.timeIntervalSince($0.createdAt ?? now) <= 30 * Self.day })
    }
}
