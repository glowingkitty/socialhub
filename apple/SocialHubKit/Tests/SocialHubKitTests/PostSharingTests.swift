// Changing who can see a post and share links (web share-link.ts, shared-post.ts,
// PostAudienceDialog.tsx, PostShare.tsx, SharedPostPage.tsx, fixtures.ts, real.ts): the exact
// wording, link building and parsing that keeps the key out of logs, the fixture backend and
// the live ops against the fake core bridge.
import XCTest
@testable import SocialHubKit

@MainActor
final class PostSharingTests: XCTestCase {
    final class Holder: DemoStateHolder {
        var state: DemoState
        init(_ state: DemoState) { self.state = state }
    }

    // MARK: Wording

    func testAudienceChoicesNotesAndResultsMatchTheWeb() {
        XCTAssertEqual(PostAudienceCopy.title, "Who can see this post?")
        XCTAssertEqual(PostAudienceCopy.menuItem, "Change who can see this")
        XCTAssertEqual(PostAudienceCopy.choices.map(\.value), ["public", "met", "close"])
        XCTAssertEqual(PostAudienceCopy.choices.map(\.label), ["Public", "People you’ve met", "Close friends"])
        XCTAssertEqual(PostAudienceCopy.choices[0].hint, "Anyone can see it, also without an account.")
        XCTAssertEqual(PostAudienceCopy.choices[1].hint, "End-to-end encrypted for the people you’ve met.")
        XCTAssertEqual(PostAudienceCopy.choices[2].hint, "End-to-end encrypted for your close friends only.")

        let seen = "People who could see it before may already have seen it or kept a copy."
        XCTAssertEqual(PostAudienceCopy.note(from: "met", to: "public"), "\(seen) Once it’s public, anyone can see it, also without an account.")
        XCTAssertEqual(PostAudienceCopy.note(from: "public", to: "met"), "\(seen) From now on only the people you’ve met can see it; the public copy is removed.")
        XCTAssertEqual(PostAudienceCopy.note(from: "met", to: "close"), "\(seen) From now on only your close friends can see it.")

        XCTAssertEqual(PostAudienceCopy.result(PublishOutcome(id: "a"), to: "close"), "Only your close friends can see your post now.")
        XCTAssertEqual(PostAudienceCopy.result(PublishOutcome(id: "a"), to: "met"), "Only people you’ve met can see your post now.")
        XCTAssertEqual(PostAudienceCopy.result(PublishOutcome(id: "a"), to: "public"), "Your post is public now.")
        XCTAssertEqual(PostAudienceCopy.result(PublishOutcome(id: "a", status: "held"), to: "public"),
                       "It’s public once a person has reviewed it. Until then only you can see it.")
        XCTAssertEqual(PostAudienceCopy.result(PublishOutcome(id: "a", status: "blocked", reason: "It looks like spam."), to: "public"),
                       "It stays as it was: It looks like spam.")
        XCTAssertEqual(PostAudienceCopy.result(PublishOutcome(id: "a", status: "blocked"), to: "public"),
                       "It stays as it was: it breaks the community guidelines.")

        XCTAssertEqual(PostAudienceCopy.failure(CoreError("503: moderation_unavailable")), "The check isn’t available right now. Try again in a few minutes.")
        XCTAssertEqual(PostAudienceCopy.failure(CoreError("429: rate_limited")), "You changed posts often recently. Try again later.")
        XCTAssertEqual(PostAudienceCopy.failure(CoreError("403: public_quota_reached")), "You’ve reached this month’s public posts.")
        XCTAssertEqual(PostAudienceCopy.failure(CoreError("500: x")), "Couldn’t change who can see it. Try again.")
    }

    func testOneTapShareWordingAndTheSessionLinkCache() {
        XCTAssertEqual(ShareLinkCopy.gotIt, "Got it")
        XCTAssertEqual(ShareLinkCopy.makeNew, "Make a new link")
        XCTAssertEqual(ShareLinkCopy.making, "Making a link…")
        XCTAssertEqual(ShareLinkCopy.makeFailed, "Couldn’t make a link. Check your connection and try again.")
        XCTAssertEqual(ShareLinkCopy.tryAgain, "Try again")

        var cache = ShareLinkCache()
        XCTAssertNil(cache.link(for: "a"))
        XCTAssertEqual(ShareLinkPhase.opening(cached: cache.link(for: "a")), .making)
        cache.remember("https://example.org/s/token#k=key", for: "a")
        // Opening Share again: the same link, no new token.
        XCTAssertEqual(ShareLinkPhase.opening(cached: cache.link(for: "a")), .ready("https://example.org/s/token#k=key"))
        XCTAssertEqual(ShareLinkPhase.opening(cached: cache.link(for: "a")).link, "https://example.org/s/token#k=key")
        XCTAssertNil(cache.link(for: "b"))
        cache.remember("https://example.org/s/other#k=key", for: "b")
        // Stop sharing forgets only that post's link.
        cache.forget("a")
        XCTAssertNil(cache.link(for: "a"))
        XCTAssertNotNil(cache.link(for: "b"))
        cache.forgetAll()
        XCTAssertNil(cache.link(for: "b"))
        XCTAssertNil(ShareLinkPhase.stopped.link)
    }

