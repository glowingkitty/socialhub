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
        XCTAssertEqual(QuotaCopy.cost(audience: "public", media: [photo(), photo()], quota: quota),
                       [.publicPosts: 1, .publicMedia: 2, .videoMinutes: 0])
        XCTAssertEqual(QuotaCopy.cost(audience: "public", media: [clip(75)], quota: quota),
                       [.publicPosts: 1, .publicMedia: 0, .videoMinutes: 2, .videos: 1])
        XCTAssertEqual(QuotaCopy.cost(audience: "met", media: [photo(), clip(75)], quota: quota),
                       [.privatePosts: 1, .privateMedia: 2, .videoMinutes: 2, .videos: 1])
        XCTAssertNil(QuotaCopy.exceeded(quota, cost: QuotaCopy.cost(audience: "public", media: [clip(75)], quota: quota)))
        // A full day of photo units does not block a video (web preview `quotaVideo`).
        var full = quota
        full.quotas[.publicMedia]?.day = QuotaPeriod(kind: .day, limit: 5, used: 5, resetsAt: LivePosts.date("2026-11-29T00:00:00Z")!)
        XCTAssertNil(QuotaCopy.exceeded(full, cost: QuotaCopy.cost(audience: "public", media: [clip(42)], quota: full), now: now))
        XCTAssertEqual(QuotaCopy.exceeded(full, cost: QuotaCopy.cost(audience: "public", media: [photo()], quota: full), now: now), .publicMedia)
        XCTAssertEqual(quota.photoUnits, 1)
        XCTAssertEqual(quota.videoUnits, 0)
        XCTAssertEqual(quota.quotas[.videos]?.month?.limit, 2)
        XCTAssertEqual(quota.quotas[.videos]?.day?.limit, 1)
    }

    func testTheFixtureQuotaIsTheFreePlanCountingThisDevicesPosts() {
        let posts = [own("a", "public", "2026-11-28T08:00:00Z"), own("b", "public", "2026-11-27T08:00:00Z"),
                     own("c", "met", "2026-11-02T08:00:00Z"), own("d", "close", "2026-10-30T08:00:00Z"),
                     own("e", "met", "2026-11-28T08:00:00Z", author: "lena"), own("fixture", "met", "2026-11-28T08:00:00Z")]
        let q = PostQuota.fixture(posts: posts, meId: "me", now: now) { $0.id != "fixture" }
        XCTAssertEqual(q.plan, "free")
        XCTAssertEqual(q.quotas[.publicPosts]?.day, QuotaPeriod(kind: .day, limit: 10, used: 1, resetsAt: LivePosts.date("2026-11-29T00:00:00Z")!))
        XCTAssertEqual(q.quotas[.publicPosts]?.month?.used, 2)
        XCTAssertEqual(q.quotas[.publicPosts]?.month?.resetsAt, LivePosts.date("2026-12-01T00:00:00Z"))
        XCTAssertEqual(q.quotas[.privatePosts]?.month?.used, 1)
        XCTAssertNil(q.quotas[.privatePosts]?.day)
        XCTAssertEqual(q.tightest(.publicPosts)?.kind, .day)
        XCTAssertEqual(q.tightest(.privatePosts)?.left, 299)
        XCTAssertEqual(q.quotas[.videos]?.month?.used, 0)
        var clipPost = own("v", "met", "2026-11-28T09:00:00Z")
        clipPost.attachments = [PostAttachment(fileExtension: "mp4", width: 1280, height: 720, duration: 42)]
        let withVideo = PostQuota.fixture(posts: posts + [clipPost], meId: "me", now: now) { $0.id != "fixture" }
        XCTAssertEqual(withVideo.quotas[.videos]?.day?.used, 1)
        XCTAssertEqual(withVideo.quotas[.videos]?.day?.left, 0)
        XCTAssertEqual(withVideo.quotas[.videos]?.month?.left, 1)
    }

    /// No always-visible counter (owner decision, 29 Nov 2026): a note only at 2 or fewer posts
    /// left for the audience; the limit check and the friendly sentences.
    func testTheNoteTheCheckAndTheFriendlySentences() {
        var q = PostQuota.fixture(posts: [], meId: "me", now: now) { _ in true }
        q.quotas[.publicMedia]?.day?.used = 4
        q.quotas[.publicMedia]?.day?.left = 1
        // Plenty left: nothing is shown (the server enforces the limits in the background).
        XCTAssertEqual(QuotaCopy.note(q, audience: "public", now: now), "")
        XCTAssertEqual(QuotaCopy.note(q, audience: "met", now: now), "")
        XCTAssertEqual(QuotaCopy.note(nil, audience: "public", now: now), "")
        XCTAssertEqual(QuotaCopy.noteAt, 2)
        q.quotas[.publicPosts]?.day = QuotaPeriod(kind: .day, limit: 10, used: 8, resetsAt: LivePosts.date("2026-11-29T00:00:00Z")!)
        XCTAssertEqual(QuotaCopy.note(q, audience: "public", now: now), "2 public posts left today. More tomorrow.")
        q.quotas[.publicPosts]?.day = QuotaPeriod(kind: .day, limit: 10, used: 9, resetsAt: LivePosts.date("2026-11-29T00:00:00Z")!)
        XCTAssertEqual(QuotaCopy.note(q, audience: "public", now: now), "1 public post left today. More tomorrow.")
        var relaxedNote = q
        relaxedNote.enforced = false
        XCTAssertEqual(QuotaCopy.note(relaxedNote, audience: "public", now: now), "")
        // A period that already reset says nothing (fresh numbers are on their way).
        XCTAssertEqual(QuotaCopy.note(q, audience: "public", now: LivePosts.date("2026-11-29T00:00:01Z")!), "")
        q.quotas[.publicPosts]?.day = QuotaPeriod(kind: .day, limit: 10, used: 10, resetsAt: LivePosts.date("2026-11-29T00:00:00Z")!)
        XCTAssertEqual(QuotaCopy.note(q, audience: "public", now: now), "")
        XCTAssertEqual(QuotaCopy.exceeded(q, cost: QuotaCopy.cost(audience: "public", media: [], quota: q), now: now), .publicPosts)
        XCTAssertTrue(QuotaCopy.limitMessage(.publicPosts, quota: q).contains("You can post publicly again tomorrow"))
        q.quotas[.publicPosts]?.day = QuotaPeriod(kind: .day, limit: 10, used: 0, resetsAt: LivePosts.date("2026-11-29T00:00:00Z")!)
        q.quotas[.privatePosts]?.month = QuotaPeriod(kind: .month, limit: 300, used: 298, resetsAt: LivePosts.date("2026-12-01T00:00:00Z")!)
        XCTAssertEqual(QuotaCopy.note(q, audience: "met", now: now), "2 posts to Met and Close friends left this month. More on 1 December.")
        XCTAssertEqual(QuotaCopy.note(q, audience: "close", now: now), "2 posts to Met and Close friends left this month. More on 1 December.")
        q.quotas[.privatePosts]?.month = QuotaPeriod(kind: .month, limit: 300, used: 0, resetsAt: LivePosts.date("2026-12-01T00:00:00Z")!)
        // Videos: their own allowance and message.
        q.quotas[.videos]?.month = QuotaPeriod(kind: .month, limit: 2, used: 2, resetsAt: LivePosts.date("2026-12-01T00:00:00Z")!)
        XCTAssertEqual(QuotaCopy.exceeded(q, cost: QuotaCopy.cost(audience: "met", media: [clip(30)], quota: q), now: now), .videos)
        XCTAssertNil(QuotaCopy.exceeded(q, cost: QuotaCopy.cost(audience: "met", media: [photo()], quota: q), now: now))
        XCTAssertEqual(QuotaCopy.limitMessage(.videos, quota: q),
                       "You’ve shared all 2 videos for this month. You can add a video again on 1 December, or post photos now. Your draft is still here.")
        q.quotas[.videos]?.month = QuotaPeriod(kind: .month, limit: 2, used: 0, resetsAt: LivePosts.date("2026-12-01T00:00:00Z")!)

        let photos = [photo(), photo()]
        XCTAssertNil(QuotaCopy.exceeded(q, cost: QuotaCopy.cost(audience: "public", media: [photo()], quota: q), now: now))
        XCTAssertEqual(QuotaCopy.exceeded(q, cost: QuotaCopy.cost(audience: "public", media: photos, quota: q), now: now), .publicMedia)
        XCTAssertNil(QuotaCopy.exceeded(q, cost: QuotaCopy.cost(audience: "met", media: photos, quota: q), now: now))
        var relaxed = q
        relaxed.enforced = false
        XCTAssertNil(QuotaCopy.exceeded(relaxed, cost: QuotaCopy.cost(audience: "public", media: photos, quota: q), now: now))
        XCTAssertEqual(QuotaCopy.limitMessage(.publicMedia, quota: q),
                       "This post has more public photos than you have left today: 1 of 5. Remove some, share it with Met or Close friends, or post it publicly tomorrow. Your draft is still here.")
        q.quotas[.privatePosts]?.month = QuotaPeriod(kind: .month, limit: 300, used: 300, resetsAt: LivePosts.date("2026-12-01T00:00:00Z")!)
        XCTAssertEqual(QuotaCopy.limitMessage(.privatePosts, quota: q),
                       "You’ve shared all 300 posts to Met and Close friends for this month. You can post again on 1 December. Your draft is still here.")
        XCTAssertTrue(QuotaCopy.limitMessage(.uploadBytes, quota: q).contains("1 GB this month"))
        XCTAssertEqual(QuotaCopy.limitMessage(.publicPosts, quota: nil), "You’ve reached a limit of your plan for now. Your draft is still here.")
        XCTAssertEqual(QuotaCopy.quotaError(CoreError("429: quota_video_minutes")), .videoMinutes)
        XCTAssertEqual(QuotaCopy.quotaError(CoreError("429: quota_videos")), .videos)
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
            "units": ["photo": 1, "video": 0],
            "quotas": [
                "videos": ["month": ["limit": 5, "used": 1, "left": 4, "resets_at": "2026-12-01T00:00:00+00:00"],
                           "day": ["limit": 2, "used": 1, "left": 1, "resets_at": "2026-11-29T00:00:00+00:00"]],
                "public_posts": ["month": ["limit": 300, "used": 12, "left": 288, "resets_at": "2026-12-01T00:00:00+00:00"],
                                 "day": ["limit": 20, "used": 1, "left": 19, "resets_at": "2026-11-29T00:00:00+00:00"]],
                "private_posts": ["month": ["limit": 1000, "used": 0, "left": 1000, "resets_at": "2026-12-01T00:00:00+00:00"], "day": .null],
            ],
        ]
        let q = PostQuota(json)
        XCTAssertEqual(q?.plan, "plus")
        XCTAssertEqual(q?.ownPlan, "free")
        XCTAssertNotNil(q?.promoUntil)
        XCTAssertEqual(q?.tightest(.publicPosts)?.left, 19)
        XCTAssertNil(q?.quotas[.privatePosts]?.day)
        XCTAssertNil(q?.quotas[.uploadBytes]?.month)
        XCTAssertEqual(q?.videoUnits, 0)
        XCTAssertEqual(q?.tightest(.videos)?.left, 1)
        XCTAssertEqual(q?.tightest(.videos)?.kind, .day)
        XCTAssertNil(PostQuota(.null))
    }
}

/// `post_quota` and the video minutes a post sends, against the fake core.
@MainActor
final class LiveQuotaTests: XCTestCase {
    var bridge: FakeBridge!

    override func setUp() async throws {
        bridge = FakeBridge()
    }

    func testPostQuotaReadsTheCoreAndPublishSendsVideoMinutes() async throws {
        let defaults = UserDefaults(suiteName: "LiveQuotaTests-\(UUID().uuidString)")!
        let store = LocalProfileStore(defaults: defaults)
        store.accept(username: "ari")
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
