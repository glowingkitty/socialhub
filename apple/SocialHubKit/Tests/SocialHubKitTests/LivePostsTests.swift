// Live posts against the fake core bridge (web real.ts posts): feed mapping, the media handle
// flow, delete, report, author pages and decrypted media; plus the moderation and report
// wording the post card, composer and report dialog show (exact web strings).
import XCTest
@testable import SocialHubKit

@MainActor
final class LivePostsTests: XCTestCase {
    var bridge: FakeBridge!

    override func setUp() async throws {
        bridge = FakeBridge()
    }

    func signedIn() async throws -> LiveSession {
        let defaults = UserDefaults(suiteName: "LivePostsTests-\(UUID().uuidString)")!
        let store = LocalProfileStore(defaults: defaults)
        store.accept(name: "ari")
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let session = LiveSession(client: client, profileStore: store, autoPoll: false, sleep: { _ in })
        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        XCTAssertEqual(session.phase, .signedIn)
        // Signing in loads the feed in the background: let that finish first.
        for _ in 0..<2000 where session.posts == nil { try await Task.sleep(nanoseconds: 1_000_000) }
        XCTAssertNotNil(session.posts, "signing in loads the feed")
        return session
    }

    static func corePost(_ id: String, author: String = "p2", username: String = "mika_42", visibility: String = "private",
                         audience: String = "met", status: String? = nil, reason: String? = nil,
                         media: [JSONValue] = [], access: String = "available") -> JSONValue {
        var object: [String: JSONValue] = [
            "id": .string(id), "author": .string(username), "author_id": .string(author),
            "created_at": "2026-11-27T10:00:00.000Z", "text": .string("Hello \(id)"), "visibility": .string(visibility),
            "body_access": .string(access), "audience_kind": .string(audience), "likes": 2, "liked": true,
            "media": .array(media),
            "location": ["precision": "city", "label": "Berlin", "lat_e6": 52_520_000, "lon_e6": 13_405_000],
        ]
        if let status { object["status"] = .string(status) }
        if let reason { object["moderation"] = ["outcome": "block", "reason": .string(reason)] }
        return .object(object)
    }

    // MARK: Wording

    func testStatusNoteTextMatchesTheWebForEveryState() {
        func note(_ status: String?, reason: String? = "It looks like a threat of violence.", own: Bool = true) -> PostStatusNote? {
            var post = Post.composed(id: "x", authorId: "me", text: "t", time: "", audience: "public")
            post.status = status
            post.moderationReason = reason
            return PostStatusNote.make(post, own: own)
        }
        XCTAssertNil(note(nil))
        XCTAssertNil(note("published"))
        XCTAssertNil(note("unknown_state"))
        XCTAssertNil(note("blocked", own: false))
        XCTAssertEqual(note("blocked")?.title, "Not published.")
        XCTAssertEqual(note("blocked")?.detail, "It looks like a threat of violence. Only you can see it.")
        XCTAssertEqual(note("blocked")?.text, "Not published. It looks like a threat of violence. Only you can see it. Community Guidelines")
        XCTAssertEqual(note("held")?.title, "Waiting for a person to review it.")
        XCTAssertEqual(note("pending_moderation")?.title, "Being checked.")
        XCTAssertEqual(note("held")?.detail, "Only you can see it until then.")
        XCTAssertEqual(note("pending_moderation")?.detail, "Only you can see it until then.")
        XCTAssertEqual(note("restricted", reason: nil)?.title, "Hidden while a person reviews a report.")
        XCTAssertEqual(note("restricted", reason: nil)?.detail, "Only you can see it.")
        XCTAssertEqual(note("removed", reason: "")?.title, "Removed by a reviewer.")
        XCTAssertEqual(note("removed", reason: "")?.detail, "Only you can see it.")
    }

    func testPublishToastsMatchTheComposer() {
        XCTAssertEqual(PublishOutcome(id: "a").toast, "Post shared.")
        XCTAssertEqual(PublishOutcome(id: "a", status: "blocked", reason: "It looks like spam.").toast,
                       "Your post wasn’t published. It looks like spam.")
        XCTAssertEqual(PublishOutcome(id: "a", status: "blocked").toast,
                       "Your post wasn’t published. It may break the Community Guidelines.")
        XCTAssertEqual(PublishOutcome(id: "a", status: "held").toast,
                       "Your post is waiting for review. Only you can see it until then.")
        XCTAssertEqual(PublishOutcome(id: "a", status: "pending_moderation").toast,
                       "Your post is waiting for review. Only you can see it until then.")
    }