    func testShareLinkWordingMatchesTheWeb() {
        XCTAssertEqual(ShareLinkCopy.warning, "Anyone with the link can read this post, including whoever it’s forwarded to, until you stop sharing. They don’t need an account.")
        XCTAssertEqual(ShareLinkCopy.active, "Shared by link: anyone with it can read this post.")
        XCTAssertEqual(ShareLinkCopy.onlyAuthor, "Only the author can share a link to this post.")
        XCTAssertEqual(ShareLinkCopy.expiredTitle, "This link doesn’t work anymore")
        XCTAssertEqual(ShareLinkCopy.expiredBody, "The person who shared it may have stopped sharing, or the link was cut off. Ask them for a new link.")
        XCTAssertEqual(ShareLinkCopy.opening, "Opening the shared post…")
        XCTAssertEqual(ShareLinkCopy.dismiss, "Dismiss")
        XCTAssertEqual(ShareLinkCopy.sharedWithYou, "Shared with you via link")
        XCTAssertTrue(ShareLinkCopy.stopBody.hasPrefix("Every link to this post stops working."))
    }

    // MARK: Links

    func testShareLinksBuildWithThePercentEncodedKeyInTheFragment() {
        XCTAssertEqual(ShareLinks.url(origin: "https://socialhub.glowingkitty.com", path: "/s/AbCdEfGhIjKlMnOp", key: "a+b/c=="),
                       "https://socialhub.glowingkitty.com/s/AbCdEfGhIjKlMnOp#k=a%2Bb%2Fc%3D%3D")
        XCTAssertEqual(ShareLinks.url(origin: "https://socialhub.glowingkitty.com/", path: "/p/post1", key: nil),
                       "https://socialhub.glowingkitty.com/p/post1")
        XCTAssertEqual(ShareLinks.encodeComponent("A-z_0.9!~*'() &#"), "A-z_0.9!~*'()%20%26%23")
        XCTAssertEqual(LivePosts.shareLink(["url_path": "/s/AbCdEfGhIjKlMnOp", "key": "kk"], origin: ShareLinks.liveOrigin),
                       "https://socialhub.glowingkitty.com/s/AbCdEfGhIjKlMnOp#k=kk")
        XCTAssertEqual(LivePosts.shareLink(["url_path": "/p/x"], origin: ShareLinks.demoOrigin), "https://socialhub-ui-demo.vercel.app/p/x")
        XCTAssertNil(LivePosts.shareLink([:], origin: ShareLinks.liveOrigin))
    }

