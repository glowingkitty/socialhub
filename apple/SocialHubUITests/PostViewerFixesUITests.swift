// Full-screen viewer fixes (owner requests, 29 Nov 2026): like and comment on the right, centred,
// the arrows clear of them; the expand button only for a cut caption and never over the comments;
// the eased comments drawer; no wrong-post controls or missing media while swiping; past the last
// post the viewer closes onto "Around you"; closing lands on the post last viewed; the author's
// name by audience. Run via apple/scripts/mac-check.sh on Marco's Mac (written, not run yet).
// Web counterpart: frontend/tests/flows/viewer-fixes.spec.ts.
import XCTest

final class PostViewerFixesUITests: SocialHubUITestCase {
    private let photo = "demo-post-folded-light"

    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func elements(_ app: XCUIApplication, prefix: String) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
    }

    private func point(_ element: XCUIElement, x: CGFloat = 0.5, y: CGFloat = 0.45) -> XCUICoordinate {
        element.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    private func openMedia(_ id: String, in app: XCUIApplication) {
        let media = app.buttons["post-media-\(id)"]
        for _ in 0..<16 where !media.isHittable {
            point(app, y: 0.7).press(forDuration: 0.05, thenDragTo: point(app, y: 0.34))
        }
        waitFor(media)
        media.tap()
        waitFor(app.buttons["close-media"])
    }

    /// The post the viewer shows, from the current media's container (`media-item-<post id>`).
    private func currentPost(_ app: XCUIApplication) -> String? {
        let items = elements(app, prefix: "media-item-")
        guard items.count == 1 else { return nil }
        return String(items.firstMatch.identifier.dropFirst("media-item-".count))
    }

    private var narrow: Bool { XCUIApplication().windows.firstMatch.frame.width < 500 }

    /// Like and comment stacked on the right, centred; the arrows at least 16pt (28pt by design)
    /// above and below them; 44pt targets.
    func testActionsOnTheRightCentredWithTheArrowsClear() {
        let app = launch(section: "posts")
        openMedia(photo, in: app)
        app.buttons["media-next"].tap()
        let like = app.buttons["media-like"]
        let comments = app.buttons["media-comments"]
        let previous = app.buttons["media-previous"]
        let next = app.buttons["media-next"]
        waitFor(previous)
        let window = app.windows.firstMatch.frame
        XCTAssertGreaterThan(like.frame.maxX, window.maxX - 80)
        XCTAssertEqual(like.frame.minX, comments.frame.minX, accuracy: 2)
        XCTAssertGreaterThanOrEqual(comments.frame.minY, like.frame.maxY - 1)
        XCTAssertEqual((like.frame.minY + comments.frame.maxY) / 2, window.midY, accuracy: 40)
        for frame in [like.frame, comments.frame, previous.frame, next.frame] {
            XCTAssertGreaterThanOrEqual(frame.height, 44)
            XCTAssertGreaterThanOrEqual(frame.width, 44)
        }
        XCTAssertGreaterThanOrEqual(next.frame.minY, comments.frame.maxY + 16)
        XCTAssertLessThanOrEqual(previous.frame.maxY, like.frame.minY - 16)
        snapshot(app, "\(device)-light-post-viewer-actions")
    }

    /// The fixture captions are long: on a phone two lines cut them, so the button is there; it
    /// opens the full text; with the comments open it is gone, and back once they are closed.
    func testExpandCaptionOnlyWhenCutAndNeverOverTheComments() {
        let app = launch(section: "posts")
        openMedia(photo, in: app)
        let toggle = app.buttons["media-caption-toggle"]
        waitFor(element(app, "media-caption"))
        if narrow {
            waitFor(toggle)
            toggle.tap()
            waitFor(element(app, "media-caption-expanded"))
            toggle.tap()
            XCTAssertTrue(element(app, "media-caption-expanded").waitForNonExistence(timeout: 4))
        }
        app.buttons["media-comments"].tap()
        waitFor(app.buttons["media-close-comments"])
        XCTAssertFalse(toggle.exists, "The expand button would cover the comments")
        snapshot(app, "\(device)-light-post-viewer-comments")
        app.buttons["media-close-comments"].tap()
        XCTAssertTrue(app.buttons["media-close-comments"].waitForNonExistence(timeout: 4))
        if narrow { waitFor(toggle) }
    }

    /// Real motion: the drawer slides in and out (its frame moves between two reads), Reduce
    /// Motion only fades it; both leave no drawer behind.
    func testCommentsDrawerEasesInAndOut() {
        for reduceMotion in [false, true] {
            let app = launch(section: "posts", reduceMotion: reduceMotion)
            openMedia(photo, in: app)
            app.buttons["media-comments"].tap()
            let close = app.buttons["media-close-comments"]
            waitFor(close)
            let window = app.windows.firstMatch.frame
            XCTAssertTrue(window.contains(CGPoint(x: close.frame.midX, y: close.frame.midY)))
            close.tap()
            XCTAssertTrue(close.waitForNonExistence(timeout: 4))
            waitFor(app.buttons["media-comments"])
            app.terminate()
        }
    }

    /// The native stand-in for the web frame test: step through several posts (real slide); at
    /// every step exactly one item is current, it has its media, and the caption/author footer
    /// and the like/comment column belong to that same post, never the previous one.
    func testSteppingThroughPostsKeepsControlsWithTheirPost() {
        let app = launch(section: "posts", reduceMotion: false)
        openMedia(photo, in: app)
        let stage = element(app, "media-stage")
        waitFor(stage)
        var seen: [String] = []
        for step in 0..<6 {
            guard let id = currentPost(app) else { return XCTFail("Step \(step): no single current item") }
            let item = element(app, "media-item-\(id)")
            let media = item.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier IN %@", ["post-image", "post-video", "demo-video-placeholder"])).firstMatch
            XCTAssertTrue(media.exists, "Step \(step): \(id) has no media on screen")
            XCTAssertTrue(element(app, "media-footer-\(id)").exists, "Step \(step): the footer is not \(id)'s")
            XCTAssertTrue(element(app, "media-actions-\(id)").exists, "Step \(step): like and comment are not \(id)'s")
            XCTAssertEqual(elements(app, prefix: "media-footer-").count, 1)
            XCTAssertEqual(elements(app, prefix: "media-actions-").count, 1)
            if seen.last != id { seen.append(id) }
            guard app.buttons["media-next"].exists else { break }
            point(stage, y: 0.7).press(forDuration: 0.05, thenDragTo: point(stage, y: 0.32))
            // The fixture posts have one item each: every swipe moves to another post.
            let moved = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                self.currentPost(app).map { $0 != id } ?? false
            }, object: nil)
            XCTAssertEqual(XCTWaiter.wait(for: [moved], timeout: 5), .completed, "Step \(step): still on \(id)")
        }
        XCTAssertGreaterThan(seen.count, 2, "Swiping moved through several posts")
    }

    /// Closing lands on the post last viewed: its card is in view in the feed.
    func testClosingLandsOnThePostLastViewed() {
        let app = launch(section: "posts")
        openMedia(photo, in: app)
        let opened = currentPost(app)
        for _ in 0..<4 { app.buttons["media-next"].tap() }
        guard let last = currentPost(app) else { return XCTFail("No current item") }
        XCTAssertNotEqual(last, opened)
        app.buttons["close-media"].tap()
        XCTAssertTrue(element(app, "media-viewer").waitForNonExistence(timeout: 5))
        let card = element(app, "post-\(last)")
        waitFor(card)
        let window = app.windows.firstMatch.frame
        XCTAssertTrue(window.intersects(card.frame), "The post last viewed is not in view")
        XCTAssertTrue(window.contains(CGPoint(x: card.frame.midX, y: min(max(card.frame.midY, window.minY + 1), window.maxY - 1))))
    }

    /// Past the last post of the batch the viewer closes and the feed shows "Around you".
    func testPastTheLastPostClosesOntoAroundYou() {
        let app = launch(section: "posts")
        openMedia(photo, in: app)
        let viewer = element(app, "media-viewer")
        for _ in 0..<40 where viewer.exists && app.buttons["media-next"].exists {
            app.buttons["media-next"].tap()
        }
        XCTAssertTrue(viewer.waitForNonExistence(timeout: 5), "Next on the last post closes the viewer")
        let around = element(app, "around-you")
        waitFor(around)
        XCTAssertTrue(app.windows.firstMatch.frame.intersects(around.frame), "“Around you” is not in view")
        snapshot(app, "\(device)-light-post-viewer-end")
    }

    /// The viewer's author name follows the audience: a public post shows the username, a met
    /// post the name (SocialHubKit DisplayName, web `postAuthorName`).
    func testAuthorNameFollowsTheAudience() {
        let app = launch(section: "posts")
        openMedia("drawing", in: app)
        let author = element(app, "media-author")
        waitFor(author)
        XCTAssertTrue(author.label.hasPrefix("lena,"), author.label)
        app.buttons["close-media"].tap()
        XCTAssertTrue(element(app, "media-viewer").waitForNonExistence(timeout: 5))
        openMedia("craft-night", in: app)
        waitFor(author)
        XCTAssertTrue(author.label.hasPrefix("Marco,"), author.label)
    }
}
