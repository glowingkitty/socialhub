// The moderation UI's pure rules (docs/specs/posting.md "Strikes", "Reports", "Editing",
// "Comments", "Paid partnership"): the demo's stand-in check and its store (answers per version,
// strikes, standing), statements of reasons, the report sheet's wording, plain-text links in
// comments, the edited mark, blocked people, guideline sections and the core's moderation fields.
//
// Web counterparts: frontend/src/lib/demo-moderation.ts, StatementOfReasons.tsx, ReportSheet.tsx,
// PostComments.tsx (CommentText), PostEditDialog.tsx, blocks.ts, legal/LegalDocument.tsx,
// frontend/tests/components/moderation-ui.spec.ts, frontend/tests/flows/moderation.spec.ts
import XCTest
@testable import SocialHubKit

final class ModerationTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!

    func testEditRejectionExplainsTheRule() {
        XCTAssertEqual(EditCopy.failure(CoreError("post_edit_window_expired")), "Posts can only be edited for 12 hours.")
        XCTAssertEqual(EditCopy.failure(CoreError("post_edit_engagement_locked")), "Editing closes after 5 likes or 3 comments.")
        XCTAssertEqual(EditCopy.failure(CoreError("post_edit_changes_meaning")), "Public edits must keep the original meaning.")
    }

    func testPostEditVersionReadsCoreData() throws {
        let version = try XCTUnwrap(PostEditVersion([
            "revision": 0, "created_at": "2026-11-30T08:51:00Z",
            "text": "Meet for tea on Saturday.", "place": "Kiez Café",
        ]))
        XCTAssertEqual(version.id, 0)
        XCTAssertEqual(version.text, "Meet for tea on Saturday.")
        XCTAssertEqual(version.place, "Kiez Café")
        XCTAssertEqual(version.displayDate(timeZone: utc), "30 Nov 2026, 08:51")
    }

    // MARK: Demo check

    func testDemoCheckFindsTheFixedPhrasesPerCategory() {
        XCTAssertEqual(DemoModeration.check("You idiot").category, "harassment")
        XCTAssertEqual(DemoModeration.check("I KNOW WHERE YOU LIVE.").category, "threat")
        XCTAssertEqual(DemoModeration.check("Watch him bleed.").category, "violence")
        XCTAssertEqual(DemoModeration.check("Limited offer: buy now").category, "spam")
        XCTAssertEqual(DemoModeration.check("Limited offer: buy now").reason, "It looks like ad spam, or self-promotion in a comment.")
        XCTAssertFalse(DemoModeration.check("Sardines with lemon tonight.").breaks)
        XCTAssertEqual(DemoModeration.check("Sardines with lemon tonight.").category, "none")
    }

    func testCommentsHaveStricterSpamRules() {
        let text = "Check out my shop for more sardines"
        XCTAssertFalse(DemoModeration.check(text).breaks)
        let comment = DemoModeration.check(text, context: .comment)
        XCTAssertTrue(comment.breaks)
        XCTAssertEqual(comment.category, "spam")
    }

    func testPaidPromotionHintIsANudgeNotABlock() {
        let promo = "Sponsored by Lakeside Coffee: use my code LAKE10 for a free refill."
        XCTAssertTrue(DemoModeration.looksLikePaidPromotion(promo))
        XCTAssertFalse(DemoModeration.check(promo).breaks)
        // "#ad " needs the word to end (the check appends a space, like the web).
        XCTAssertTrue(DemoModeration.looksLikePaidPromotion("New lamp #ad"))
        XCTAssertFalse(DemoModeration.looksLikePaidPromotion("New lamp #adventure"))
        XCTAssertFalse(DemoModeration.looksLikePaidPromotion("Lovely morning at the market."))
    }

    // MARK: Demo store

    func testReportAnswersAreStoredPerVersion() {
        var store = DemoModerationStore()
        let first = store.report(id: "drawing", text: "Make something", revision: nil, category: .harassment, reportId: "r1")
        XCTAssertEqual(first.result, .allowed)
        XCTAssertFalse(first.stored)
        let again = store.report(id: "drawing", text: "Make something", revision: 0, category: .hate, reportId: "r2")
        XCTAssertEqual(again.result, .allowed)
        XCTAssertTrue(again.stored)
        XCTAssertEqual(again.category, "harassment")
        // An edited version is checked fresh.
        XCTAssertEqual(again.id, first.id)
        XCTAssertNotNil(first.reportedAt)
        XCTAssertEqual(store.receipt(id: "drawing", revision: 0)?.reportedAt, first.reportedAt)
        XCTAssertNil(store.receipt(id: "drawing", revision: 1))

        let edited = store.report(id: "drawing", text: "Make something", revision: 1, category: .other, reportId: "r3")
        XCTAssertFalse(edited.stored)
        XCTAssertEqual(edited.result, .review)
        let spam = store.report(id: "seed-spam", text: "Buy now", revision: nil, category: .other, reportId: "r4")
        XCTAssertEqual(spam.result, .removed)
        XCTAssertEqual(spam.category, "spam")
        store.humanReview("r1")
        store.humanReview("r1")
        XCTAssertEqual(store.reviews, ["r1"])
    }

    func testStrikesPauseThenSuspendPendingReview() {
        var store = DemoModerationStore()
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        store.hiddenByReport(postId: "p1", category: "spam", reason: "r", now: now)
        let one = store.standing(now: now)
        XCTAssertEqual(one.activeStrikes, 1)
        XCTAssertNil(one.publicPostsUntil)
        XCTAssertEqual(one.next, "public_pause")
        XCTAssertEqual(one.strikes.first?.statement?.decision, "strike")
        store.hiddenByReport(postId: "p2", category: "spam", reason: "r", now: now)
        let two = store.standing(now: now)
        XCTAssertEqual(two.publicPostsUntil, now.addingTimeInterval(7 * 86_400))
        XCTAssertTrue(two.publicPaused(now: now))
        XCTAssertEqual(two.restrictions.first?.decision, "public_pause")
        store.hiddenByReport(postId: "p3", category: "spam", reason: "r", now: now)
        let three = store.standing(now: now)
        XCTAssertTrue(three.suspended(now: now))
        XCTAssertTrue(three.reviewPending)
        XCTAssertNil(three.publicPostsUntil)
        XCTAssertEqual(three.restrictions.first?.decision, "suspended")
        XCTAssertNil(three.restrictions.first?.appeal?.route)
        // Strikes count for 30 days.
        XCTAssertEqual(store.standing(now: now.addingTimeInterval(31 * 86_400)).activeStrikes, 0)
        store.appeal(postId: "p2")
        XCTAssertEqual(store.strikes.map(\.appeal), [nil, "pending", nil])
    }

    func testStoreRoundTripsThroughJSON() throws {
        var store = DemoModerationStore()
        _ = store.report(id: "a", text: "idiot", revision: nil, category: .harassment, reportId: "r")
        store.attempt(postId: "a", category: "threat", reason: "x")
        store.hiddenByReport(postId: "b", category: "spam", reason: "y")
        let decoded = try JSONDecoder().decode(DemoModerationStore.self, from: JSONEncoder().encode(store))
        XCTAssertEqual(decoded, store)
    }

    // MARK: Statement of reasons

    func testStatementWording() {
        let removed = DemoModeration.statement("removed", category: "harassment", reason: "It looks like harassment or bullying of a person.", postId: "post-1")
        XCTAssertEqual(removed.guideline, "/legal/guidelines#harassment")
        XCTAssertEqual(removed.appeal?.route, "/posts/post-1/appeal")
        XCTAssertEqual(StatementCopy.decided(removed, noun: .post), "Your post was removed. Only you can see it.")
        XCTAssertEqual(StatementCopy.decided(removed, noun: .comment), "Your comment was removed. Only you can see it.")
        XCTAssertEqual(StatementCopy.why(removed), "Harassment or bullying. It looks like harassment or bullying of a person. ")
        XCTAssertEqual(StatementCopy.guidelineLink(removed), "Read the guideline: Harassment or bullying")
        XCTAssertEqual(StatementCopy.guidelineSection(removed), "harassment")
        XCTAssertTrue(StatementCopy.howItWasDecided(removed).hasPrefix("This decision was made automatically by our moderation system."))
        XCTAssertTrue(StatementCopy.appealable(removed, canAppeal: true, sent: nil))
        XCTAssertFalse(StatementCopy.appealable(removed, canAppeal: true, sent: "pending"))
        XCTAssertFalse(StatementCopy.appealable(removed, canAppeal: false, sent: nil))

        let edit = DemoModeration.statement("not_published", category: "spam", reason: "x", postId: "p")
        XCTAssertEqual(StatementCopy.decided(edit, noun: .edit), "Your edit wasn’t published. Your post shows the previous version.")
        XCTAssertEqual(StatementCopy.decided(edit, noun: .comment), "Your comment wasn’t published. Only you can see it.")
        XCTAssertEqual(StatementCopy.decided(edit, noun: .post), "Your post wasn’t published.")

        let suspended = DemoModeration.statement("suspended", category: "", reason: "Three strikes.")
        XCTAssertEqual(suspended.guideline, "/legal/guidelines#rules")
        XCTAssertEqual(StatementCopy.decided(suspended, noun: .account), "Your account is suspended.")
        XCTAssertEqual(StatementCopy.guidelineLink(suspended), "Read the guideline")
        XCTAssertFalse(StatementCopy.appealable(suspended, canAppeal: true, sent: nil))

        XCTAssertEqual(StatementCopy.appealState("pending"), "You appealed. A person is reviewing it.")
        XCTAssertEqual(StatementCopy.appealState("upheld"), "Your appeal was accepted.")
        XCTAssertEqual(StatementCopy.appealState("rejected"), "A person reviewed your appeal and kept the decision.")
        // With the decision date (7 Dec 2026): that a person decided and when, never who.
        let decided = Date(timeIntervalSince1970: 1_796_637_600) // 2026-12-07T10:00:00Z
        let utc = TimeZone(identifier: "UTC")!
        XCTAssertEqual(StatementCopy.appealDate(decided, timeZone: utc), "7 December 2026")
        XCTAssertTrue(StatementCopy.appealState("rejected", decidedAt: decided).hasPrefix("A person reviewed your appeal on "))
        XCTAssertTrue(StatementCopy.appealState("rejected", decidedAt: decided).hasSuffix(" and kept the decision."))
        XCTAssertTrue(StatementCopy.appealState("upheld", decidedAt: decided).hasSuffix(" and accepted it."))
        let strike = ModerationStrike(["category": "spam", "reason": "x", "appeal": "rejected",
                                       "appeal_decided_at": "2026-12-07T10:00:00Z"])
        XCTAssertEqual(strike.appealDecidedAt, decided)
        XCTAssertEqual(StatementCopy.categoryLabel("nope"), "Our community guidelines")
    }

    func testStatementFromTheServer() {
        let json: JSONValue = [
            "decision": "removed", "category": "none", "reason": "", "guideline": "/legal/guidelines#rules", "automated": false,
            "appeal": ["how": "Reply to the email."],
        ]
        let statement = ModerationStatement(json)!
        XCTAssertFalse(StatementCopy.hasWhy(statement))
        XCTAssertEqual(StatementCopy.howItWasDecided(statement), "A person made this decision.")
        XCTAssertNil(statement.appeal?.route)
        XCTAssertNil(ModerationStatement(.null))
    }

    // MARK: Report sheet

    func testReportSheetWording() {
        XCTAssertEqual(ReportCategory.allCases.map(\.label), [
            "Harassment", "Hate", "Threat of violence", "Violence", "Sexual content", "Intimate image shared without consent",
            "Threatening to share intimate images (sextortion)", "Fake or AI image of me", "Child safety", "Spam or ads", "Other",
        ])
        XCTAssertEqual(ReportSheetCopy.title(nil, noun: .comment), "Report comment")
        let removed = ReportAnswer(id: "r", result: .removed, category: "spam")
        XCTAssertEqual(ReportSheetCopy.title(removed, noun: .post), "Removed — it breaks the community guidelines")
        XCTAssertEqual(ReportSheetCopy.answer(removed), "Thanks for reporting. It’s hidden for everyone now (spam or ads).")
        XCTAssertFalse(ReportSheetCopy.offersHide(removed))
        XCTAssertTrue(ReportSheetCopy.offersReview(removed))
        let expired = ReportAnswer(["id": "", "result": "allowed", "reported_at": "2026-04-15T12:15:00Z"])!
        XCTAssertNotNil(expired.reportedAt)
        XCTAssertTrue(ReportSheetCopy.offersHide(expired))
        XCTAssertFalse(ReportSheetCopy.offersReview(expired))
        let allowed = ReportAnswer(id: "r", result: .allowed, category: "harassment", stored: true)
        XCTAssertEqual(ReportSheetCopy.title(allowed, noun: .comment), "This comment doesn’t break the community guidelines")
        XCTAssertEqual(ReportSheetCopy.stored(.post), "This post was checked before. This is the same answer.")
        let review = ReportAnswer(id: "r", result: .review)
        XCTAssertEqual(ReportSheetCopy.title(review, noun: .post), "We’ll have a person look at it")
        XCTAssertFalse(ReportSheetCopy.offersReview(review))
        XCTAssertEqual(ReportSheetCopy.hide(.post, hidden: true), "Post hidden")
        XCTAssertEqual(ReportSheetCopy.hide(.comment, hidden: false), "Hide this comment")
        XCTAssertTrue(ReportSheetCopy.note(encrypted: true, noun: .post, author: "Rowan").hasPrefix("This post is end-to-end encrypted."))
        XCTAssertEqual(ReportSheetCopy.note(encrypted: false, noun: .post, author: "Rowan"), "Rowan isn’t told who reported it. ")
        XCTAssertTrue(ReportSheetCopy.gone(answer: removed, hidden: false, blocked: false))
        XCTAssertFalse(ReportSheetCopy.gone(answer: allowed, hidden: false, blocked: false))
        XCTAssertTrue(ReportSheetCopy.gone(answer: allowed, hidden: false, blocked: true))
        XCTAssertEqual(ReportSheetCopy.failure(CoreError("429 rate_limited")), "You sent many reports recently. Try again later.")
    }

    func testReportArgsAndAnswerFromTheCore() {
        XCTAssertEqual(LiveModerationArgs.report(id: "p", category: .spam, hide: false),
                       ["kind": "post", "id": "p", "category": "spam", "hide": false])
        let answer = ReportAnswer(["id": "r1", "result": "removed", "category": "spam", "reason": "x", "stored": true, "hidden": false])
        XCTAssertEqual(answer, ReportAnswer(id: "r1", result: .removed, category: "spam", reason: "x", stored: true))
    }

    // MARK: Editing

    func testEditArgsAndResult() {
        XCTAssertEqual(LiveModerationArgs.edit(id: "p", text: "New", location: nil), ["id": "p", "text": "New"])
        XCTAssertEqual(LiveModerationArgs.edit(id: "p", text: nil, location: .some(nil)), ["id": "p", "location": .null])
        let place = PostLocation(precision: "exact", label: "Here", latitude: 52.5, longitude: 13.4)
        XCTAssertEqual(LiveModerationArgs.edit(id: "p", text: nil, location: .some(place))["location"]["lat_e6"].double, 52_500_000)
        let blocked = EditResult(["status": "blocked", "applied": false, "moderation": [
            "statement": ["decision": "not_published", "category": "spam", "reason": "x", "guideline": "/legal/guidelines#spam", "automated": true],
        ]])
        XCTAssertFalse(blocked.applied)
        XCTAssertEqual(blocked.statement?.category, "spam")
        XCTAssertTrue(EditResult(["status": "held", "applied": false]).held)
        XCTAssertTrue(EditResult(["status": "published", "applied": true, "revision": 2]).applied)
    }

    func testEditCanSaveAndCount() {
        let post = Post(id: "p", authorId: "me", text: "Sardines", time: "", audience: "public", image: nil, imageAlt: nil, video: nil,
                        mediaLayout: nil, ai: nil, liked: false, likes: 0, comments: [], location: nil)
        XCTAssertFalse(EditCopy.canSave(text: "Sardines", location: nil, post: post, saving: false))
        XCTAssertTrue(EditCopy.canSave(text: "Sardines with lemon", location: nil, post: post, saving: false))
        XCTAssertFalse(EditCopy.canSave(text: "Sardines with lemon", location: nil, post: post, saving: true))
        XCTAssertFalse(EditCopy.canSave(text: "  ", location: nil, post: post, saving: false))
        XCTAssertFalse(EditCopy.canSave(text: String(repeating: "a", count: 2201), location: nil, post: post, saving: false))
        XCTAssertNil(EditCopy.count(String(repeating: "a", count: 2000)))
        XCTAssertEqual(EditCopy.count(String(repeating: "a", count: 2050)), "2,050 / 2,200")
        XCTAssertEqual(EditCopy.failure(CoreError("503 moderation_unavailable")), "Your edit couldn’t be checked right now. Nothing changed. Try again later.")
    }

    func testEditedMark() {
        let date = ISO8601DateFormatter().date(from: "2026-11-30T09:12:00Z")!
        XCTAssertEqual(EditedMark.title(date, timeZone: utc), "Edited 30 Nov 2026, 09:12")
        XCTAssertEqual(EditedMark.commentTitle(date, timeZone: utc), "Edited 30/11/2026, 09:12:00")
    }

    // MARK: Comments

    func testLinksOpenOnlyFromPeopleWhoHaveMetTheAuthor() {
        let segments = CommentLinks.segments("Lemon zest helps, see https://example.org/zest.")
        XCTAssertEqual(segments.map(\.text), ["Lemon zest helps, see ", "https://example.org/zest", "."])
        XCTAssertEqual(segments[1].url?.absoluteString, "https://example.org/zest")
        let bare = CommentLinks.segments("My recipe: example.org/toast and www.example.org")
        XCTAssertEqual(bare.filter(\.isLink).map(\.text), ["example.org/toast", "www.example.org"])
        XCTAssertEqual(bare.filter(\.isLink).map { $0.url?.absoluteString }, ["https://example.org/toast", "https://www.example.org"])
        XCTAssertEqual(CommentLinks.segments("No link here, just example.org").filter(\.isLink).count, 0)
        XCTAssertTrue(CommentLinks.opens(Comment(id: "a", author: "Lena", text: "")))
        XCTAssertTrue(CommentLinks.opens(Comment(id: "a", author: "Lena", text: "", metAuthor: true)))
        XCTAssertFalse(CommentLinks.opens(Comment(id: "b", author: "Rowan", text: "", metAuthor: false)))
    }

    func testCommentMenuAndOwnership() {
        XCTAssertEqual(CommentCopy.actions(own: false, ownPost: true), ["report", "delete"])
        XCTAssertEqual(CommentCopy.actions(own: false, ownPost: false), ["report"])
        XCTAssertEqual(CommentCopy.actions(own: true, ownPost: false), ["delete"])
        XCTAssertTrue(CommentCopy.isOwn(Comment(id: "a", author: "Alex", text: ""), meId: "me", meName: "Alex"))
        XCTAssertTrue(CommentCopy.isOwn(Comment(id: "a", author: "x", text: "", authorId: "me"), meId: "me", meName: "Alex"))
        XCTAssertFalse(CommentCopy.isOwn(Comment(id: "a", author: "Alex", text: "", authorId: "lena"), meId: "me", meName: "Alex"))
        XCTAssertEqual(CommentCopy.deleteBody(own: false, author: "Rowan"), "Rowan’s comment is removed from your post for everyone.")
    }

    func testLocalCommentsSettleAfterTheCheck() {
        let pending = LocalComment(comment: Comment(id: "pending-1", author: "Alex", text: "Hi"), state: .pending)
        XCTAssertEqual(LocalComment.settle([pending], pendingId: "pending-1", result: ReplyResult(id: "c1")), [])
        let statement = DemoModeration.statement("not_published", category: "spam", reason: "x", postId: "c1")
        let blocked = LocalComment.settle([pending], pendingId: "pending-1", result: ReplyResult(id: "c1", status: "blocked", statement: statement))
        XCTAssertEqual(blocked.map(\.state), [.blocked])
        XCTAssertEqual(blocked.first?.id, "c1")
        XCTAssertEqual(blocked.first?.statement, statement)
        XCTAssertEqual(LocalComment.settle([pending], pendingId: "pending-1", result: ReplyResult(id: "c1", status: "held")).map(\.state), [.held])
    }

    func testRepliesCarryAuthorMetAndEdits() {
        let rows: [JSONValue] = [
            ["id": "c2", "author": "rowan", "author_id": "u2", "text": "Two", "body_access": "available", "met_author": false],
            ["id": "c1", "author": "lena", "author_id": "u1", "text": "One", "body_access": "available", "met_author": true,
             "edited_at": "2026-11-30T09:12:00Z", "created_at": "2026-11-30T09:10:00Z"],
            ["id": "c0", "author": "x", "body_access": "sealed"],
        ]
        let comments = LivePosts.comments(rows) { "acct:" + $0 }
        XCTAssertEqual(comments.map(\.id), ["c1", "c2"])
        XCTAssertEqual(comments[0].authorId, "acct:u1")
        XCTAssertEqual(comments[0].metAuthor, true)
        XCTAssertNotNil(comments[0].editedAt)
        XCTAssertEqual(comments[0].createdAt, LivePosts.date("2026-11-30T09:10:00Z"))
        XCTAssertNil(comments[1].createdAt)
        XCTAssertEqual(comments[1].metAuthor, false)
        // A comment inherits the post's audience.
        XCTAssertEqual(LivePosts.replyArgs(parent: "p", audience: "close", text: "Hi")["audience"], "close")
    }

    // MARK: Posts from the core

    func testPostViewCarriesRevisionPaidStatementAndAppeal() {
        let json: JSONValue = [
            "id": "p1", "text": "Hello", "body_access": "available", "visibility": "met", "audience_kind": "met",
            "created_at": "2026-11-30T08:00:00Z", "revision": 2, "edited_at": "2026-11-30T09:12:00Z", "paid_partnership": true,
            "status": "restricted", "appeal": ["id": "a1", "status": "pending"],
            "moderation": ["reason": "x", "statement": ["decision": "removed", "category": "harassment", "reason": "x",
                                                        "guideline": "/legal/guidelines#harassment", "automated": true]],
        ]
        let post = LivePosts.post(json, authorId: "me")!
        XCTAssertEqual(post.revision, 2)
        XCTAssertNotNil(post.editedAt)
        XCTAssertEqual(post.paidPartnership, true)
        XCTAssertEqual(post.status, "restricted")
        XCTAssertEqual(post.statement?.decision, "removed")
        XCTAssertEqual(post.appeal, PostAppeal(id: "a1", status: "pending"))
        let waiting = LivePosts.post(["id": "p2", "text": "Ad", "body_access": "available", "visibility": "public",
                                      "status": "awaiting_paid_answer"], authorId: "me")!
        XCTAssertEqual(waiting.status, PostStatus.awaitingPaidAnswer.rawValue)
        // The question replaces the status note.
        XCTAssertNil(PostStatusNote.make(waiting, own: true))
    }

    func testPublishWithPaidPartnershipAndTheWaitingOutcome() {
        let args = LivePosts.publishArgs(text: "Ad", audience: "public", location: nil, handles: [], paidPartnership: true)
        XCTAssertEqual(args["paid_partnership"], true)
        XCTAssertEqual(LivePosts.publishArgs(text: "x", audience: "met", location: nil, handles: [])["paid_partnership"], .null)
        let outcome = PublishOutcome(id: "p", status: "needs_paid_promotion_answer")
        XCTAssertTrue(outcome.needsPaidAnswer)
        XCTAssertFalse(outcome.held)
        XCTAssertFalse(outcome.blocked)
    }

    func testStandingFromTheServerWithRestrictionsAndReview() {
        let standing = ModerationStanding([
            "active_strikes": 3, "suspended": true, "review_pending": true, "next": "suspension",
            "strikes": [["id": "s1", "post_id": "p1", "category": "spam", "reason": "x", "created_at": "2026-11-29T10:00:00Z",
                         "expires_at": "2026-12-29T10:00:00Z", "appeal": "pending",
                         "statement": ["decision": "strike", "category": "spam", "reason": "x", "guideline": "/legal/guidelines#spam", "automated": true]]],
            "restrictions": [["decision": "suspended", "category": "", "reason": "Three strikes.", "guideline": "/legal/guidelines#rules", "automated": true]],
        ])!
        XCTAssertTrue(standing.suspended())
        XCTAssertEqual(standing.strikes.first?.postId, "p1")
        XCTAssertEqual(standing.strikes.first?.appeal, "pending")
        XCTAssertEqual(standing.restrictions.first?.decision, "suspended")
        XCTAssertEqual(ComposerCopy.restriction(standing),
                       "Posting is paused for your account. You can post again once a person has reviewed it.")
        XCTAssertEqual(ModerationCopy.count(1), "1 active strike")
        XCTAssertEqual(ModerationCopy.count(3), "3 active strikes")
        XCTAssertEqual(ModerationCopy.dates(standing.strikes[0], timeZone: utc), "Given 29 November 2026 · Counts until 29 December 2026")
    }

    // MARK: Paid partnership, blocks, guidelines

    func testPaidPartnershipMenuWording() {
        XCTAssertEqual(PaidPartnershipCopy.menuItem(paid: false), "Mark as paid partnership")
        XCTAssertEqual(PaidPartnershipCopy.menuItem(paid: true), "Remove paid partnership label")
    }

    func testBlockedPeopleMergeTheSyncedList() {
        XCTAssertEqual(BlockedPeople.adding("lena", to: ["amina"]), ["amina", "lena"])
        XCTAssertEqual(BlockedPeople.adding("amina", to: ["amina"]), ["amina"])
        XCTAssertEqual(BlockedPeople.merged(["amina"], synced: ["blocked_people": ["lena", "amina", 3]]), ["amina", "lena"])
        XCTAssertNil(BlockedPeople.merged(["amina"], synced: ["hide_ai_media": true]))
        XCTAssertEqual(BlockedPeople.preference(["a"]), ["a"])
    }

    func testGuidelineSections() {
        XCTAssertEqual(GuidelineSections.slug("Harassment and bullying."), "harassment-and-bullying")
        XCTAssertEqual(GuidelineSections.slug("The same rules for everyone and everything"), "the-same-rules-for-everyone-and-everything")
        XCTAssertEqual(GuidelineSections.section("harassment"), "harassment-and-bullying")
        XCTAssertEqual(GuidelineSections.section("/legal/guidelines#spam"), "ads-and-spam")
        XCTAssertEqual(GuidelineSections.section(nil), "the-same-rules-for-everyone-and-everything")
        XCTAssertEqual(GuidelineSections.itemAnchor("**Harassment and bullying.** Insulting, shaming…"), "harassment-and-bullying")
        XCTAssertEqual(GuidelineSections.itemAnchor("**Hate.** Attacking…"), "hate")
        XCTAssertNil(GuidelineSections.itemAnchor("Plain item"))
    }
}