    func testShareLinksParseTheTokenAndKeyAndNeverPrintTheKey() throws {
        let url = try XCTUnwrap(URL(string: "https://socialhub.glowingkitty.com/s/AbCdEfGhIjKlMnOp_-12#k=a%2Bb%2Fc%3D%3D"))
        let target = try XCTUnwrap(ShareLinks.target(url))
        XCTAssertEqual(target.token, "AbCdEfGhIjKlMnOp_-12")
        XCTAssertEqual(target.key, "a+b/c==")
        // The key is never part of what the target prints, dumps or interpolates.
        for text in [target.description, target.debugDescription, "\(target)", String(reflecting: target)] {
            XCTAssertFalse(text.contains("a+b/c=="), text)
            XCTAssertFalse(text.contains("a%2Bb"), text)
        }
        var dumped = ""
        dump(target, to: &dumped)
        XCTAssertFalse(dumped.contains("a+b/c=="), dumped)

        XCTAssertEqual(ShareLinks.target("https://socialhub-ui-demo.vercel.app/s/demo_my-workbench-update#k=demo-sample-key")?.key, "demo-sample-key")
        XCTAssertEqual(ShareLinks.target("https://socialhub.glowingkitty.com/s/AbCdEfGhIjKlMnOp/#x=1&k=key")?.key, "key")
        // Cut off: the token without its key (the viewer says the link doesn't work).
        let cut = try XCTUnwrap(ShareLinks.target("https://socialhub.glowingkitty.com/s/AbCdEfGhIjKlMnOp"))
        XCTAssertNil(cut.key)
        XCTAssertNil(ShareLinks.target("https://socialhub.glowingkitty.com/s/AbCdEfGhIjKlMnOp#k=\(String(repeating: "x", count: 201))")?.key)
        // Not share links.
        XCTAssertNil(ShareLinks.target("https://socialhub.glowingkitty.com/s/short#k=x"))
        XCTAssertNil(ShareLinks.target("https://socialhub.glowingkitty.com/s/AbCdEfGh.jKlMnOp#k=x"))
        XCTAssertNil(ShareLinks.target("https://socialhub.glowingkitty.com/p/AbCdEfGhIjKlMnOp"))
        XCTAssertNil(ShareLinks.target("https://example.org/s/AbCdEfGhIjKlMnOp#k=x"))
        XCTAssertNil(ShareLinks.target("socialhub://s/AbCdEfGhIjKlMnOp#k=x"))
        XCTAssertTrue(ShareLinks.isSharePath("/s/AbCdEfGhIjKlMnOp"))
        XCTAssertFalse(ShareLinks.isSharePath("/s/AbCdEfGhIjKlMnOp/x"))
    }

