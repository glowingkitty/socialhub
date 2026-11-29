// "Hide AI-generated media" (29 Nov 2026) and post places opening the map of the same list.
// Web counterparts: frontend/tests/unit/ai-filter.spec.ts, frontend/tests/flows/posts-ai-filter.spec.ts,
// frontend/tests/flows/posts-place.spec.ts, frontend/src/lib/post-place.ts (focusFor, focusedPost).
import XCTest
@testable import SocialHubKit

final class AiMediaFilterTests: XCTestCase {
    private func post(_ id: String, ai: Bool? = nil, aiMedia: [Int]? = nil, audience: String = "public") -> Post {
        var post = Post.composed(id: id, authorId: "a", text: id, time: "", audience: audience)
        post.ai = ai
        post.aiMedia = aiMedia
        return post
    }

    func testOnlyPostsWithTheAiLabelAreHiddenAndUncheckedPostsNeverAre() {
        let posts = [post("ai", ai: true), post("mixed", aiMedia: [1]), post("real", aiMedia: []), post("met", audience: "met")]
        let off = AiMediaFilter.split(posts, hide: false)
        XCTAssertEqual(off.kept, posts)
        XCTAssertEqual(off.hidden, 0)
        let on = AiMediaFilter.split(posts, hide: true)
        XCTAssertEqual(on.kept.map(\.id), ["real", "met"])
        XCTAssertEqual(on.hidden, 2)
        XCTAssertEqual(AiMediaFilter.hiddenText(1), "1 post with AI media hidden")
        XCTAssertEqual(AiMediaFilter.hiddenText(3), "3 posts with AI media hidden")
    }

    func testTheLatestOwnPostWithAiMediaIsCollapsedOnlyWhileTheFilterIsOn() {
        XCTAssertTrue(AiMediaFilter.collapsesPinned(post("own", ai: true), hide: true))
        XCTAssertFalse(AiMediaFilter.collapsesPinned(post("own", ai: true), hide: false))
        XCTAssertFalse(AiMediaFilter.collapsesPinned(post("own"), hide: true))
        XCTAssertFalse(AiMediaFilter.collapsesPinned(nil, hide: true))
        XCTAssertEqual(AiMediaFilter.collapsedText, "Hidden by your filter: this post has AI media.")
        XCTAssertEqual(AiMediaFilter.toggleLabel, "Hide AI-generated media")
        XCTAssertEqual(AiMediaFilter.storageKey, "socialhub-hide-ai-media")
    }

    func testTheSyncedValueIsReadFromThePreferences() {
        XCTAssertEqual(AiMediaFilter.synced(["hide_ai_media": true]), true)
        XCTAssertEqual(AiMediaFilter.synced(["hide_ai_media": false]), false)
        XCTAssertNil(AiMediaFilter.synced([:]))
        XCTAssertNil(AiMediaFilter.synced(nil))
        XCTAssertNil(AiMediaFilter.synced(["hide_ai_media": "yes"]))
    }

    func testTheDemoMotionStudyIsLabelledAi() throws {
        let state = DemoState(fixtures: try SocialHubKitTests.fixtures())
        let studio = try XCTUnwrap(state.posts.first { $0.id == "studio-motion" })
        XCTAssertTrue(AiMediaFilter.hasAiMedia(studio))
        let lena = state.posts.filter { $0.authorId == "lena" }
        XCTAssertEqual(AiMediaFilter.split(lena, hide: true).hidden, 1)
    }

    // MARK: Post place → the map of the same list

    func testAFocusBelongsToTheListItWasTappedIn() throws {
        var tapped = post("older-own")
        tapped.location = PostLocation(precision: "city", label: "Berlin", latitude: 52.52, longitude: 13.405)
        let focus = try XCTUnwrap(PostMapFocus(post: tapped, scope: .profile("me"), after: nil))
        XCTAssertEqual(focus.stamp, 1)
        XCTAssertEqual(focus.point, GeoPoint(latitude: 52.52, longitude: 13.405))
        XCTAssertNil(focus.forScope(.feed), "a profile's tap never moves the feed map")
        XCTAssertNil(focus.forScope(.profile("lena")))
        XCTAssertEqual(focus.forScope(.profile("me"))?.postID, "older-own")
        XCTAssertEqual(PostListScope.profile("me").profileID, "me")
        XCTAssertNil(PostListScope.feed.profileID)
        let again = try XCTUnwrap(PostMapFocus(post: tapped, scope: .feed, after: focus))
        XCTAssertEqual(again.stamp, 2)
        XCTAssertNil(PostMapFocus(post: post("no-place"), scope: .feed, after: nil))
    }

    func testTheTappedPostAlwaysGetsItsPin() throws {
        var tapped = post("older-own")
        tapped.location = PostLocation(precision: "city", label: "Berlin", latitude: 52.52, longitude: 13.405)
        let listed = [post("latest"), post("lena")]
        let focus = try XCTUnwrap(PostMapFocus(post: tapped, scope: .feed, after: nil))
        // The feed map lists only the latest own post: the older one is added for its pin.
        XCTAssertEqual(PostMapFocus.mapPosts(listed, focus: focus).map(\.id), ["latest", "lena", "older-own"])
        XCTAssertEqual(PostMapFocus.mapPosts(listed + [tapped], focus: focus).map(\.id), ["latest", "lena", "older-own"])
        XCTAssertEqual(PostMapFocus.mapPosts(listed, focus: nil).map(\.id), ["latest", "lena"])
    }
}

@MainActor
final class LivePreferencesTests: XCTestCase {
    func testTheAccountsChoiceIsSyncedThroughTheCore() async throws {
        let bridge = FakeBridge()
        let store = LocalProfileStore(defaults: UserDefaults(suiteName: "LivePreferencesTests-\(UUID().uuidString)")!)
        store.accept(username: "ari")
        let client = CoreClient(apiURL: bridge.apiURL, bridge: bridge, journal: MemoryJournalStore(), masterStore: MemoryMasterKeyStore())
        let session = LiveSession(client: client, profileStore: store, autoPoll: false, sleep: { _ in })
        // Guests keep the choice on the device: no core call.
        let guestPreferences = try await session.loadPreferences()
        XCTAssertNil(guestPreferences)
        try await session.setPreference(AiMediaFilter.preferenceKey, .bool(true))
        XCTAssertFalse(bridge.ops().contains("preference_set"))

        try await session.logIn(email: "ari@example.org", password: "correct horse battery", code: "123456")
        let empty = try await session.loadPreferences()
        XCTAssertNil(AiMediaFilter.synced(empty))
        try await session.setPreference(AiMediaFilter.preferenceKey, .bool(true))
        XCTAssertEqual(bridge.args(of: "preference_set")?["key"], "hide_ai_media")
        XCTAssertEqual(bridge.args(of: "preference_set")?["value"], true)
        // Another device turned it off: the synced value wins on the next sign-in.
        bridge.preferences["hide_ai_media"] = false
        let synced = try await session.loadPreferences()
        XCTAssertEqual(AiMediaFilter.synced(synced), false)
    }
}