    func testReportReasonsDisclosureAndToasts() {
        XCTAssertEqual(ReportReason.allCases.map(\.rawValue), [
            "harassment", "hate", "threat", "violence", "sexual", "intimate_image", "sextortion", "fake_image", "impersonation",
            "child_safety", "self_harm", "disinformation", "toxic", "spam", "other",
        ])
        XCTAssertEqual(ReportReason.allCases.map(\.label), [
            "Harassment or bullying", "Hate or racism", "Threat of violence", "Graphic violence", "Sexual content",
            "Intimate image shared without consent", "Threatening to share intimate images (sextortion)", "Fake or AI image of me",
            "Impersonation", "Child safety", "Encourages self-harm", "False conspiracy claims", "Insulting or abusive",
            "Spam or advertising", "Something else",
        ])
        // Impersonation is about an account: not offered for posts (web `reportReasons`).
        XCTAssertFalse(ReportReason.offered(for: .post).contains(.impersonation))
        XCTAssertTrue(ReportReason.offered(for: .profile).contains(.impersonation))
        XCTAssertTrue(ReportReason.offered(for: .messageRequest).contains(.impersonation))
        XCTAssertEqual(ReportReason.allCases.filter(\.isPriority).map(\.rawValue),
                       ["intimate_image", "sextortion", "fake_image", "impersonation", "child_safety"])
        XCTAssertEqual(ReportRequest(kind: .message, id: "m", reason: .sextortion).args["reason"], "sextortion")
        XCTAssertEqual(ReportCopy.title(.post), "Report post")
        XCTAssertEqual(ReportCopy.disclosure(.post, encrypted: true),
                       "This post is end-to-end encrypted. To report it, your device sends this post’s text and photos to SocialHub so they can be checked automatically and by a person. Nothing else is shared. It’s hidden for you straight away. The person you report isn’t told who reported them.")
        XCTAssertEqual(ReportCopy.disclosure(.post, encrypted: false),
                       "SocialHub checks it automatically and a person reviews your report. It’s hidden for you straight away. The person you report isn’t told who reported them.")
        XCTAssertEqual(ReportCopy.disclosure(.profile, encrypted: false),
                       "SocialHub checks it automatically and a person reviews your report. The person you report isn’t told who reported them.")
        XCTAssertEqual(ReportCopy.toast(restricted: true), "Thanks. The post is hidden while a person reviews it.")
        XCTAssertEqual(ReportCopy.toast(restricted: false), "Thanks for reporting. The post is hidden for you.")
        XCTAssertEqual(ReportCopy.failure(CoreError("429: report_rate_limited")), "You sent many reports recently. Try again later.")
        XCTAssertEqual(ReportCopy.failure(CoreError("transport_failed")), "Couldn’t send the report. Try again.")
    }

    func testReportRequestArgs() {
        let post = ReportRequest(kind: .post, id: "post9", reason: .spam, note: "  buy now  ")
        XCTAssertEqual(post.args, ["kind": "post", "id": "post9", "reason": "spam", "note": "buy now"])
        let profile = ReportRequest(kind: .profile, id: "acct:p2", reason: .childSafety)
        XCTAssertEqual(profile.args, ["kind": "profile", "id": "p2", "reason": "child_safety", "note": ""])
        let message = ReportRequest(kind: .message, id: "m1", reason: .threat, text: "hi", chatId: "c1")
        XCTAssertEqual(message.args["chat_id"], "c1")
        XCTAssertEqual(message.args["text"], "hi")
    }

    func testLegalDocsIncludeTheCommunityGuidelines() {
        XCTAssertEqual(LegalDoc.allCases.map(\.title), ["Imprint", "Terms of Use", "Privacy Policy", "Community Guidelines"])
        XCTAssertEqual(LegalDoc.guidelines.resourceName, "community-guidelines")
        XCTAssertEqual(LegalDoc.linked("/legal/guidelines"), .guidelines)
        XCTAssertEqual(LegalDoc.linked("/legal/privacy"), .privacy)
        XCTAssertEqual(LegalDoc.linked("privacy-policy.md"), .privacy)
        XCTAssertEqual(LegalDoc.linked("terms-of-use.md"), .terms)
        XCTAssertNil(LegalDoc.linked("https://example.org/other"))
    }

    // MARK: Mapping

