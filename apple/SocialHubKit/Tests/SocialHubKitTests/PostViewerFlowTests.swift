import XCTest
@testable import SocialHubKit

// Web counterpart: frontend/tests/flows/viewer-fixes.spec.ts (owner requests, 29 Nov 2026).
final class PostViewerFlowTests: XCTestCase {
    func testDismissalRequiresEnoughTravelOrSpeedAndNoReversal() {
        XCTAssertFalse(PostViewerFlow.shouldDismiss(distance: 12, extent: 400, velocity: 0.7))
        XCTAssertFalse(PostViewerFlow.shouldDismiss(distance: 100, extent: 400, velocity: -0.3))
        XCTAssertTrue(PostViewerFlow.shouldDismiss(distance: 85, extent: 400, velocity: 0))
        XCTAssertTrue(PostViewerFlow.shouldDismiss(distance: 35, extent: 400, velocity: 0.6))
    }
    private let counts = [2, 0, 3]

    private func step(_ direction: Int, post: Int, attachment: Int, end: Bool = false) -> PostViewerStep {
        PostViewerFlow.step(direction, post: post, attachment: attachment, posts: counts.count,
                            count: { self.counts[$0] }, closesPastEnd: end)
    }

    func testStepsThroughAttachmentsThenPosts() {
        XCTAssertEqual(step(1, post: 0, attachment: 0), .attachment(1))
        XCTAssertEqual(step(1, post: 0, attachment: 1), .post(index: 1, attachment: 0))
        XCTAssertEqual(step(1, post: 1, attachment: 0), .post(index: 2, attachment: 0))
        XCTAssertEqual(step(-1, post: 2, attachment: 0), .post(index: 1, attachment: 0))
        XCTAssertEqual(step(-1, post: 1, attachment: 0), .post(index: 0, attachment: 1), "Back lands on the last attachment")
        XCTAssertEqual(step(-1, post: 0, attachment: 0), .none)
        XCTAssertEqual(step(-1, post: 0, attachment: 0, end: true), .none, "Only going down past the end closes")
        XCTAssertEqual(step(0, post: 0, attachment: 0), .none)
    }

    func testPastTheLastPostEndsOnlyWhereTheListAsksForIt() {
        XCTAssertEqual(step(1, post: 2, attachment: 1), .attachment(2))
        XCTAssertEqual(step(1, post: 2, attachment: 2), .none)
        XCTAssertEqual(step(1, post: 2, attachment: 2, end: true), .end)
    }

    func testBreakAfterAPosition() {
        XCTAssertEqual(PostPaging.breakEnd(after: 0, shown: 20, hasMore: false), 10)
        XCTAssertEqual(PostPaging.breakEnd(after: 9, shown: 20, hasMore: false), 10)
        XCTAssertEqual(PostPaging.breakEnd(after: 10, shown: 20, hasMore: true), 20)
        XCTAssertNil(PostPaging.breakEnd(after: 12, shown: 20, hasMore: false), "No break after the last batch without more posts")
        XCTAssertNil(PostPaging.breakEnd(after: 3, shown: 7, hasMore: true), "Fewer than 10 shown: the button follows the posts")
        XCTAssertEqual(PostPaging.breakEnd(after: -1, shown: 10, hasMore: true), 10, "The pinned post counts as before the first")
    }

    func testClosingLandsOnTheLastViewedPost() {
        let ids = (0..<10).map { "p\($0)" }
        XCTAssertEqual(PostViewerFlow.landing(.init(opened: "p2", last: "p2", ended: false), shownIDs: ids, hasMore: true, paged: true), .stay)
        XCTAssertEqual(PostViewerFlow.landing(.init(opened: "p2", last: "p5", ended: false), shownIDs: ids, hasMore: true, paged: true), .post("p5"))
        XCTAssertEqual(PostViewerFlow.landing(.init(opened: "p2", last: "p5", ended: false), shownIDs: ids, hasMore: false, paged: false), .post("p5"))
    }

