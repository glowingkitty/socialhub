// Strikes v2 (docs/specs/posting.md "Strikes"; owner decisions, 30 Nov 2026): strikes are private
// and discreet. This file holds the pure logic and exact wording of
// - the composer's flagged items: what the check flagged in a blocked post (`moderation.flagged`),
//   the SHA-256 hashes of flagged items kept with the draft so the same picture is recognised when
//   it is attached again and never sent, and the flagged text (highlighted until it changes);
// - Settings → Account and profile → Moderation status: strikes with where they came from and when
//   they stop counting, restrictions, hidden-post notices, the rules and the next step;
// - hidden-post notices: the own post's "Hidden: …" line, the in-app banner and the notice links
//   (`/profile/own/posts/<post>?notice=<id>#posts`, `/?moderation=status`).
//
// Web counterparts: frontend/src/lib/moderation-copy.ts, frontend/src/lib/moderation-notices.ts,
// frontend/src/lib/components/ModerationStatus.tsx, PostComposer.tsx (contentHash, flagOf,
// flagItems, textFlagged), frontend/src/lib/post-draft-store.ts (FlaggedMedia),
// frontend/src/lib/components/PostCard.tsx (post-hidden-notice), frontend/src/lib/own-post-route.ts
import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

// MARK: Flagged items in the composer

/// An item the moderation check flagged in this draft: the SHA-256 hashes of its prepared bytes
/// (and of the chosen file), so attaching the same picture again is caught on this device and it
/// is never sent again. Kept with the draft; gone when the draft is sent or discarded.
public struct FlaggedMedia: Codable, Hashable, Sendable {
    public var hashes: [String]
    /// The attachment ids it was flagged as (this visit).
    public var ids: [String]?
    public var category: String
    public var reason: String

    public init(hashes: [String], ids: [String]? = nil, category: String, reason: String) {
        self.hashes = hashes; self.ids = ids; self.category = category; self.reason = reason
    }
}

/// The text the check flagged and why (highlighted until it changes).
public struct FlaggedText: Equatable, Sendable {
    public var text: String
    public var category: String
    public var reason: String
    public init(text: String, category: String, reason: String) { self.text = text; self.category = category; self.reason = reason }
}

public enum ComposerFlags {
    /// The flag of an attachment: flagged as this id, or the same bytes as a flagged item.
    public static func flag(of id: String, hashes: [String], in flagged: [FlaggedMedia]) -> FlaggedMedia? {
        flagged.first { entry in
            (entry.ids ?? []).contains(id) || entry.hashes.contains { hashes.contains($0) }
        }
    }

    /// Flagged text stays marked while the trimmed text is unchanged.
    public static func textFlagged(_ flag: FlaggedText?, text: String) -> Bool {
        guard let flag else { return false }
        return text.trimmingCharacters(in: .whitespacesAndNewlines) == flag.text
    }

    /// The flagged text of a blocked post. An older server without per-item answers: the text when
    /// there is no media (web `flagItems`).
    public static func flaggedText(_ moderation: PostModeration?, text: String, mediaCount: Int) -> FlaggedText? {
        let textFlag = moderation?.flagged.map(\.text) ?? (mediaCount == 0)
        guard textFlag, !text.isEmpty else { return nil }
        return FlaggedText(text: text, category: moderation?.category ?? "", reason: moderation?.reason ?? "")
    }

    /// The flagged attachments by index (in the order they were sent), within range.
    public static func flaggedIndices(_ moderation: PostModeration?, mediaCount: Int) -> [Int] {
        (moderation?.flagged?.media ?? []).filter { $0 >= 0 && $0 < mediaCount }
    }

    /// A flagged item of a blocked post, from its known hashes.
    public static func flagged(_ moderation: PostModeration?, id: String, hashes: [String]) -> FlaggedMedia {
        FlaggedMedia(hashes: hashes.filter { !$0.isEmpty }, ids: [id], category: moderation?.category ?? "",
                     reason: moderation?.reason ?? "")
    }
}

/// SHA-256 of an item's bytes as lowercase hex: how a flagged item is recognised on this device
/// (CryptoKit on Apple platforms; the kit's plain-Swift digest elsewhere).
public enum ContentHash {
    public static func hex(_ data: Data) -> String {
        #if canImport(CryptoKit)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        #else
        return SHA256Digest.hash([UInt8](data)).map { String(format: "%02x", $0) }.joined()
        #endif
    }

