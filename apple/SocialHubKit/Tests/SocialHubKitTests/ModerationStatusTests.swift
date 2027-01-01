// Strikes v2 (docs/specs/posting.md "Strikes"; owner decisions, 30 Nov 2026): the composer's
// flagged items and their content hashes, the attempt rule, Settings → Moderation status wording,
// hidden-post notices and their links. Web counterparts: frontend/tests/components/
// composer-flagged.spec.ts, moderation-ui.spec.ts, frontend/tests/flows/moderation.spec.ts.
import XCTest
@testable import SocialHubKit

final class ModerationStatusTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let day = DemoModerationStore.day

    // MARK: Flagged items

    func testContentHashIsSHA256Hex() {
        XCTAssertEqual(ContentHash.hex(Data("abc".utf8)), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertEqual(ContentHash.hex(Data()), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("hash-\(UUID().uuidString)")
        try? Data("abc".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(ContentHash.hex(fileAt: url), ContentHash.hex(Data("abc".utf8)))
        XCTAssertNil(ContentHash.hex(fileAt: url.appendingPathExtension("missing")))
    }

    /// The same picture attached again (a new id, the same bytes) is marked at once; another isn't.
    func testFlaggedItemsMatchByIdOrHash() {
        let flagged = [FlaggedMedia(hashes: ["aaa", "src"], ids: ["photo-a"], category: "violence", reason: "Graphic.")]
        XCTAssertEqual(ComposerFlags.flag(of: "photo-a", hashes: [], in: flagged)?.category, "violence", "by id (this visit)")
        XCTAssertNotNil(ComposerFlags.flag(of: "again", hashes: ["zzz", "src"], in: flagged), "the same chosen file")
        XCTAssertNotNil(ComposerFlags.flag(of: "again", hashes: ["aaa"], in: flagged), "the same prepared bytes")
        XCTAssertNil(ComposerFlags.flag(of: "other", hashes: ["bbb"], in: flagged))
        XCTAssertNil(ComposerFlags.flag(of: "unknown", hashes: [], in: []))
    }

    func testFlaggedTextStaysMarkedUntilItChanges() {
        let flag = FlaggedText(text: "I know where you live.", category: "threat", reason: "It looks like a threat of violence.")
        XCTAssertTrue(ComposerFlags.textFlagged(flag, text: "  I know where you live.\n"))
        XCTAssertFalse(ComposerFlags.textFlagged(flag, text: "See you at the market."))
        XCTAssertFalse(ComposerFlags.textFlagged(nil, text: "I know where you live."))
    }

    func testWhatABlockedAnswerFlags() {
        let both = PostModeration(category: "threat", reason: "r", flagged: ModerationFlagged(text: true, media: [1, 5, -1]))
        XCTAssertEqual(ComposerFlags.flaggedText(both, text: "Hi", mediaCount: 2)?.category, "threat")
        XCTAssertEqual(ComposerFlags.flaggedIndices(both, mediaCount: 2), [1], "indices within range only")
        // An older server without per-item answers: the text when there is no media.
        let older = PostModeration(category: "spam", reason: "r")
        XCTAssertNotNil(ComposerFlags.flaggedText(older, text: "Buy now", mediaCount: 0))
        XCTAssertNil(ComposerFlags.flaggedText(older, text: "Buy now", mediaCount: 1))
        XCTAssertEqual(ComposerFlags.flaggedIndices(older, mediaCount: 1), [])
        XCTAssertNil(ComposerFlags.flaggedText(both, text: "", mediaCount: 0), "no text, nothing to highlight")
        let item = ComposerFlags.flagged(both, id: "p", hashes: ["h", ""])
        XCTAssertEqual(item, FlaggedMedia(hashes: ["h"], ids: ["p"], category: "threat", reason: "r"))
    }

    func testPublishAnswerParsesFlaggedAndAttempt() {
        let moderation = PostModeration([
            "outcome": "block", "category": "violence", "reason": "r",
            "flagged": ["text": true, "media": [0, 2]], "attempt": ["strike": true],
        ])
        XCTAssertEqual(moderation?.flagged, ModerationFlagged(text: true, media: [0, 2]))
        XCTAssertEqual(moderation?.attemptStrike, true)
        XCTAssertNil(PostModeration(["outcome": "block"])?.flagged)
    }

    /// Flagged hashes are kept with the draft (and nothing when there are none).
    func testDraftKeepsFlaggedHashes() throws {
        let store = PostDraftStore.temporary()
        defer { try? FileManager.default.removeItem(at: store.directory) }
        let flagged = [FlaggedMedia(hashes: ["abc"], ids: ["photo-a"], category: "violence", reason: "Graphic.")]
        try store.save(StoredPostDraft(text: "Evening sky.", audience: "public", flagged: flagged))
        XCTAssertEqual(store.load()?.flagged, flagged)
        XCTAssertNil(StoredPostDraft(text: "x", audience: "met", flagged: []).flagged)
    }

    // MARK: Attempt rule (demo, like strikes.rs)

    func testOneAttemptGivesNoStrikeThreeWithinSevenDaysGiveOne() {
        var store = DemoModerationStore()
        XCTAssertFalse(store.attempt(postId: "a", category: "spam", reason: "r", now: now))
        XCTAssertFalse(store.attempt(postId: "b", category: "spam", reason: "r", now: now.addingTimeInterval(day)))
        XCTAssertEqual(store.standing(now: now).activeStrikes, 0)
        XCTAssertTrue(store.attempt(postId: "c", category: "spam", reason: "r", now: now.addingTimeInterval(2 * day)))
        let standing = store.standing(now: now.addingTimeInterval(2 * day))
        XCTAssertEqual(standing.activeStrikes, 1)
        XCTAssertEqual(standing.strikes.first?.source, "attempt")
        XCTAssertEqual(standing.strikes.first?.attemptsCounted, 3)
        // Counted attempts don't count again: the next one alone gives nothing.
        XCTAssertFalse(store.attempt(postId: "d", category: "spam", reason: "r", now: now.addingTimeInterval(3 * day)))
    }

    func testAttemptsOlderThanSevenDaysDoNotCount() {
        var store = DemoModerationStore()
        store.attempt(postId: "a", category: "spam", reason: "r", now: now)
        store.attempt(postId: "b", category: "spam", reason: "r", now: now.addingTimeInterval(8 * day))
        XCTAssertFalse(store.attempt(postId: "c", category: "spam", reason: "r", now: now.addingTimeInterval(9 * day)))
    }

    func testAThreatOfViolenceCountsAtOnce() {
        var store = DemoModerationStore()
        XCTAssertTrue(store.attempt(postId: "t", category: "threat", reason: "r", now: now))
        let strike = store.standing(now: now).strikes.first
        XCTAssertEqual(strike?.source, "attempt")
        XCTAssertEqual(strike?.attemptsCounted, 1)
        XCTAssertEqual(ModerationCopy.source(strike?.source, attempts: strike?.attemptsCounted),
                       "A post stopped before publishing (a threat of violence).")
    }

    /// A threat freezes at once, with one review request and no pause or next-step text beside it.
    func testAThreatFreezesWithOneReviewRequest() {
        var store = DemoModerationStore()
        store.attempt(postId: "t", category: "threat", reason: "r", now: now)
        let frozen = store.standing(now: now)
        XCTAssertTrue(frozen.suspended(now: now))
        XCTAssertNotNil(frozen.freeze)
        XCTAssertNil(frozen.freeze?.review)
        XCTAssertEqual(ModerationCopy.nextStep(frozen), "")
        XCTAssertEqual(ModerationCopy.restriction(frozen, now: now), "")
        XCTAssertEqual(ComposerCopy.restriction(frozen, now: now), L10n.Composer.restrictionReview)
        store.freezeReview()
        XCTAssertEqual(store.standing(now: now).freeze?.review, "open")
    }

    func testFreezeParsesFromTheServer() {
        let standing = ModerationStanding(["active_strikes": 1, "suspended": true, "freeze": ["id": "f", "category": "threat", "review": .null],
                                           "notices": [["id": "n", "kind": "account_frozen", "post_id": "p", "category": "threat", "link": "/?moderation=status"]]])
        XCTAssertEqual(standing?.freeze, AccountFreeze(id: "f"))
        let notice = standing?.notices.first
        XCTAssertEqual(notice.map(ModerationCopy.noticeTitle), "Your account was frozen")
        XCTAssertEqual(notice.map(ModerationCopy.bannerTitle), "Your account is frozen")
        XCTAssertNil(ModerationStanding(["active_strikes": 0, "freeze": .null])?.freeze)
    }

    func testOldStoresWithoutAttemptsStillLoad() throws {
        let old = Data(#"{"answers":{},"strikes":[],"reviews":["r1"]}"#.utf8)
        let store = try JSONDecoder().decode(DemoModerationStore.self, from: old)
        XCTAssertEqual(store.reviews, ["r1"])
        XCTAssertEqual(store.attempts, [])
        XCTAssertEqual(store.notices, [])
    }

    // MARK: Notices

    func testAReportHidesThePostWithAStrikeAndANotice() {
        var store = DemoModerationStore()
        store.hiddenByReport(postId: "seed hidden", category: "spam", reason: "r", now: now, noticeId: "n-1")
        let standing = store.standing(now: now)
        XCTAssertEqual(standing.activeStrikes, 1)
        XCTAssertEqual(standing.strikes.first?.source, "report")
        XCTAssertEqual(standing.notices.map(\.id), ["n-1"])
        XCTAssertEqual(standing.notices.first?.link, "/profile/own/posts/seed%20hidden?notice=n-1#posts")
        XCTAssertEqual(ModerationCopy.toAnnounce(standing, announced: []).map(\.id), ["n-1"])
        XCTAssertEqual(ModerationCopy.toAnnounce(standing, announced: ["n-1"]).map(\.id), [], "shown once")
        store.noticesSeen(["n-1"])
        XCTAssertEqual(ModerationCopy.toAnnounce(store.standing(now: now), announced: []).map(\.id), [], "seen: no banner")
        // Notices are kept 30 days in the standing.
        XCTAssertEqual(store.standing(now: now.addingTimeInterval(31 * day)).notices.count, 0)
        store.hiddenByReport(postId: "c1", category: "harassment", reason: "r", kind: "comment_hidden", now: now, noticeId: "n-2")
        XCTAssertEqual(store.notices.last?.link, "/?moderation=status")
    }

    func testNoticeLinks() {
        XCTAssertEqual(ModerationLink("/profile/own/posts/seed-hidden?notice=n-1#posts"), .ownPost(id: "seed-hidden", notice: "n-1"))
        XCTAssertEqual(ModerationLink("https://example.org/profile/own/posts/a%20b#posts"), .ownPost(id: "a b", notice: nil))
        XCTAssertEqual(ModerationLink("/?moderation=status"), .status)
        XCTAssertNil(ModerationLink("/profile/own"))
        XCTAssertTrue(ModerationLink.opensStatus(URL(string: "https://example.org/?moderation=status")!))
        XCTAssertFalse(ModerationLink.opensStatus(URL(string: "https://example.org/profile/own/posts/x")!))
    }

    func testSeenIdsForAPinnedPost() {
        let standing = ModerationStanding(activeStrikes: 1, notices: [
            ModerationNotice(id: "n-1", postId: "p1", category: "spam", link: "/profile/own/posts/p1?notice=n-1"),
            ModerationNotice(id: "n-2", postId: "p2", category: "spam", link: "/profile/own/posts/p2?notice=n-2"),
            ModerationNotice(id: "n-3", postId: "p1", category: "spam", seen: true, link: "/profile/own/posts/p1?notice=n-3"),
        ])
        XCTAssertEqual(ModerationCopy.seenIds(standing, notice: "n-1", postId: "p1"), ["n-1"])
        XCTAssertEqual(ModerationCopy.seenIds(standing, notice: "n-2", postId: "p1"), ["n-1", "n-2"])
        XCTAssertEqual(ModerationCopy.seenIds(nil, notice: nil, postId: "p1"), [])
    }

    func testStandingParsesNotesNextStepAndSources() {
        let standing = ModerationStanding([
            "active_strikes": 1, "next": "public_pause", "next_step": "From the server.",
            "strikes": [["id": "s1", "category": "spam", "reason": "x", "source": "attempt", "attempts_counted": 3]],
            "notices": [["id": "n-1", "kind": "post_hidden", "post_id": "p1", "category": "spam", "reason": "r",
                         "created_at": "2026-11-29T10:00:00Z", "seen": false, "link": "/profile/own/posts/p1?notice=n-1#posts"],
                        ["kind": "post_hidden"]],
        ])
        XCTAssertEqual(standing?.nextStep, "From the server.")
        XCTAssertEqual(ModerationCopy.nextStep(standing), "From the server.")
        XCTAssertEqual(standing?.strikes.first?.source, "attempt")
        XCTAssertEqual(standing?.strikes.first?.attemptsCounted, 3)
        XCTAssertEqual(standing?.notices.map(\.id), ["n-1"], "a notice without an id is dropped")
        XCTAssertEqual(standing?.notices.first?.seen, false)
    }

    func testBannerForAHiddenPost() {
        let notice = ModerationNotice(id: "n-1", postId: "p1", category: "spam", link: "/profile/own/posts/p1?notice=n-1#posts")
        let banner = InAppBanner.moderation(notice)
        XCTAssertEqual(banner.id, "moderation-n-1")
        XCTAssertEqual(banner.kind.label, "Moderation")
        XCTAssertEqual(banner.title, "Your post was hidden")
        XCTAssertEqual(banner.body, "It breaks the community guidelines. See why and appeal.")
        XCTAssertEqual(banner.target, .moderation(link: notice.link, notice: "n-1"))
        XCTAssertEqual(banner.spokenLabel, "Moderation: Your post was hidden. It breaks the community guidelines. See why and appeal.")
        var comment = notice
        comment.kind = "comment_hidden"
        XCTAssertEqual(InAppBanner.moderation(comment).title, "Your comment was hidden")
    }

    // MARK: Moderation status wording

    func testNextStepNamesSuspensionNeverDeletion() {
        XCTAssertEqual(ModerationCopy.nextStep(nil), "")
        XCTAssertEqual(ModerationCopy.nextStep(ModerationStanding(activeStrikes: 0)), "")
        let one = ModerationCopy.nextStep(ModerationStanding(activeStrikes: 1))
        XCTAssertTrue(one.contains("A second strike within that time means 7 days without public posting"))
        XCTAssertTrue(one.contains("it is not deleted"))
        XCTAssertTrue(ModerationCopy.nextStep(ModerationStanding(activeStrikes: 2)).hasPrefix("This is your second strike: 7 days without public posting."))
        XCTAssertEqual(ModerationCopy.nextStep(ModerationStanding(activeStrikes: 3)),
                       "Your account is suspended until a person has reviewed it. It is not deleted; only a person can decide about your account.")
        XCTAssertTrue(ModerationCopy.rules[2].contains("never deleted automatically"))
        XCTAssertTrue(ModerationCopy.rules[3].contains("Three stopped posts within 7 days count as one strike"))
    }

    func testStrikeSourcesAndRestrictions() {
        XCTAssertEqual(ModerationCopy.source("report", attempts: nil), "A post or comment of yours was reported and breaks the guidelines.")
        XCTAssertEqual(ModerationCopy.source("attempt", attempts: 3), "3 posts stopped before publishing within 7 days.")
        XCTAssertEqual(ModerationCopy.source("tag", attempts: nil), "Interest tags the check stopped before they were shown.")
        XCTAssertEqual(ModerationCopy.source(nil, attempts: nil), "")
        let week = now.addingTimeInterval(7 * day)
        XCTAssertEqual(ModerationCopy.restriction(ModerationStanding(activeStrikes: 2, publicPostsUntil: week), now: now, timeZone: utc),
                       "Public posting is paused until 22 January 2027. Met and Close friends posts work as usual.")
        let review = ModerationStanding(activeStrikes: 3, suspendedUntil: now.addingTimeInterval(30 * day), suspendedFlag: true, reviewPending: true)
        XCTAssertEqual(ModerationCopy.restriction(review, now: now, timeZone: utc),
                       "Posting and commenting are paused until a person has reviewed your account, not before 14 February 2027. Your account is not deleted. You can still read posts and chat.")
        XCTAssertEqual(ModerationCopy.restriction(ModerationStanding(activeStrikes: 1), now: now), "")
    }

    func testHiddenPostHeadingAndNotices() {
        XCTAssertEqual(ModerationCopy.hiddenHeading(removed: false, category: "harassment"),
                       "Hidden: this post was reported and breaks the community guidelines: Harassment or bullying")
        XCTAssertEqual(ModerationCopy.hiddenHeading(removed: true, category: "spam"),
                       "Hidden: a reviewer found that this post breaks the community guidelines: Spam or ads")
        XCTAssertEqual(ModerationCopy.hiddenHeading(removed: false, category: "none"),
                       "Hidden: this post was reported and breaks the community guidelines")
        let notice = ModerationNotice(id: "n", postId: "p", category: "harassment", link: "")
        XCTAssertEqual(ModerationCopy.noticeTitle(notice), "A post of yours was hidden")
        XCTAssertEqual(ModerationCopy.noticeDetail(notice), "It was reported and breaks the community guidelines: Harassment or bullying.")
        let message = ModerationNotice(id: "n", kind: "message_strike", postId: "m", category: "harassment", link: "")
        XCTAssertEqual(ModerationCopy.noticeTitle(message), "A message of yours breaks the guidelines")
        XCTAssertEqual(ModerationCopy.source("message", attempts: nil), "A message of yours was reported and breaks the guidelines.")
        for text in [ModerationCopy.hiddenHeading(removed: false, category: "spam"), ModerationCopy.noticeDetail(notice), ModerationCopy.bannerBody] {
            XCTAssertFalse(text.lowercased().contains("reported by"), "never who reported it")
            XCTAssertFalse(text.lowercased().contains("strike"), "the post shows no strike information")
        }
    }

    func testPinnedHiddenPost() {
        var hidden = Post(id: "h", authorId: "me", text: "x", time: "", audience: "met", liked: false, likes: 0, comments: [])
        hidden.status = PostStatus.restricted.rawValue
        let shown = Post(id: "s", authorId: "me", text: "y", time: "", audience: "met", liked: false, likes: 0, comments: [])
        XCTAssertEqual(HiddenPostPin.pinned(in: [shown, hidden], target: "h", own: true)?.id, "h")
        XCTAssertNil(HiddenPostPin.pinned(in: [shown, hidden], target: "s", own: true), "a published post isn't pinned as hidden")
        XCTAssertNil(HiddenPostPin.pinned(in: [hidden], target: "h", own: false), "only its author sees it")
        XCTAssertNil(HiddenPostPin.pinned(in: [hidden], target: nil, own: true))
    }
}
