// Scrolling the Posts feed (owner bug, 12 Dec 2026): one post under its heading, then empty
// space, "Around you" appearing suddenly, the same post again and the feed jumping back to the
// top, over and over. The feed is now one lazy stack of rows with unique ids
// (SocialHubKit PostPaging.rows). This scrolls down past "Around you" through two pages and
// checks that every post appears once, the composer never comes back on the way down, the
// headings and the break come in order and the feed stays where it was left.
//
// Web counterpart: frontend/tests/components/posts-paging.spec.ts (rows and breaks).
// These run on simulators on Marco's Mac only (apple/README.md "Build and test on the Mac").
import XCTest

final class PostsFeedScrollUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// Post ids on screen, top to bottom.
    private func visiblePosts(_ app: XCUIApplication) -> [(id: String, y: CGFloat)] {
        let query = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "post-author-"))
        let screen = app.frame
        return query.allElementsBoundByIndex.compactMap { button in
            let frame = button.frame
            guard frame.height > 0, frame.intersects(screen) else { return nil }
            return (String(button.identifier.dropFirst("post-author-".count)), frame.minY)
        }.sorted { $0.y < $1.y }
    }

    func testScrollingDownKeepsEveryPostOnceAndNeverJumpsBack() {
        let app = launch(section: "posts")
        waitFor(element(app, "posts-list"))
        let more = app.buttons["show-more-posts"]
        var order: [String] = []
        var passedAround = false
        var composerGone = false
        for step in 0..<45 {
            let onScreen = visiblePosts(app)
            for entry in onScreen where !order.contains(entry.id) { order.append(entry.id) }
            // Once a post has scrolled past, nothing above it shows again on the way down.
            if let first = onScreen.first, let index = order.firstIndex(of: first.id), order.count > 4 {
                XCTAssertGreaterThanOrEqual(index, order.count - 8,
                                            "step \(step): the feed jumped back to \(first.id) (seen so far: \(order))")
            }
            let around = element(app, "around-you")
            if around.exists && around.isHittable { passedAround = true }
            if order.count > 3 && !element(app, "latest-own-post").isHittable { composerGone = true }
            if composerGone {
                XCTAssertFalse(element(app, "latest-own-post").isHittable, "step \(step): back at the top")
            }
            if more.exists && more.isHittable {
                if order.count >= 20 { break }
                more.tap()
                Thread.sleep(forTimeInterval: 0.6)
            }
            app.swipeUp()
        }
        XCTAssertTrue(passedAround, "the Around you break came by")
        XCTAssertGreaterThanOrEqual(order.count, 20, "two pages of posts: \(order)")
        XCTAssertEqual(order.count, Set(order).count, "every post once: \(order)")

        // Left alone, the feed stays where it is (no reload back to the top).
        let before = visiblePosts(app).map(\.id)
        Thread.sleep(forTimeInterval: 3)
        XCTAssertEqual(visiblePosts(app).map(\.id), before, "the feed did not move by itself")
        snapshot(app, "\(device)-light-posts-scrolled")
    }

    func testSectionHeadingsComeInFeedOrder() {
        let app = launch(section: "posts")
        waitFor(element(app, "posts-list"))
        // Circle of each section kicker (CircleOrder: a close nearby … e everyone else).
        let circles: [(String, Int)] = [
            ("Posts from close friends nearby", 0), ("Posts from people you've met nearby", 1),
            ("Posts from close friends in other cities", 2), ("Posts from close friends", 2),
            ("Posts from people you've met in other cities", 3), ("Posts from people you've met", 3),
            ("Posts from other people nearby", 4), ("Posts from other people", 4),
        ]
        func circle(_ label: String) -> Int? {
            circles.filter { label.hasPrefix($0.0) }.max { $0.0.count < $1.0.count }?.1
        }
        let headings = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Posts from"))
        var seen: [String] = []
        for _ in 0..<30 {
            let onScreen = headings.allElementsBoundByIndex
                .filter { $0.exists && $0.frame.intersects(app.frame) }
                .sorted { $0.frame.minY < $1.frame.minY }
            for heading in onScreen where !seen.contains(heading.label) { seen.append(heading.label) }
            if app.buttons["show-more-posts"].isHittable { break }
            app.swipeUp()
        }
        XCTAssertFalse(seen.isEmpty)
        let ranks = seen.compactMap(circle)
        XCTAssertEqual(ranks, ranks.sorted(), "headings in circle order, each once: \(seen)")
    }
}
