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

    func testADraftCostsWhatTheServerCounts() {
        let quota = PostQuota.fixture(posts: [], meId: "me", now: now) { _ in true }
        XCTAssertEqual(QuotaCopy.videoMinutes([photo(), clip(75), clip(10)]), 3)
        XCTAssertEqual(QuotaCopy.cost(audience: "public", media: [photo(), photo()], quota: quota),
                       [.publicPosts: 1, .publicMedia: 2, .videoMinutes: 0])
        XCTAssertEqual(QuotaCopy.cost(audience: "public", media: [clip(75)], quota: quota),
                       [.publicPosts: 1, .publicMedia: 5, .videoMinutes: 2])
        XCTAssertEqual(QuotaCopy.cost(audience: "met", media: [photo(), clip(75)], quota: quota),
                       [.privatePosts: 1, .privateMedia: 2, .videoMinutes: 2])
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
    }

    func testTheLineTheCheckAndTheFriendlySentences() {
        var q = PostQuota.fixture(posts: [], meId: "me") { _ in true }
        q.quotas[.publicMedia]?.day?.used = 4
        q.quotas[.publicMedia]?.day?.left = 1
        XCTAssertEqual(QuotaCopy.line(q, audience: "public", media: []), "10 of 10 public posts left today · 1 of 5 public photos left today")
        XCTAssertEqual(QuotaCopy.line(q, audience: "met", media: []), "300 of 300 posts to Met and Close friends left this month")
        XCTAssertEqual(QuotaCopy.line(q, audience: "met", media: [clip(30)]),
                       "300 of 300 posts to Met and Close friends left this month · 30 of 30 photos and videos left today · 10 of 10 video minutes left this month")
        XCTAssertEqual(QuotaCopy.line(nil, audience: "public", media: []), "")

        let photos = [photo(), photo()]
        XCTAssertNil(QuotaCopy.exceeded(q, cost: QuotaCopy.cost(audience: "public", media: [photo()], quota: q)))
        XCTAssertEqual(QuotaCopy.exceeded(q, cost: QuotaCopy.cost(audience: "public", media: photos, quota: q)), .publicMedia)
        XCTAssertNil(QuotaCopy.exceeded(q, cost: QuotaCopy.cost(audience: "met", media: photos, quota: q)))
        var relaxed = q
        relaxed.enforced = false
        XCTAssertNil(QuotaCopy.exceeded(relaxed, cost: QuotaCopy.cost(audience: "public", media: photos, quota: q)))
        XCTAssertEqual(QuotaCopy.limitMessage(.publicMedia, quota: q),
                       "This post has more public photos than you have left today: 1 of 5. Remove some, share it with Met or Close friends, or post it publicly tomorrow. Your draft is still here.")
        q.quotas[.privatePosts]?.month = QuotaPeriod(kind: .month, limit: 300, used: 300, resetsAt: LivePosts.date("2026-12-01T00:00:00Z")!)
        XCTAssertEqual(QuotaCopy.limitMessage(.privatePosts, quota: q),
                       "You’ve shared all 300 posts to Met and Close friends for this month. You can post again on 1 December. Your draft is still here.")
        XCTAssertTrue(QuotaCopy.limitMessage(.uploadBytes, quota: q).contains("1 GB this month"))
        XCTAssertEqual(QuotaCopy.limitMessage(.publicPosts, quota: nil), "You’ve reached a limit of your plan for now. Your draft is still here.")
        XCTAssertEqual(QuotaCopy.quotaError(CoreError("429: quota_video_minutes")), .videoMinutes)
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