    /// A file's hash, read in 1 MiB pieces where CryptoKit is available (videos); nil if unreadable.
    public static func hex(fileAt url: URL) -> String? {
        #if canImport(CryptoKit)
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty { hasher.update(data: chunk) }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
        #else
        return (try? Data(contentsOf: url)).map(hex)
        #endif
    }
}

// MARK: Moderation status

/// Plain-language moderation wording shared by the hidden-post notice, Settings → Moderation status
/// and the in-app banner (web moderation-copy.ts, ModerationStatus.tsx). Strikes are private:
/// nothing here is shown in the composer, on posts or on the profile.
public enum ModerationCopy {
    public static let menuItem = "Moderation status"
    public static let back = "‹ Account and profile"
    public static let strikesHeading = "Strikes"
    public static let noStrikes = "No active strikes."
    public static let restrictionsHeading = "Restrictions"
    public static let noticesHeading = "Hidden posts"
    public static let rulesHeading = "How strikes work"
    public static let privateNote = "Only you see your strikes. They are not shown on your profile or your posts."
    public static let loadFailed = "Couldn’t load your moderation status. Try again later."
    public static let loading = "Loading…"
    public static let why = "Why"
    public static let seePost = "See the post and appeal"
    public static let bannerKind = "Moderation"
    public static let bannerBody = "It breaks the community guidelines. See why and appeal."

    /// The rules in a few lines.
    public static let rules = [
        "One strike is a warning. Each strike counts for 30 days.",
        "A second strike within 30 days means 7 days without public posting.",
        "A third strike suspends your account until a person has reviewed it. Your account is never deleted automatically.",
        "A post the check stops before publishing gives no strike on its own. Three stopped posts within 7 days count as one strike; a credible threat of violence counts at once.",
    ]

    /// What the account's active strikes lead to next (the server's `next_step`, else the same rule).
    public static func nextStep(_ standing: ModerationStanding?) -> String {
        guard let standing else { return "" }
        if let text = standing.nextStep { return text }
        let count = standing.activeStrikes
        if count <= 0 { return "" }
        if count == 1 {
            return "This is your first strike, a warning. It counts for 30 days. A second strike within that time means 7 days without public posting. A third strike suspends your account until a person has reviewed it; it is not deleted."
        }
        if count == 2 {
            return "This is your second strike: 7 days without public posting. A third strike within 30 days suspends your account until a person has reviewed it; it is not deleted."
        }
        return "Your account is suspended until a person has reviewed it. It is not deleted; only a person can decide about your account."
    }

    /// Where a strike came from, in plain words ("" when unknown).
    public static func source(_ source: String?, attempts: Int?) -> String {
        switch source {
        case "report": return "A post or comment of yours was reported and breaks the guidelines."
        case "tag": return "Interest tags the check stopped before they were shown."
        case "attempt":
            if let attempts, attempts > 1 { return "\(attempts) posts stopped before publishing within 7 days." }
            return "A post stopped before publishing (a threat of violence)."
        default: return ""
        }
    }

    /// "1 active strike", "2 active strikes".
    public static func count(_ count: Int) -> String { count == 1 ? "1 active strike" : "\(count) active strikes" }

    /// "Given 28 November 2026 · Counts until 28 December 2026".
    public static func dates(_ strike: ModerationStrike, timeZone: TimeZone = .current) -> String {
        "Given \(ComposerCopy.date(strike.createdAt, timeZone: timeZone)) · Counts until \(ComposerCopy.date(strike.expiresAt, timeZone: timeZone))"
    }

    /// The restriction sentence ("" without one).
    public static func restriction(_ standing: ModerationStanding?, now: Date = Date(), timeZone: TimeZone = .current) -> String {
        guard let standing else { return "" }
        if standing.suspended(now: now) {
            if standing.reviewPending {
                let notBefore = (standing.suspendedUntil.map { $0 > now } ?? false)
                    ? ", not before \(ComposerCopy.date(standing.suspendedUntil, timeZone: timeZone))" : ""
                return "Posting and commenting are paused until a person has reviewed your account\(notBefore). Your account is not deleted. You can still read posts and chat."
            }
            return "Posting and commenting are paused until \(ComposerCopy.date(standing.suspendedUntil, timeZone: timeZone)). You can still read posts and chat."
        }
        if standing.publicPaused(now: now) {
            return "Public posting is paused until \(ComposerCopy.date(standing.publicPostsUntil, timeZone: timeZone)). Met and Close friends posts work as usual."
        }
        return ""
    }

