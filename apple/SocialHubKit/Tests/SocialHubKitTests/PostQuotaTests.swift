// The plan quota line, the draft's cost and the limit-reached sentences (web post-quota.ts and
// tests/unit/post-quota.spec.ts), and `post_quota` / `video_minutes` against the fake core.
import XCTest
@testable import SocialHubKit

final class PostQuotaTests: XCTestCase {
    let now = LivePosts.date("2026-11-28T10:00:00Z")!
    func photo() -> PreparedPostMedia { PreparedPostMedia(kind: .image, fileExtension: "jpg", width: 1280, height: 960) }
    func clip(_ seconds: Double) -> PreparedPostMedia {
        PreparedPostMedia(kind: .video, fileExtension: "mp4", width: 1280, height: 720, duration: seconds)
    }
    func own(_ id: String, _ audience: String, _ at: String, author: String = "me") -> Post {
        var post = Post.composed(id: id, authorId: author, text: id, time: "", audience: audience)
        post.createdAt = LivePosts.date(at)
        return post
    }

    /// Videos have their own allowance and no longer take photo units (the "5 of 5" block, owner
    /// report 29 Nov 2026; web unit post-quota.spec.ts).
    func testADraftCostsWhatTheServerCounts() {
        let quota = PostQuota.fixture(posts: [], meId: "me", now: now) { _ in true }
        XCTAssertEqual(QuotaCopy.videoMinutes([photo(), clip(75), clip(10)]), 3)
        // One new post whatever its photos (owner decisions, 23 Dec 2026).
        XCTAssertEqual(QuotaCopy.cost(audience: "public", media: [photo(), photo(), photo(), photo()], quota: quota),
                       [.posts: 1, .publicMedia: 4])
        // A public video takes 5 photo units; there is no separate video allowance.
        XCTAssertEqual(QuotaCopy.cost(audience: "public", media: [clip(75)], quota: quota), [.posts: 1, .publicMedia: 5])
        XCTAssertEqual(QuotaCopy.cost(audience: "public", media: [photo(), clip(75)], quota: quota), [.posts: 1, .publicMedia: 6])
        // A private video is one private item, nothing public.
        XCTAssertEqual(QuotaCopy.cost(audience: "met", media: [photo(), clip(75)], quota: quota), [.posts: 1, .privateMedia: 2])
        XCTAssertEqual(QuotaCopy.cost(audience: "close", media: [], quota: quota), [.posts: 1, .privateMedia: 0])
        var full = quota
        full.quotas[.publicMedia]?.day = QuotaPeriod(kind: .day, limit: 5, used: 1, resetsAt: LivePosts.date("2026-11-29T00:00:00Z")!)
        XCTAssertEqual(QuotaCopy.exceeded(full, cost: QuotaCopy.cost(audience: "public", media: [clip(42)], quota: full), now: now), .publicMedia)
        XCTAssertNil(QuotaCopy.exceeded(full, cost: QuotaCopy.cost(audience: "public", media: [photo(), photo()], quota: full), now: now))
        XCTAssertNil(QuotaCopy.exceeded(full, cost: QuotaCopy.cost(audience: "met", media: [clip(42)], quota: full), now: now))
        XCTAssertEqual(quota.photoUnits, 1)
        XCTAssertEqual(quota.videoUnits, 5)
        XCTAssertFalse(QuotaName.allCases.map(\.rawValue).contains("videos"))
        XCTAssertFalse(QuotaName.allCases.map(\.rawValue).contains("video_minutes"))
    }