    func testTheWarningIsRememberedOnThisDevice() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "PostSharingTests-\(UUID().uuidString)"))
        let warning = ShareLinkWarning(defaults: defaults)
        XCTAssertFalse(warning.seen)
        warning.remember()
        XCTAssertTrue(ShareLinkWarning(defaults: defaults).seen)
        warning.reset()
        XCTAssertFalse(warning.seen)
    }

    // MARK: Fixture demo

    func testFixtureBackendChangesTheAudienceAndSharesByDemoLink() throws {
        let holder = Holder(DemoState(fixtures: try SocialHubKitTests.fixtures()))
        let backend = FixtureBackend(holder: holder)
        let id = "my-workbench-update"
        XCTAssertEqual(holder.state.posts.first { $0.id == id }?.audience, "met")

        try backend.posts.changeAudience(post: id, to: "close")
        XCTAssertEqual(holder.state.posts.first { $0.id == id }?.audience, "close")

        let link = try backend.posts.shareLink(post: id)
        XCTAssertEqual(link, "https://socialhub-ui-demo.vercel.app/s/demo_my-workbench-update#k=demo-sample-key")
        XCTAssertEqual(holder.state.posts.first { $0.id == id }?.sharedByLink, true)
        let target = try XCTUnwrap(ShareLinks.target(link))
        let opened = try XCTUnwrap(ShareLinks.demoOpen(target, posts: holder.state.posts))
        XCTAssertEqual(opened.id, id)
        let view = ShareLinks.viewerPost(opened)
        XCTAssertEqual(view.text, opened.text)
        XCTAssertEqual(view.likes, 0)
        XCTAssertFalse(view.liked)
        XCTAssertTrue(view.comments.isEmpty)
        XCTAssertNil(view.sharedByLink)
        XCTAssertNil(ShareLinks.demoOpen(ShareLinkTarget(token: target.token, key: nil), posts: holder.state.posts))

        try backend.posts.stopSharing(post: id)
        XCTAssertNil(holder.state.posts.first { $0.id == id }?.sharedByLink)
        XCTAssertNil(ShareLinks.demoOpen(target, posts: holder.state.posts))

        _ = try backend.posts.shareLink(post: id)
        try backend.posts.changeAudience(post: id, to: "public")
        XCTAssertNil(holder.state.posts.first { $0.id == id }?.sharedByLink)
        XCTAssertEqual(try backend.posts.shareLink(post: id), "https://socialhub-ui-demo.vercel.app/p/my-workbench-update")
        XCTAssertNil(ShareLinks.demoOpen(target, posts: holder.state.posts))
        XCTAssertNil(ShareLinks.demoOpen(ShareLinkTarget(token: "demo_unknown-post___", key: "k"), posts: holder.state.posts))
        XCTAssertEqual(ShareLinks.demoToken(postId: "a"), "demo_a__________")
    }

    // MARK: Live core

    func testLiveOpsChangeTheAudienceShareStopAndOpenWithoutAnAccount() async throws {
        let bridge = FakeBridge()
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "PostSharingTests-\(UUID().uuidString)"))
        let store = LocalProfileStore(defaults: defaults)
        store.accept(name: "ari")
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let session = LiveSession(client: client, profileStore: store, autoPoll: false, sleep: { _ in })

        // Without an account: a shared post opens, and a stopped link answers nil.
        bridge.sharedPost = ["id": "c", "author": "ari", "author_id": "me1", "created_at": "2026-11-27T10:00:00.000Z",
                             "text": "Hello c", "body_access": "available", "shared_by_link": true,
                             "edited_at": "2026-11-27T11:00:00Z",
                             "previous_versions": [["revision": 0, "created_at": "2026-11-27T10:00:00Z", "text": "Earlier text"]],
                             "media": [["index": 0, "mime": "image/jpeg", "size": 10, "preview": true]]]
        let target = ShareLinkTarget(token: "AbCdEfGhIjKlMnOp", key: "k+y")
        let opened = await session.openSharedPost(target)
        let view = try XCTUnwrap(opened)
        XCTAssertEqual(bridge.args(of: "shared_post_open"), ["token": "AbCdEfGhIjKlMnOp", "key": "k+y"])
        XCTAssertEqual(view.post.id, "shared-c")
        XCTAssertEqual(view.corePostId, "c")
        XCTAssertEqual(view.author, "ari")
        XCTAssertEqual(view.post.text, "Hello c")
        XCTAssertNotNil(view.post.editedAt)
        XCTAssertEqual(view.post.previousVersions?.map(\.text), ["Earlier text"])
        XCTAssertEqual(view.post.likes, 0)
        XCTAssertNil(view.post.sharedByLink)
        XCTAssertEqual(view.media.map(\.index), [0])
        // The author's profile opens (web shared-visit.ts): signed out, an account person.
        XCTAssertEqual(view.authorCoreId, "me1")
        XCTAssertEqual(view.authorId, "acct:me1")
        let cut = await session.openSharedPost(ShareLinkTarget(token: "AbCdEfGhIjKlMnOp", key: nil))
        XCTAssertNil(cut)
        bridge.sharedPost = .null
        let stopped = await session.openSharedPost(target)
        XCTAssertNil(stopped)

        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        bridge.feed = [LivePostsTests.corePost("c", author: "me1", username: "ari")]
        try await session.refreshFeed()
        // Your own shared post opens your own profile.
        bridge.sharedPost = ["id": "c", "author": "ari", "author_id": "me1", "created_at": "2026-11-27T10:00:00.000Z",
                             "text": "Hello c", "body_access": "available"]
        let own = await session.openSharedPost(target)
        XCTAssertEqual(own?.authorId, "me")
        bridge.sharedPost = .null

        let outcome = try await session.changePostAudience("c", audience: "close")
        XCTAssertEqual(bridge.args(of: "post_audience"), ["id": "c", "audience": "close"])
        XCTAssertEqual(PostAudienceCopy.result(outcome, to: "close"), "Only your close friends can see your post now.")

        let link = try await session.postShareLink("c")
        XCTAssertEqual(bridge.args(of: "post_share_link"), ["id": "c"])
        XCTAssertEqual(link, "https://socialhub.glowingkitty.com/s/AbCdEfGhIjKlMnOpQrStUv#k=k%2By%2F%3D%3D")
        XCTAssertEqual(session.posts?.first { $0.id == "c" }?.sharedByLink, true)

        try await session.stopSharingPost("c")
        XCTAssertEqual(bridge.args(of: "post_stop_sharing"), ["id": "c"])
        XCTAssertNil(session.posts?.first { $0.id == "c" }?.sharedByLink)

        var row = LivePostsTests.corePost("d", author: "me1", username: "ari")
        row["shared_by_link"] = true
        XCTAssertEqual(LivePosts.post(row, authorId: "me")?.sharedByLink, true)
        XCTAssertNil(LivePosts.post(LivePostsTests.corePost("e"), authorId: "x")?.sharedByLink)
    }
}

/// A post opened by share link opens its author's profile with the post pinned for this visit
/// (web shared-visit.ts, tests/flows/posts-sharing.spec.ts).
final class SharedVisitTests: XCTestCase {
    private func shown(author: String = "me", source: String = "my-workbench-update") -> SharedVisitPost {
        let post = Post(id: source, authorId: author, text: "I labelled the spare tools", time: "", audience: "public",
                        liked: false, likes: 0, comments: [])
        return SharedVisitPost(post: post, author: SharedPostAuthor(name: "alex", avatarId: author), authorId: author, sourceId: source)
    }

