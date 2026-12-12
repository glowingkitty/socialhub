// Posts paging (10 posts, the "Around you" break, "Show more posts"), AI labels per media and
// the media badge column. They run only on Marco's Mac (apple/README.md "Build and test on the
// Mac"), never in the cloud or on the dev server.
// Web counterparts: frontend/src/lib/components/PostsOverview.tsx, AroundYou.tsx, MediaBadges.tsx,
// frontend/src/lib/post-ai.ts, frontend/src/lib/backend/real.ts; web tests
// tests/components/posts-paging.spec.ts, tests/components/post-ai-label.spec.ts
import XCTest
@testable import SocialHubKit

final class PostPagingTests: XCTestCase {
    private func group(_ key: String, _ count: Int, from start: Int = 0) -> ListGroup<Int> {
        ListGroup(key: key, heading: ListHeading(title: key), city: nil, distanceKm: nil, items: Array(start..<(start + count)))
    }

    // MARK: Paging

    func testFirstPageCutsAcrossGroupsAndKeepsTheHeadings() {
        // The web preview `paged`: Berlin 6, Potsdam 19.
        let groups = [group("Berlin", 6), group("Potsdam", 19, from: 6)]
        let page = PostPaging.page(groups, limit: 10)
        XCTAssertEqual(page.shown, 10)
        XCTAssertEqual(page.groups.map(\.group.key), ["Berlin", "Potsdam"])
        XCTAssertEqual(page.groups.map(\.start), [0, 6])
        XCTAssertEqual(page.groups.map(\.group.items.count), [6, 4])
        XCTAssertEqual(PostPaging.page(groups, limit: 20).shown, 20)
        XCTAssertEqual(PostPaging.page(groups, limit: 30).shown, 25)
        XCTAssertEqual(PostPaging.page([group("A", 12), group("B", 3)], limit: 10).groups.map(\.group.key), ["A"],
                       "a group after the limit drops out")
    }

    // MARK: Feed rows (one lazy stack; owner bug 12 Dec 2026: empty space, a post twice, jump to top)

    private struct Item: Identifiable, Equatable { let id: String }
    private func posts(_ key: String, _ ids: [String]) -> ListGroup<Item> {
        ListGroup(key: key, heading: ListHeading(kicker: "Posts from", title: key), items: ids.map(Item.init))
    }

    func testFeedRowsHaveUniqueIdsEvenWithARepeatedPostOrGroupKey() {
        // "People you've met · Around the world" with one post, then filler groups that repeat it
        // and reuse a key: every row id must be unique, the repeated post is listed once.
        let groups = [posts("circle-d:unplaced", ["p1"]),
                      posts("circle-e:city:berlin", (2...12).map { "p\($0)" } + ["p1"]),
                      posts("circle-e:city:berlin", ["p13", "p1"])]
        let rows = PostPaging.rows(groups, limit: 10, hasMore: true).rows
        let ids = rows.map(\.id)
        XCTAssertEqual(ids.count, Set(ids).count, "duplicate row ids: \(ids)")
        let shown = PostPaging.posts(of: rows).map(\.id)
        XCTAssertEqual(shown, ["p1"] + (2...10).map { "p\($0)" }, "each post once, in feed order")
        let all = PostPaging.posts(of: PostPaging.rows(groups, limit: .max, hasMore: false).rows).map(\.id)
        XCTAssertEqual(all.count, Set(all).count)
        XCTAssertEqual(all.count, 13)
        let headings = PostPaging.rows(groups, limit: .max, hasMore: false).rows.compactMap { row -> String? in
            if case .heading(let key, _, _) = row { return key }
            return nil
        }
        XCTAssertEqual(headings, ["circle-d:unplaced", "circle-e:city:berlin", "circle-e:city:berlin#2"])
    }