    func testTheFixtureQuotaCountsThisDevicesPostsAsNewPosts() {
        let posts = [own("a", "public", "2026-11-28T08:00:00Z"), own("b", "public", "2026-11-27T08:00:00Z"),
                     own("c", "met", "2026-11-28T07:00:00Z"), own("d", "close", "2026-10-30T08:00:00Z"),
                     own("e", "met", "2026-11-28T08:00:00Z", author: "lena"), own("fixture", "met", "2026-11-28T08:00:00Z")]
        let q = PostQuota.fixture(posts: posts, meId: "me", now: now) { $0.id != "fixture" }
        XCTAssertEqual(q.plan, "free")
        // Free publishes nothing: no new-post cap; its reply numbers stay.
        XCTAssertNil(q.quotas[.posts]?.day)
        XCTAssertEqual(q.quotas[.publicPosts]?.day, QuotaPeriod(kind: .day, limit: 10, used: 0, resetsAt: LivePosts.date("2026-11-29T00:00:00Z")!))
        XCTAssertEqual(q.quotas[.privatePosts]?.month?.limit, 300)
        XCTAssertNil(q.quotas[.privatePosts]?.day)
        let plus = BillingStatus.catalogFixture[1]
        let p = PostQuota.fixture(posts: posts, meId: "me", now: now, billingPlan: plus) { $0.id != "fixture" }
        XCTAssertEqual(p.plan, "plus")
        // Today's own posts, public and private together: a and c.
        XCTAssertEqual(p.quotas[.posts]?.day, QuotaPeriod(kind: .day, limit: 10, used: 2, resetsAt: LivePosts.date("2026-11-29T00:00:00Z")!))
        XCTAssertNil(p.quotas[.posts]?.month)
        XCTAssertEqual(p.tightest(.posts)?.left, 8)
        // Replies are not posts.
        XCTAssertEqual(p.quotas[.publicPosts]?.month?.used, 0)
        XCTAssertEqual(p.quotas[.privatePosts]?.month?.used, 0)
        XCTAssertEqual(p.quotas[.publicMedia]?.month?.limit, 45)
    }