    func testAVisitPinsThePostOnItsAuthorsProfileOnly() {
        var visit = SharedVisit()
        let link = ShareLinkTarget(token: "demo_my-workbench-update", key: "k")
        XCTAssertTrue(visit.start(link))
        XCTAssertEqual(visit.phase, .loading)
        XCTAssertFalse(visit.start(link), "the same link twice keeps the one shown")
        XCTAssertTrue(visit.finish(shown(), visit: visit.visit), "the author's profile opens")
        XCTAssertTrue(visit.highlight)
        XCTAssertEqual(SharedVisit.highlightSeconds, 2.6)
        XCTAssertEqual(visit.pinned(for: "me")?.sourceId, "my-workbench-update")
        XCTAssertNil(visit.pinned(for: "lena"))
        // The shared post is not listed twice; the author's other posts follow.
        let other = Post(id: "my-community-note", authorId: "me", text: "", time: "", audience: "met", liked: false, likes: 0, comments: [])
        XCTAssertEqual(visit.listed([shown().post, other], for: "me").map(\.id), ["my-community-note"])
        XCTAssertEqual(visit.listed([shown().post, other], for: "lena").count, 2)
        visit.endHighlight(visit: visit.visit - 1)
        XCTAssertTrue(visit.highlight, "an older visit's timer changes nothing")
        visit.endHighlight(visit: visit.visit)
        XCTAssertFalse(visit.highlight)
        XCTAssertFalse(String(describing: visit).contains("k"), "the key is never printed")
        visit.dismiss()
        XCTAssertNil(visit.pinned(for: "me"))
        XCTAssertNil(visit.target)
    }

    func testADeadLinkOrOneWithoutAnAuthorShowsTheNote() {
        var visit = SharedVisit()
        XCTAssertTrue(visit.start(ShareLinkTarget(token: "demo_unknown-post___", key: nil)))
        XCTAssertFalse(visit.finish(nil, visit: visit.visit))
        XCTAssertEqual(visit.phase, .expired)
        var anonymous = SharedVisit()
        _ = anonymous.start(ShareLinkTarget(token: "AbCdEfGhIjKlMnOp", key: "k"))
        XCTAssertFalse(anonymous.finish(shown(author: ""), visit: anonymous.visit))
        XCTAssertEqual(anonymous.phase, .expired)
        // A late answer for an older link is ignored.
        var late = SharedVisit()
        _ = late.start(ShareLinkTarget(token: "AbCdEfGhIjKlMnOp", key: "a"))
        let first = late.visit
        _ = late.start(ShareLinkTarget(token: "QrStUvWxYzAbCdEf", key: "b"))
        XCTAssertFalse(late.finish(shown(), visit: first))
        XCTAssertEqual(late.phase, .loading)
    }

    func testAnUnknownAuthorIsKnownByTheirUsernameForThisVisit() throws {
        let person = SharedVisit.visitPerson(id: "acct:a1", username: "river_jo")
        XCTAssertEqual(person.name, "river_jo")
        XCTAssertEqual(person.handle, "river_jo")
        XCTAssertEqual(person.avatar, "", "initials, never a picture")
        XCTAssertFalse(person.connected)
    }

    func testGuestsReadTheAuthorsPublicPosts() throws {
        let api = try XCTUnwrap(URL(string: "https://api.example.org"))
        XCTAssertEqual(PublicAuthorPosts.url(api: api, author: "a1").absoluteString, "https://api.example.org/public/authors/a1/posts")
        XCTAssertEqual(PublicAuthorPosts.coreId(personId: "acct:a1"), "a1")
        XCTAssertEqual(PublicAuthorPosts.coreId(personId: "public-preview:a1"), "a1")
        XCTAssertNil(PublicAuthorPosts.coreId(personId: "public-preview:"))
        XCTAssertNil(PublicAuthorPosts.coreId(personId: "me"))
        let body = #"{"posts":[{"id":"p1","username":"river_jo","text":"Hello","created_at":"2026-11-27T10:00:00.000Z"}]}"#
        let posts = try PublicAuthorPosts.decode(Data(body.utf8), personId: "public-preview:a1")
        XCTAssertEqual(posts.map(\.id), ["p1"])
        XCTAssertEqual(posts.first?.authorId, "public-preview:a1")
        XCTAssertEqual(posts.first?.audience, "public")
        XCTAssertEqual(posts.first?.text, "Hello")
        XCTAssertNotNil(posts.first?.createdAt)
    }
}