    func testFeedRowsOrderHeadingPostsBreakAndButton() {
        let groups = [posts("met", ["a"]), posts("berlin", (1...14).map { "b\($0)" })]
        let page = PostPaging.rows(groups, limit: 10, hasMore: true)
        XCTAssertEqual(page.shown, 10)
        XCTAssertEqual(page.rows.map(\.id),
                       ["heading:met", "post:a", "heading:berlin"] + (1...9).map { "post:b\($0)" } + ["break:10", "more"])
        if case .heading(_, _, let first) = page.rows[0] { XCTAssertTrue(first) } else { XCTFail() }
        if case .heading(_, _, let first) = page.rows[2] { XCTAssertFalse(first) } else { XCTFail() }
        // After "Show more posts": the first break stays, the rest follow, the button ends the list.
        let next = PostPaging.rows(groups, limit: 20, hasMore: false)
        XCTAssertEqual(next.shown, 15)
        XCTAssertEqual(next.rows.filter { if case .pageBreak = $0 { return true }; return false }.map(\.id), ["break:10"])
        XCTAssertFalse(next.rows.contains { $0.id == "more" })
        // Fewer than a page with older posts on the server: no break, the button after the last post.
        let short = PostPaging.rows([posts("met", ["a"])], limit: 10, hasMore: true)
        XCTAssertEqual(short.rows.map(\.id), ["heading:met", "post:a", "more"])
    }

    func testFeedRowsInTheGridKeepOneRowPerRun() {
        let groups = [posts("berlin", (1...14).map { "b\($0)" })]
        let page = PostPaging.rows(groups, limit: 20, hasMore: false, grid: true)
        XCTAssertEqual(page.rows.map(\.id), ["heading:berlin", "tiles:berlin:0", "break:10", "tiles:berlin:10"])
        XCTAssertEqual(PostPaging.posts(of: page.rows).count, 14)
    }

    func testChunksSplitAtPageBoundaries() {
        XCTAssertEqual(PostPaging.chunks(count: 6, start: 0), [0..<6])
        XCTAssertEqual(PostPaging.chunks(count: 14, start: 6), [0..<4, 4..<14])
        XCTAssertEqual(PostPaging.chunks(count: 19, start: 6), [0..<4, 4..<14, 14..<19])
        XCTAssertEqual(PostPaging.chunks(count: 10, start: 0), [0..<10])
        XCTAssertEqual(PostPaging.chunks(count: 0, start: 0), [])
    }

    func testBreaksOnlyWhereMorePostsFollow() {
        // 25 posts: 10 shown, more behind the button → one break, the button goes with it.
        var hasMore = PostPaging.hasMore(total: 25, shown: 10, hasOlder: false)
        XCTAssertTrue(hasMore)
        XCTAssertTrue(PostPaging.breakAfter(end: 10, shown: 10, hasMore: hasMore))
        XCTAssertTrue(PostPaging.endsAtBreak(shown: 10))
        // 20 shown: two breaks.
        XCTAssertTrue(PostPaging.breakAfter(end: 10, shown: 20, hasMore: true))
        XCTAssertTrue(PostPaging.breakAfter(end: 20, shown: 20, hasMore: true))
        XCTAssertFalse(PostPaging.breakAfter(end: 15, shown: 20, hasMore: true))
        // All 25 shown: no third break and no button.
        hasMore = PostPaging.hasMore(total: 25, shown: 25, hasOlder: false)
        XCTAssertFalse(hasMore)
        XCTAssertTrue(PostPaging.breakAfter(end: 20, shown: 25, hasMore: hasMore))
        XCTAssertFalse(PostPaging.endsAtBreak(shown: 25))
        // Exactly 20 posts, all shown, nothing older: no break at the end.
        XCTAssertFalse(PostPaging.breakAfter(end: 20, shown: 20, hasMore: false))
        // Live mode: older pages on the server keep the button.
        XCTAssertTrue(PostPaging.hasMore(total: 20, shown: 20, hasOlder: true))
        XCTAssertEqual(PostPaging.block(end: 10), 0)
        XCTAssertEqual(PostPaging.block(end: 30), 2)
    }

    func testShowMoreAddsAPageAndLoadsOlderOnlyWhenNeeded() {
        XCTAssertEqual(PostPaging.nextLimit(after: 10), 20)
        XCTAssertTrue(PostPaging.needsOlder(loaded: 15, next: 20, hasOlder: true))
        XCTAssertFalse(PostPaging.needsOlder(loaded: 30, next: 20, hasOlder: true))
        XCTAssertFalse(PostPaging.needsOlder(loaded: 15, next: 20, hasOlder: false))
    }