    func testCorePostMapsIntoAPostAndUnreadablePostsAreSkipped() {
        let mapped = LivePosts.post(Self.corePost("a", visibility: "public", status: "blocked", reason: "No."), authorId: "me")
        XCTAssertEqual(mapped?.audience, "public")
        XCTAssertEqual(mapped?.status, "blocked")
        XCTAssertEqual(mapped?.moderationReason, "No.")
        XCTAssertEqual(mapped?.live, true)
        XCTAssertEqual(mapped?.likes, 2)
        XCTAssertEqual(mapped?.liked, true)
        XCTAssertEqual(mapped?.location?.latitude ?? 0, 52.52, accuracy: 0.000001)
        XCTAssertNotNil(mapped?.createdAt)
        XCTAssertNil(LivePosts.post(Self.corePost("b", status: "published"), authorId: "acct:p2")?.status)
        XCTAssertEqual(LivePosts.post(Self.corePost("c", audience: "close"), authorId: "acct:p2")?.audience, "close")
        XCTAssertNil(LivePosts.post(Self.corePost("d", access: "locked"), authorId: "acct:p2"))
    }

    func testLivePostsAreVisibleWithoutTheReadersCloseFriendFlag() {
        var post = Post.composed(id: "x", authorId: "acct:p2", text: "t", time: "", audience: "close")
        let author = Person.live(id: "acct:p2", name: "mika_42", handle: "mika_42", connected: true, closeFriend: false)
        XCTAssertFalse(PostCircles.canViewPost(post, author: author, own: false))
        post.live = true
        XCTAssertTrue(PostCircles.canViewPost(post, author: author, own: false))
    }

    func testLiveMirrorSwapsSamplePostsAndNeverPersistsLivePosts() throws {
        var state = DemoState(fixtures: try SocialHubKitTests.fixtures())
        let samples = state.posts
        let live = LivePosts.post(Self.corePost("a"), authorId: "acct:p2")!
        let attachment = PostAttachment(fileExtension: "jpg", width: 4, height: 3)
        LiveMirror.apply(posts: [live], fixtures: samples, media: ["a": [attachment]], to: &state)
        // The live feed first, then the public samples as demo filler (web PostsPage).
        let publicSamples = samples.filter { $0.audience == "public" }.map(\.id)
        XCTAssertFalse(publicSamples.isEmpty)
        XCTAssertEqual(state.posts.map(\.id), ["a"] + publicSamples)
        XCTAssertEqual(state.posts.first?.attachments, [attachment])
        XCTAssertEqual(LiveMirror.persistable(state).posts.map(\.id), publicSamples)
        LiveMirror.apply(posts: nil, fixtures: samples, to: &state)
        XCTAssertEqual(state.posts.map(\.id), samples.map(\.id))
    }