    func testTheNoteTheCheckAndTheFriendlySentences() {
        let plus = BillingStatus.catalogFixture[1]
        var q = PostQuota.fixture(posts: [], meId: "me", now: now, billingPlan: plus) { _ in true }
        let tomorrow = LivePosts.date("2026-11-29T00:00:00Z")!
        let december = LivePosts.date("2026-12-01T00:00:00Z")!
        q.quotas[.publicMedia]?.day = QuotaPeriod(kind: .day, limit: 15, used: 14, resetsAt: tomorrow)
        XCTAssertEqual(QuotaCopy.note(q, audience: "public", now: now), "")
        XCTAssertEqual(QuotaCopy.note(q, audience: "met", now: now), "")
        XCTAssertEqual(QuotaCopy.note(nil, audience: "public", now: now), "")
        XCTAssertEqual(QuotaCopy.noteAt, 2)
        q.quotas[.posts]?.day = QuotaPeriod(kind: .day, limit: 10, used: 8, resetsAt: tomorrow)
        XCTAssertEqual(QuotaCopy.note(q, audience: "public", now: now), "2 new posts left today. More tomorrow.")
        // Public and private posts share the daily count.
        XCTAssertEqual(QuotaCopy.note(q, audience: "met", now: now), "2 new posts left today. More tomorrow.")
        q.quotas[.posts]?.day = QuotaPeriod(kind: .day, limit: 10, used: 9, resetsAt: tomorrow)
        XCTAssertEqual(QuotaCopy.note(q, audience: "close", now: now), "1 new post left today. More tomorrow.")
        var relaxedNote = q
        relaxedNote.enforced = false
        XCTAssertEqual(QuotaCopy.note(relaxedNote, audience: "public", now: now), "")
        XCTAssertEqual(QuotaCopy.note(q, audience: "public", now: LivePosts.date("2026-11-29T00:00:01Z")!), "")
        q.quotas[.posts]?.day = QuotaPeriod(kind: .day, limit: 10, used: 10, resetsAt: tomorrow)
        XCTAssertEqual(QuotaCopy.note(q, audience: "public", now: now), "")
        XCTAssertEqual(QuotaCopy.exceeded(q, cost: QuotaCopy.cost(audience: "public", media: [], quota: q), now: now), .posts)
        XCTAssertEqual(QuotaCopy.exceeded(q, cost: QuotaCopy.cost(audience: "met", media: [], quota: q), now: now), .posts)
        XCTAssertEqual(QuotaCopy.limitMessage(.posts, quota: q),
                       "That’s 10 posts today. You can post again tomorrow. Your draft is still here.")
        q.quotas[.posts]?.day = QuotaPeriod(kind: .day, limit: 10, used: 0, resetsAt: tomorrow)

        let photos = [photo(), photo()]
        XCTAssertNil(QuotaCopy.exceeded(q, cost: QuotaCopy.cost(audience: "public", media: [photo()], quota: q), now: now))
        XCTAssertEqual(QuotaCopy.exceeded(q, cost: QuotaCopy.cost(audience: "public", media: photos, quota: q), now: now), .publicMedia)
        XCTAssertNil(QuotaCopy.exceeded(q, cost: QuotaCopy.cost(audience: "met", media: photos, quota: q), now: now))
        var relaxed = q
        relaxed.enforced = false
        XCTAssertNil(QuotaCopy.exceeded(relaxed, cost: QuotaCopy.cost(audience: "public", media: photos, quota: q), now: now))
        XCTAssertEqual(QuotaCopy.limitMessage(.publicMedia, quota: q),
                       "This post has more public photos and videos than you have left today: 1 of 15 photo units. Remove some, share it with Met or Close friends, or post it publicly tomorrow. Your draft is still here.")
        XCTAssertEqual(QuotaCopy.limitMessage(.publicMedia, quota: q, hasVideo: true),
                       "This post has more public photos and videos than you have left today: 1 of 15 photo units (1 video counts as 5 photos). Remove some, share it with Met or Close friends, or post it publicly tomorrow. Your draft is still here.")
        // Replies have their own counts (wire names public_posts and private_posts).
        q.quotas[.publicPosts]?.day = QuotaPeriod(kind: .day, limit: 15, used: 15, resetsAt: tomorrow)
        XCTAssertEqual(QuotaCopy.limitMessage(.publicPosts, quota: q),
                       "That’s 15 public replies today. You can reply publicly again tomorrow.")
        q.quotas[.privatePosts]?.month = QuotaPeriod(kind: .month, limit: 300, used: 300, resetsAt: december)
        XCTAssertEqual(QuotaCopy.limitMessage(.privatePosts, quota: q),
                       "That’s 300 replies to Met and Close friends this month. You can reply again on 1 December.")
        XCTAssertTrue(QuotaCopy.limitMessage(.uploadBytes, quota: q).contains("3 GB this month"))
        XCTAssertEqual(QuotaCopy.limitMessage(.publicPosts, quota: nil), "You’ve reached a limit of your plan for now. Your draft is still here.")
        XCTAssertEqual(QuotaCopy.quotaError(CoreError("429: quota_posts")), .posts)
        XCTAssertEqual(QuotaCopy.quotaError(CoreError("429: quota_public_posts")), .publicPosts)
        XCTAssertEqual(QuotaCopy.quotaError(CoreError("429: quota_private_posts")), .privatePosts)
        XCTAssertNil(QuotaCopy.quotaError(CoreError("429: post_rate_limited")))
        var promo = q
        promo.plan = "plus"
        promo.promoUntil = LivePosts.date("2026-12-28T10:00:00Z")
        XCTAssertEqual(QuotaCopy.promoNote(promo, timeZone: TimeZone(identifier: "UTC")!), "Plus until 28 December 2026, a launch gift.")
        XCTAssertEqual(QuotaCopy.promoNote(q), "")
    }