    func testDeepLinkTargetAlwaysFitsIntoTheShownPages() {
        XCTAssertEqual(PostPaging.shownLimit(limit: 10, targetIndex: nil), 10)
        XCTAssertEqual(PostPaging.shownLimit(limit: 10, targetIndex: 4), 10)
        XCTAssertEqual(PostPaging.shownLimit(limit: 10, targetIndex: 10), 20)
        XCTAssertEqual(PostPaging.shownLimit(limit: 10, targetIndex: 23), 30)
        XCTAssertEqual(PostPaging.shownLimit(limit: 30, targetIndex: 3), 30)
    }

    func testPrefetchTakesTheNextPostsAndTheOnesBehindTheButton() {
        let ordered = Array(0..<25)
        XCTAssertEqual(PostPaging.prefetch(ordered, after: 3, shown: 10, hasMore: true), [4, 5, 6, 7, 10, 11, 12, 13])
        XCTAssertEqual(PostPaging.prefetch(ordered, after: 8, shown: 10, hasMore: true), [9, 10, 11, 12, 13])
        XCTAssertEqual(PostPaging.prefetch(ordered, after: 22, shown: 25, hasMore: false), [23, 24])
    }

    // MARK: AI labels

    private func post(ai: Bool? = nil, aiMedia: [Int]? = nil) -> Post {
        var post = Post.composed(id: "p", authorId: "lena", text: "t", time: "", audience: "met")
        post.ai = ai
        post.aiMedia = aiMedia
        return post
    }

    func testFixtureAiFlagDescribesTheFirstImage() {
        let fixture = post(ai: true)
        XCTAssertTrue(PostAI.hasAi(fixture))
        XCTAssertTrue(PostAI.mediaIsAi(fixture, position: 0))
        XCTAssertFalse(PostAI.mediaIsAi(fixture, position: 1))
        XCTAssertFalse(PostAI.hasAi(post()))
        XCTAssertFalse(PostAI.hasAi(post(ai: true, aiMedia: [])), "per-media labels win over the post flag")
    }

    func testPerMediaLabelsLabelOnlyThoseItems() {
        let mixed = post(ai: true, aiMedia: [0, 2])
        XCTAssertEqual((0..<3).map { PostAI.mediaIsAi(mixed, position: $0) }, [true, false, true])
    }

    func testDisclosureWordingMatchesTheWeb() {
        XCTAssertEqual(PostAI.disclosure(post(ai: true), total: 1, video: false), "Image is AI generated")
        XCTAssertEqual(PostAI.disclosure(post(ai: true), total: 0, video: false), "Image is AI generated")
        XCTAssertEqual(PostAI.disclosure(post(aiMedia: [0]), total: 1, video: true), "Video is AI generated")
        XCTAssertEqual(PostAI.disclosure(post(aiMedia: [0]), total: 3, video: false), "Item 1 of 3 is AI generated")
        XCTAssertEqual(PostAI.disclosure(post(aiMedia: [2]), total: 3, video: false), "Item 3 of 3 is AI generated")
        XCTAssertEqual(PostAI.disclosure(post(aiMedia: [0, 2]), total: 3, video: false), "2 of 3 items are AI generated")
        XCTAssertEqual(PostAI.disclosure(post(aiMedia: [0, 1]), total: 2, video: false), "All media is AI generated")
        XCTAssertEqual(PostAI.hint, "This media is labelled as generated with AI.")
    }

    func testServerLabelsMapToAttachmentPositions() {
        let labels: JSONValue = [["index": 4, "ai_generated": 93, "ai": true], ["index": 7, "ai_generated": 2, "ai": false],
                                 ["index": 9, "ai": true]]
        let media = [9, 4, 7].map { LivePostMedia(index: $0, mime: "image/jpeg", size: 1, preview: true) }
        // Attachments load sorted by index: 4, 7, 9 → positions 0 and 2.
        XCTAssertEqual(PostAI.positions(labels: labels, media: media), [0, 2])
        XCTAssertEqual(PostAI.positions(labels: labels, media: []), [4, 9])
        XCTAssertEqual(PostAI.positions(labels: .null, media: media), [])
    }