    /// A notice's bold line ("A post of yours was hidden").
    public static func noticeTitle(_ notice: ModerationNotice) -> String {
        notice.isComment ? "A comment of yours was hidden" : "A post of yours was hidden"
    }

    public static func noticeDetail(_ notice: ModerationNotice) -> String {
        "It was reported and breaks the community guidelines: \(StatementCopy.categoryLabel(notice.category))."
    }

    /// The in-app banner's title.
    public static func bannerTitle(_ notice: ModerationNotice) -> String {
        notice.isComment ? "Your comment was hidden" : "Your post was hidden"
    }

    /// The line on your own hidden post (only you see it; never who reported it). `removed`: a
    /// reviewer decided; otherwise a confirmed report hid it.
    public static func hiddenHeading(removed: Bool, category: String?) -> String {
        let base = removed ? "Hidden: a reviewer found that this post breaks the community guidelines"
            : "Hidden: this post was reported and breaks the community guidelines"
        guard let category, !category.isEmpty, category != "none" else { return base }
        return "\(base): \(StatementCopy.categoryLabel(category))"
    }

    /// Unseen notices to announce (each once per launch; `announced` are already shown).
    public static func toAnnounce(_ standing: ModerationStanding?, announced: Set<String>) -> [ModerationNotice] {
        (standing?.notices ?? []).filter { !$0.seen && !announced.contains($0.id) }
    }

    /// The notices a pinned hidden post marks as seen: the one it was opened from and any for that post.
    public static func seenIds(_ standing: ModerationStanding?, notice: String?, postId: String) -> [String] {
        (standing?.notices ?? []).filter { !$0.seen && ($0.id == notice || $0.postId == postId) }.map(\.id)
    }
}

/// Where a notice link leads (web own-post-route.ts `ownPostTarget`, AppShell `?moderation=status`).
public enum ModerationLink: Equatable, Sendable {
    /// The own profile's Posts tab with this post pinned (`notice`: the notice it was opened from).
    case ownPost(id: String, notice: String?)
    /// Settings → Account and profile → Moderation status.
    case status

    /// Parses `/profile/own/posts/<id>?notice=<id>#posts` or `/?moderation=status` (relative, or
    /// absolute on any host).
    public init?(_ link: String) {
        guard let components = URLComponents(string: link) else { return nil }
        let items = components.queryItems ?? []
        let parts = components.path.split(separator: "/").map(String.init)
        if parts.count == 4, Array(parts.prefix(3)) == ["profile", "own", "posts"], !parts[3].isEmpty {
            self = .ownPost(id: parts[3].removingPercentEncoding ?? parts[3], notice: items.first { $0.name == "notice" }?.value)
            return
        }
        if items.contains(where: { $0.name == "moderation" && $0.value == "status" }) {
            self = .status
            return
        }
        return nil
    }

    /// The `moderation=status` query on an opened URL (`socialhub://…?moderation=status` or the web URL).
    public static func opensStatus(_ url: URL) -> Bool {
        URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
            .contains { $0.name == "moderation" && $0.value == "status" } == true
    }
}

/// Your own hidden post opened from its notice (or any own-post link to it): pinned at the top of
/// your own Posts tab, marked, with the next step and Appeal; only you see it (web ProfilePosts
/// `hiddenPost`).
public enum HiddenPostPin {
    /// Hidden after a report (`restricted`) or by a reviewer (`removed`).
    public static func isHidden(_ post: Post) -> Bool {
        let status = PostStatus.unpublished(post.status)
        return status == .restricted || status == .removed
    }

    public static func pinned(in posts: [Post], target: String?, own: Bool) -> Post? {
        guard own, let target else { return nil }
        return posts.first { $0.id == target && isHidden($0) }
    }
}