    func testParsesTheServersQuota() {
        let json: JSONValue = [
            "plan": "plus", "own_plan": "free", "promo_until": "2026-12-28T10:00:00+00:00", "enforced": true,
            "units": ["photo": 1, "video": 5],
            "quotas": [
                "posts": ["month": .null, "day": ["limit": 10, "used": 3, "left": 7, "resets_at": "2026-11-29T00:00:00+00:00"]],
                "public_posts": ["month": ["limit": 400, "used": 12, "left": 388, "resets_at": "2026-12-01T00:00:00+00:00"],
                                 "day": ["limit": 15, "used": 1, "left": 14, "resets_at": "2026-11-29T00:00:00+00:00"]],
                "private_posts": ["month": ["limit": 1000, "used": 0, "left": 1000, "resets_at": "2026-12-01T00:00:00+00:00"], "day": .null],
            ],
        ]
        let q = PostQuota(json)
        XCTAssertEqual(q?.plan, "plus")
        XCTAssertEqual(q?.ownPlan, "free")
        XCTAssertNotNil(q?.promoUntil)
        XCTAssertEqual(q?.tightest(.posts)?.left, 7)
        XCTAssertEqual(q?.tightest(.posts)?.kind, .day)
        XCTAssertNil(q?.quotas[.posts]?.month)
        XCTAssertEqual(q?.tightest(.publicPosts)?.left, 14)
        XCTAssertNil(q?.quotas[.privatePosts]?.day)
        XCTAssertNil(q?.quotas[.uploadBytes]?.month)
        XCTAssertEqual(q?.videoUnits, 5)
        XCTAssertNil(PostQuota(.null))
    }
}

@MainActor
final class LiveQuotaTests: XCTestCase {
    var bridge: FakeBridge!

    override func setUp() async throws {
        bridge = FakeBridge()
    }

    func testPostQuotaReadsTheCoreAndPublishSendsVideoMinutes() async throws {
        let defaults = UserDefaults(suiteName: "LiveQuotaTests-\(UUID().uuidString)")!
        let store = LocalProfileStore(defaults: defaults)
        store.accept(name: "ari")
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let session = LiveSession(client: client, profileStore: store, autoPoll: false, sleep: { _ in })
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        bridge.quota = ["plan": "free", "own_plan": "free", "promo_until": .null, "enforced": true, "units": ["photo": 1, "video": 5],
                        "quotas": ["public_posts": ["month": ["limit": 100, "used": 3, "left": 97, "resets_at": "2026-12-01T00:00:00Z"], "day": .null]]]
        let quota = try await session.postQuota()
        XCTAssertEqual(quota?.tightest(.publicPosts)?.left, 97)
        _ = try await session.publishPost(text: "Hi", audience: "met", location: nil, media: [])
        XCTAssertEqual(bridge.args(of: "post")?["video_minutes"], .number(0))
    }
}

/// The 2,200-character limit and its counter (web post-composer-basics.spec.ts).
final class PostTextLimitTests: XCTestCase {
    func testTheCounterShowsFrom2000AndNamesTheOverflow() {
        XCTAssertEqual(PostTextLimit.limit, 2200)
        XCTAssertEqual(PostTextLimit.counterFrom, 2000)
        XCTAssertNil(PostTextLimit.counter(String(repeating: "a", count: 1999)))
        XCTAssertEqual(PostTextLimit.counter(String(repeating: "a", count: 2000)), "2,000 / 2,200")
        XCTAssertEqual(PostTextLimit.counter(String(repeating: "a", count: 2200)), "2,200 / 2,200")
        XCTAssertFalse(PostTextLimit.isOver(String(repeating: "a", count: 2200)))
        XCTAssertTrue(PostTextLimit.isOver(String(repeating: "a", count: 2205)))
        XCTAssertEqual(PostTextLimit.counter(String(repeating: "a", count: 2205)),
                       "5 characters over the limit of 2,200. Shorten your post to share it.")
        XCTAssertEqual(PostTextLimit.counter(String(repeating: "a", count: 3500)),
                       "1,300 characters over the limit of 2,200. Shorten your post to share it.")
    }

    func testCharactersCountLikeTheWebAndTheCore() {
        // `[..."👍🏽"].length` is 2 and Rust `chars().count()` is 2: Unicode scalars, not graphemes.
        XCTAssertEqual(PostTextLimit.characters("👍🏽"), 2)
        XCTAssertEqual(PostTextLimit.characters("é"), 1)
        XCTAssertEqual(PostTextLimit.grouped(0), "0")
        XCTAssertEqual(PostTextLimit.grouped(999), "999")
        XCTAssertEqual(PostTextLimit.grouped(1000), "1,000")
        XCTAssertEqual(PostTextLimit.grouped(1234567), "1,234,567")
    }
}