    @MainActor
    func testCorePostCarriesItsAiLabelsAndMediaCount() {
        var json = LivePostsTests.corePost("a", media: [["index": 0, "mime": "image/jpeg", "size": 10, "preview": true],
                                                        ["index": 1, "mime": "video/mp4", "size": 20, "preview": true]])
        if case .object(var object) = json {
            object["labels"] = [["index": 1, "ai_generated": 88, "ai": true]]
            json = .object(object)
        }
        let mapped = LivePosts.post(json, authorId: "acct:p2")
        XCTAssertEqual(mapped?.aiMedia, [1])
        XCTAssertEqual(mapped?.ai, true)
        XCTAssertEqual(mapped?.mediaCount, 2)
        XCTAssertEqual(mapped?.pendingMediaCount, 2, "no thumbs on this device yet")
        let plain = LivePosts.post(LivePostsTests.corePost("b"), authorId: "acct:p2")
        XCTAssertNil(plain?.aiMedia)
        XCTAssertNil(plain?.ai)
        XCTAssertNil(plain?.mediaCount)
        XCTAssertEqual(plain?.pendingMediaCount, 0)
        var loaded = mapped!
        loaded.attachments = [PostAttachment(fileExtension: "jpg", width: 4, height: 3)]
        XCTAssertEqual(loaded.pendingMediaCount, 0)
    }

    // MARK: Badges

    func testBadgeColumnPutsTheAiLabelFirst() {
        XCTAssertEqual(MediaBadgeKind.column(ai: true, isVideo: false, duration: nil, count: 3, tile: false), [.ai, .photos(3)])
        XCTAssertEqual(MediaBadgeKind.column(ai: true, isVideo: true, duration: "0:14", count: 1, tile: false), [.ai, .duration("0:14")])
        XCTAssertEqual(MediaBadgeKind.column(ai: false, isVideo: false, duration: nil, count: 2, tile: false), [.photos(2)])
        XCTAssertEqual(MediaBadgeKind.column(ai: false, isVideo: false, duration: nil, count: 1, tile: false), [])
        // Grid tiles: the play badge (with or without its duration) below the AI label.
        XCTAssertEqual(MediaBadgeKind.column(ai: true, isVideo: true, duration: "0:14", count: 1, tile: true), [.ai, .video("0:14")])
        XCTAssertEqual(MediaBadgeKind.column(ai: false, isVideo: true, duration: nil, count: 1, tile: true), [.video(nil)])
        XCTAssertEqual(MediaBadgeKind.column(ai: true, isVideo: false, duration: nil, count: 3, tile: true), [.ai, .photos(3)])
    }

    // MARK: Around you

    func testAroundYouPicksNearbyPeopleEventsAndSpacesAndRotates() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        let grouper = ListGrouper(knownCities: fixtures.knownCities)
        func picks(_ block: Int) -> NearbyPicks {
            NearbyPicks.make(me: fixtures.me, people: fixtures.people, events: fixtures.events, spaces: fixtures.spaces,
                             city: "Berlin", block: block, grouper: grouper, fixtures: fixtures)
        }
        let first = picks(0)
        XCTAssertFalse(first.people.isEmpty)
        XCTAssertLessThanOrEqual(first.people.count, 4)
        XCTAssertLessThanOrEqual(first.events.count, 2)
        XCTAssertLessThanOrEqual(first.spaces.count, 2)
        XCTAssertFalse(first.events.isEmpty)
        XCTAssertFalse(first.spaces.isEmpty)
        XCTAssertFalse(first.people.contains { $0.id == fixtures.me.id })
        for person in first.people {
            XCTAssertTrue(CircleOrder.placement(person, here: "Berlin", grouper: grouper).nearby, person.id)
        }
        let circles = first.people.map { CircleOrder.placement($0, here: "Berlin", grouper: grouper).circle }
        XCTAssertEqual(circles, circles.sorted(), "closest circles first")
        let nearby = fixtures.people.filter { $0.id != fixtures.me.id && CircleOrder.placement($0, here: "Berlin", grouper: grouper).nearby }
        if nearby.count > 4 {
            XCTAssertNotEqual(picks(1).people.map(\.id), first.people.map(\.id), "the next break shows the next people")
        }
        XCTAssertTrue(NearbyPicks.make(me: fixtures.me, people: [], events: [], spaces: [], city: "Berlin", block: 0,
                                       grouper: grouper).isEmpty)
    }

    func testRotateWrapsAround() {
        XCTAssertEqual(NearbyPicks.rotate([1, 2, 3, 4, 5], block: 0, count: 2), [1, 2])
        XCTAssertEqual(NearbyPicks.rotate([1, 2, 3, 4, 5], block: 2, count: 2), [5, 1])
        XCTAssertEqual(NearbyPicks.rotate([1, 2], block: 3, count: 2), [1, 2])
    }
}