    func testPastTheEndLandsOnAroundYouOrShowMore() {
        let ten = (0..<10).map { "p\($0)" }
        let end = PostViewerExit(opened: "p0", last: "p9", ended: true)
        XCTAssertEqual(PostViewerFlow.landing(end, shownIDs: ten, hasMore: true, paged: true), .pageBreak(end: 10))
        XCTAssertEqual(PostViewerFlow.landing(end, shownIDs: ten, hasMore: false, paged: true), .post("p9"), "Nothing follows: the post")
        let seven = Array(ten.prefix(7))
        let short = PostViewerExit(opened: "p0", last: "p6", ended: true)
        XCTAssertEqual(PostViewerFlow.landing(short, shownIDs: seven, hasMore: true, paged: true), .showMore)
        XCTAssertEqual(PostViewerFlow.landing(short, shownIDs: seven, hasMore: false, paged: true), .post("p6"))
        // A trailing text post: the break after the last media post's batch.
        let twenty = (0..<20).map { "p\($0)" }
        XCTAssertEqual(PostViewerFlow.landing(.init(opened: "p0", last: "p18", ended: true), shownIDs: twenty, hasMore: true, paged: true),
                       .pageBreak(end: 20))
        XCTAssertEqual(PostViewerFlow.landing(.init(opened: "p0", last: "p4", ended: true), shownIDs: twenty, hasMore: true, paged: true),
                       .pageBreak(end: 10))
        // The pinned latest own post; a post outside the list; the profile (no breaks).
        XCTAssertEqual(PostViewerFlow.landing(.init(opened: "me", last: "me", ended: true), shownIDs: ten, pinnedID: "me",
                                              hasMore: true, paged: true), .pageBreak(end: 10))
        XCTAssertEqual(PostViewerFlow.landing(.init(opened: "x", last: "x", ended: true), shownIDs: ten, hasMore: true, paged: true), .post("x"))
        XCTAssertEqual(PostViewerFlow.landing(end, shownIDs: ten, hasMore: true, paged: false), .post("p9"))
    }

    func testRightColumnGeometry() {
        // Web: 2 × 44px buttons with an 8px gap (half 48px); arrows 28px clear of the stack.
        XCTAssertEqual(PostViewerLayout.actionsHalf(draft: false), 48)
        XCTAssertEqual(PostViewerLayout.actionsHalf(draft: true), 0)
        XCTAssertEqual(PostViewerLayout.arrowCentreOffset(draft: false), 98)
        XCTAssertEqual(PostViewerLayout.arrowCentreOffset(draft: true), 50)
        let arrowTop = PostViewerLayout.arrowCentreOffset(draft: false) - PostViewerLayout.arrowSize / 2
        XCTAssertEqual(arrowTop - PostViewerLayout.actionsHalf(draft: false), PostViewerLayout.arrowGap)
        XCTAssertGreaterThanOrEqual(PostViewerLayout.actionHeight, 44)
    }

    func testCaptionToggleOnlyWhenCutAndNeverOverComments() {
        XCTAssertTrue(PostViewerCaption.isCut(full: 66, shown: 44))
        XCTAssertFalse(PostViewerCaption.isCut(full: 44.5, shown: 44))
        XCTAssertFalse(PostViewerCaption.isCut(full: 22, shown: 22))
        XCTAssertTrue(PostViewerCaption.showsToggle(truncated: true, captionOpen: false, commentsOpen: false, commentsClosing: false))
        XCTAssertFalse(PostViewerCaption.showsToggle(truncated: false, captionOpen: false, commentsOpen: false, commentsClosing: false))
        XCTAssertTrue(PostViewerCaption.showsToggle(truncated: false, captionOpen: true, commentsOpen: false, commentsClosing: false))
        XCTAssertFalse(PostViewerCaption.showsToggle(truncated: true, captionOpen: false, commentsOpen: true, commentsClosing: false))
        XCTAssertFalse(PostViewerCaption.showsToggle(truncated: true, captionOpen: false, commentsOpen: false, commentsClosing: true))
    }
}