    func testFixtureBackendDeletesAndHidesReportedSamplePostsAcrossRelaunches() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        let location = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: location) }
        let repository = LocalFixtureRepository(fixtures: fixtures, directory: location)
        let holder = BackendTests.Holder(repository.loadState())
        let backend = FixtureBackend(holder: holder)
        let first = fixtures.posts[0].id, second = fixtures.posts[1].id
        XCTAssertEqual(try backend.posts.remove(post: first)?.id, first)
        XCTAssertFalse(try backend.posts.report(ReportRequest(kind: .post, id: second, reason: .spam)))
        XCTAssertFalse(holder.state.posts.contains { $0.id == first || $0.id == second })
        try repository.save(holder.state)
        let reloaded = repository.loadState()
        XCTAssertFalse(reloaded.posts.contains { $0.id == first || $0.id == second })
        XCTAssertEqual(Set(reloaded.removedPostIds ?? []), [first, second])
    }

    // MARK: Session

    func testFeedMapsPostsAuthorsAndMediaDescriptors() async throws {
        let session = try await signedIn()
        bridge.feed = [
            Self.corePost("a", media: [["index": 0, "mime": "image/jpeg", "size": 10, "preview": true]]),
            Self.corePost("b", author: "me1", username: "ari", visibility: "public", status: "held"),
            Self.corePost("c", access: "locked"),
        ]
        bridge.feedCursor = 7
        try await session.refreshFeed()
        XCTAssertEqual(session.posts?.map(\.id), ["a", "b"])
        XCTAssertEqual(session.posts?.map(\.authorId), ["acct:p2", "me"])
        XCTAssertEqual(session.posts?.last?.status, "held")
        XCTAssertEqual(session.feedCursor, 7)
        XCTAssertEqual(session.postMediaItems["a"], [LivePostMedia(index: 0, mime: "image/jpeg", size: 10, preview: true)])
        XCTAssertEqual(session.person("acct:p2")?.name, "mika_42")
        XCTAssertEqual(bridge.args(of: "feed_page")?["limit"], 30)
    }

    func testPublishUploadsEachFileItsVariantsAndKeyframesThenPosts() async throws {
        let session = try await signedIn()
        bridge.postResult = ["id": "p1", "status": "published"]
        let files = session.uploads.files
        let photo = try PostComposerTests.prepared(files, kind: .image)
        let video = try PostComposerTests.prepared(files, kind: .video)
        let location = PostLocation(precision: "city", label: "Berlin", latitude: 52.52, longitude: 13.405)
        var stages: [PostingStage] = []
        let outcome = try await session.publishPost(text: "Hi", audience: "public", location: location, media: [photo, video],
                                                    progress: { stages.append($0) })
        XCTAssertEqual(outcome, PublishOutcome(id: "p1", status: "published"))
        // The AI check of a public post's media runs beside the upload (PostUploads), so its place among
        // the calls is not fixed: it is checked separately, once per file.
        let upload = bridge.lock.withLock { bridge.calls.filter { ($0.op.hasPrefix("media_") && $0.op != "media_ai_check") || $0.op == "post" } }
        let checked = bridge.lock.withLock { bridge.calls.filter { $0.op == "media_ai_check" }.compactMap { $0.args["handle"].string } }
        XCTAssertEqual(Set(checked), ["h1", "h2"])
        XCTAssertEqual(checked.count, 2)
        XCTAssertEqual(upload.map(\.op), [
            "media_begin", "media_preview", "media_feed", "media_upload_part", "media_upload_part",
            "media_begin", "media_preview", "media_feed", "media_poster",
            "media_keyframe", "media_keyframe", "media_keyframe", "media_keyframe", "media_upload_part", "media_upload_part", "post",
        ])
        XCTAssertEqual(upload[0].bytes, try files.data(photo, .full))
        XCTAssertEqual(upload[1].args, ["handle": "h1"])
        XCTAssertEqual(upload[1].bytes, try files.data(photo, .thumb))
        XCTAssertEqual(upload[2].bytes, try files.data(photo, .feed))
        XCTAssertEqual(upload[3].args, ["handle": "h1", "first": 0, "count": 2])
        XCTAssertEqual(upload[4].args, ["handle": "h1", "first": 2, "count": 2])
        XCTAssertEqual(upload[8].bytes, try files.data(video, .poster))
        XCTAssertEqual(upload[9].args, ["handle": "h2"])
        let args = upload[15].args
        XCTAssertEqual(args["media"], ["h1", "h2"])
        XCTAssertEqual(args["audience"], "public")
        XCTAssertEqual(args["text"], "Hi")
        XCTAssertEqual(args["location"]["lat_e6"], 52_520_000)
        XCTAssertEqual(args["location"]["precision"], "city")
        XCTAssertEqual(stages.first, .uploading(done: 0, total: 6, file: 1, files: 2))
        XCTAssertTrue(stages.contains(.uploading(done: 6, total: 6, file: 2, files: 2)))
        XCTAssertEqual(stages.last, .checking)
        XCTAssertTrue(bridge.ops().contains("feed_page"))
        XCTAssertNil(session.uploads.state(photo.id), "a posted attachment is forgotten")
        XCTAssertFalse(bridge.ops().contains("media_discard"))
    }

    func testFailedPublishKeepsTheUploadsForTheRetry() async throws {
        let session = try await signedIn()
        bridge.failing["post"] = "500: moderation_unavailable"
        let files = session.uploads.files
        let items = [try PostComposerTests.prepared(files, kind: .image), try PostComposerTests.prepared(files, kind: .image)]
        do {
            _ = try await session.publishPost(text: "Hi", audience: "met", location: nil, media: items)
            XCTFail("expected the post to fail")
        } catch {
            XCTAssertEqual((error as? CoreError)?.code, "moderation_unavailable")
            XCTAssertEqual(ComposerCopy.failure(error), "Couldn’t share this post. Your draft is still here.")
        }
        XCTAssertFalse(bridge.ops().contains("media_discard"))
        bridge.failing = [:]
        let begun = bridge.ops().filter { $0 == "media_begin" }.count
        _ = try await session.publishPost(text: "Hi", audience: "met", location: nil, media: items)
        XCTAssertEqual(bridge.ops().filter { $0 == "media_begin" }.count, begun, "nothing is sent twice")
        XCTAssertEqual(bridge.args(of: "post")?["media"], ["h1", "h2"])
    }

    func testGuestsCannotPublishLivePosts() async throws {
        let defaults = UserDefaults(suiteName: "LivePostsTests-\(UUID().uuidString)")!
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let session = LiveSession(client: client, profileStore: LocalProfileStore(defaults: defaults), autoPoll: false, sleep: { _ in })
        await session.start()
        do {
            _ = try await session.publishPost(text: "Hi", audience: "met", location: nil, media: [])
            XCTFail("expected account_required")
        } catch {
            XCTAssertEqual(error as? CoreError, .accountRequired)
        }
        XCTAssertFalse(bridge.ops().contains("post"))
    }

    func testRepliesAreReadableTextOldestFirstAndAReplyKeepsTheAudience() async throws {
        let session = try await signedIn()
        bridge.replies = [Self.corePost("r3"), Self.corePost("r2", access: "unavailable"), Self.corePost("r1", username: "ari")]
        let comments = try await session.replies("p1")
        XCTAssertEqual(bridge.args(of: "post_replies"), ["id": "p1"])
        XCTAssertEqual(comments.map(\.id), ["r1", "r3"])
        XCTAssertEqual(comments.first?.author, "ari")
        XCTAssertEqual(comments.first?.text, "Hello r1")

        try await session.reply(to: "p1", audience: "close", text: "Nice")
        // A comment inherits the post's own audience (docs/specs/posting.md "Comments"; web `reply`).
        XCTAssertEqual(bridge.args(of: "post"), ["text": "Nice", "audience": "close", "parent": "p1"])
        try await session.reply(to: "p2", audience: "public", text: String(repeating: "a", count: 1200))
        XCTAssertEqual(bridge.args(of: "post")?["audience"], "public")
        XCTAssertEqual(bridge.args(of: "post")?["text"].string?.count, 1000)
    }

    func testDeleteReportAuthorPageAndMedia() async throws {
        let session = try await signedIn()
        bridge.feed = [Self.corePost("a"), Self.corePost("b"), Self.corePost("c", author: "me1", username: "ari")]
        try await session.refreshFeed()

        try await session.deletePost("c")
        XCTAssertEqual(bridge.args(of: "post_delete"), ["id": "c"])
        XCTAssertEqual(session.posts?.map(\.id), ["a", "b"])

        bridge.reportRestricts = true
        let restricted = try await session.report(ReportRequest(kind: .post, id: "a", reason: .hate, note: "x"))
        XCTAssertTrue(restricted)
        XCTAssertEqual(bridge.args(of: "report"), ["kind": "post", "id": "a", "reason": "hate", "note": "x"])
        XCTAssertEqual(session.posts?.map(\.id), ["b"])

        bridge.authorFeed = [Self.corePost("z", author: "me1", username: "ari", visibility: "public", status: "blocked", reason: "No.")]
        let own = try await session.authorPosts("me")
        XCTAssertEqual(bridge.args(of: "author_page"), ["id": "me1", "limit": 50])
        XCTAssertEqual(own.map(\.id), ["z"])
        XCTAssertEqual(own.first?.authorId, "me")
        _ = try await session.authorPosts("acct:p2")
        XCTAssertEqual(bridge.args(of: "author_page")?["id"], "p2")
        let none = try await session.authorPosts("marco")
        XCTAssertTrue(none.isEmpty)

        let bytes = try await session.postMedia(post: "b", index: 1, part: "preview")
        XCTAssertEqual(String(decoding: bytes, as: UTF8.self), "b-1-preview")
        let feed = try await session.postMedia(post: "b", index: 0, part: .feed)
        XCTAssertEqual(String(decoding: feed, as: UTF8.self), "b-0-feed")
    }

    func testSignOutForgetsTheFeed() async throws {
        let session = try await signedIn()
        bridge.feed = [Self.corePost("a", media: [["index": 0, "mime": "video/mp4", "size": 1, "preview": true]])]
        try await session.refreshFeed()
        XCTAssertEqual(session.posts?.count, 1)
        try await session.signOut()
        XCTAssertNil(session.posts)
        XCTAssertTrue(session.postMediaItems.isEmpty)
    }

    /// Owner bug (3 Dec 2026): Comments on your own post waiting for review showed "404 unavailable".
    func testCommentsAreClosedWithAReasonOnYourUnpublishedPost() {
        XCTAssertNil(CommentsClosed.copy(status: "published", own: true))
        XCTAssertNil(CommentsClosed.copy(status: nil, own: true))
        XCTAssertNil(CommentsClosed.copy(status: "pending_moderation", own: false))
        XCTAssertEqual(CommentsClosed.copy(status: "pending_moderation", own: true),
                       "Comments open once the automatic check has published your post.")
        XCTAssertEqual(CommentsClosed.copy(status: "held", own: true), "Comments open once a person has reviewed your post.")
    }
}
