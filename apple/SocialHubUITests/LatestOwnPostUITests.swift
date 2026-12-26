// "Your latest post" above the Posts feed (owner decision, 5 Dec 2026): the heading in the city
// heading style, a compact row in the list (avatar, two lines of text, "time · place", a
// thumbnail only for media) that opens the post in place, and one row of own media tiles above
// the grid. No "Lena commented on your post" link and no "Show my older posts".
// Screenshots: <device>-<appearance>-posts-latest-row, -posts-latest-row-media,
// -posts-latest-open, -posts-latest-grid.
//
// Web counterparts: frontend/src/lib/components/LatestOwnPost.tsx, PostsOverview.tsx (`ownOpen`).
// App: apple/SocialHub/Sources/Features/Posts/LatestOwnPost.swift, SocialHubKit LatestOwnPosts.
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
import XCTest

extension SocialHubUITestCase {
    private func latestElement(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    /// The compact latest-own-post row in the Posts list whose label contains `text`.
    func latestRow(_ app: XCUIApplication, containing text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == 'latest-own-row' AND label CONTAINS %@", text)).firstMatch
    }

    /// Tap the latest own post row: a media post opens the viewer, a text-only post the post dialog.
    func openLatestOwnPost(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let row = app.buttons["latest-own-row"].firstMatch
        waitFor(row, file: file, line: line)
        row.tap()
        let dialog = latestElement(app, "post-dialog")
        let viewer = latestElement(app, "media-viewer")
        let opened = NSPredicate { _, _ in dialog.exists || viewer.exists }
        let expectation = XCTNSPredicateExpectation(predicate: opened, object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: 10), .completed,
                       "The latest own post did not open", file: file, line: line)
    }

    /// The grid's own row: one tile per column (PostsUITests' column rule), all on one line, and
    /// none of them again in the others' grid.
    func assertOwnGridRow(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let grid = latestElement(app, "latest-own-grid")
        waitFor(grid, file: file, line: line)
        let tiles = grid.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'post-tile-'")).allElementsBoundByIndex
        let width = min(app.frame.width - 28, 1280)
        let columns = width >= 768 ? 3 : 2
        XCTAssertEqual(tiles.count, columns, "Own grid row tiles", file: file, line: line)
        guard let first = tiles.first else { return }
        for tile in tiles {
            XCTAssertEqual(tile.frame.minY, first.frame.minY, accuracy: 1, "\(tile.identifier) off the row", file: file, line: line)
            XCTAssertEqual(app.buttons.matching(identifier: tile.identifier).count, 1,
                           "\(tile.identifier) appears again in the others' grid", file: file, line: line)
        }
    }
}

final class LatestOwnPostUITests: SocialHubUITestCase {
    /// The fixture's latest own post is text-only (my-workbench-update).
    private let fixtureText = "labelled the spare tools"
    private let avatar: CGFloat = 47

    /// A simulator that has just started stalls for up to a minute in its first five or six minutes, in any app version
    /// (26 Dec 2026: 16 of 17 such stalls, on dev too), and a short round runs in just those minutes. So the app is
    /// opened until it answers quickly twice in a row, for six minutes at most. An app that is slow itself stays slow
    /// and then fails the tests below; their limits are unchanged.
    override class func setUp() {
        super.setUp()
        let end = Date().addingTimeInterval(360)
        var quick = 0
        while quick < 2, Date() < end {
            let app = XCUIApplication()
            app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHSection", "posts"]
            let start = Date()
            app.launch()
            let more = app.buttons["post-more"].firstMatch
            if more.waitForExistence(timeout: 60) { more.tap() }
            let opened = app.descendants(matching: .any).matching(identifier: "composer-action-options").firstMatch
                .waitForExistence(timeout: 60)
            quick = opened && Date().timeIntervalSince(start) < 25 ? quick + 1 : 0
            app.terminate()
        }
    }

    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ root: XCUIElement, _ identifier: String) -> XCUIElement {
        root.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    func testTextRowHeadingAndOpenInPlace() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts")
            let row = latestRow(app, containing: fixtureText)
            waitFor(row)
            let heading = element(app, "latest-own-heading")
            waitFor(heading)
            XCTAssertTrue(element(app, "latest-own-post").exists)
            XCTAssertFalse(element(app, "post-comment-notice").exists)
            XCTAssertFalse(app.buttons["older-own-posts"].exists)
            XCTAssertFalse(element(app, "post-my-workbench-update").exists)

            // The heading in the city heading's style: the same title line, and the same left edge.
            // City headings carry a kicker line above (13 pt Lexend, 2 pt spacing; GroupHeadingView).
            let city = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label BEGINSWITH 'Posts from' AND identifier == ''")).firstMatch
            waitFor(city)
            XCTAssertEqual(heading.frame.height, city.frame.height - (13 * 1.25 + 2), accuracy: 5)
            XCTAssertEqual(heading.frame.minX, city.frame.minX, accuracy: 1)
            XCTAssertLessThan(heading.frame.maxY, row.frame.minY)

            // Only slightly taller than the avatar; the text is cut to two lines (inside that bound).
            XCTAssertLessThanOrEqual(row.frame.height, avatar + 16)
            XCTAssertGreaterThanOrEqual(row.frame.height, avatar)
            XCTAssertFalse(element(row, "latest-own-thumb").exists)
            XCTAssertFalse(element(app, "latest-own-thumb").exists)
            XCTAssertTrue(row.label.hasPrefix("Open your latest post: "), row.label)
            XCTAssertTrue((row.value as? String)?.contains(" · ") == true, "\(String(describing: row.value))")
            snapshot(app, "\(device)-\(appearance)-posts-latest-row")

            // The text sheet still has its comments and can advance into the feed.
            openLatestOwnPost(app)
            let dialog = element(app, "post-dialog")
            waitFor(dialog)
            snapshot(app, "\(device)-\(appearance)-posts-latest-open")
            dialog.buttons["latest-next"].tap()
            let viewer = element(app, "media-viewer")
            waitFor(viewer)
            snapshot(app, "\(device)-\(appearance)-posts-latest-next")
            viewer.buttons["close-media"].tap()
            XCTAssertTrue(viewer.waitForNonExistence(timeout: 5))
            app.terminate()
        }
    }

    func testGridShowsOneRowOfOwnMediaAndNoOwnTilesBelow() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts")
            waitFor(app.buttons["toggle-grid"])
            app.buttons["toggle-grid"].tap()
            waitFor(element(app, "posts-grid"))
            let grid = element(app, "latest-own-grid")
            waitFor(grid)
            XCTAssertFalse(element(app, "latest-own-row").exists)
            XCTAssertTrue(element(grid, "latest-own-heading").exists)
            // The text-only latest post is not a tile anywhere; no "Your latest post" pill on tiles.
            XCTAssertFalse(app.buttons["post-tile-my-workbench-update"].exists)
            XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Your latest post'")).firstMatch.exists)
            assertOwnGridRow(app)
            // The others' grid starts below the own row.
            let own = grid.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'post-tile-'")).firstMatch
            let others = app.buttons["post-tile-craft-night"]
            waitFor(others)
            XCTAssertGreaterThan(others.frame.minY, own.frame.maxY)
            snapshot(app, "\(device)-\(appearance)-posts-latest-grid")
            app.terminate()
        }
    }

    func testMediaRowShowsThumbnailAndOpensViewer() { mediaRowShowsThumbnailAndOpensViewer("light") }

    /// Its own test: closing and opening the app again can take a minute on the test machines, and both looks
    /// together then ran out of the three minutes a test has (26 Dec 2026).
    func testMediaRowShowsThumbnailAndOpensViewerInDark() { mediaRowShowsThumbnailAndOpensViewer("dark") }

    private func mediaRowShowsThumbnailAndOpensViewer(_ appearance: String) {
        let caption = "A colour study for the latest row."
        let app = launch(appearance: appearance, section: "posts",
                         extra: ["-SHPostPersistence", UUID().uuidString, "-SHTestPostPhoto"])
        app.selectComposerAttachment("Photo Library", in: "post-more", button: "post-add-media")
        waitFor(element(app, "post-media-preview"))
        let field = element(app, "post-text-input")
        waitFor(field)
        typeText(into: field, caption)
        app.buttons["share-post"].firstMatch.tap()

        let row = latestRow(app, containing: caption)
        waitFor(row)
        XCTAssertFalse(latestRow(app, containing: fixtureText).exists)
        waitFor(element(row, "latest-own-thumb"))
        XCTAssertLessThanOrEqual(row.frame.height, avatar + 16)
        snapshot(app, "\(device)-\(appearance)-posts-latest-row-media")

        let before = row.frame
        openLatestOwnPost(app)
        let viewer = element(app, "media-viewer")
        waitFor(viewer)
        XCTAssertFalse(element(app, "post-dialog").exists)
        waitFor(app.buttons["media-like"])
        waitFor(viewer.staticTexts[caption].firstMatch)
        app.buttons["close-media"].tap()
        XCTAssertTrue(viewer.waitForNonExistence(timeout: 5))
        XCTAssertTrue(row.isHittable)
        XCTAssertEqual(row.frame.minY, before.minY, accuracy: 1)
        app.terminate()
    }
}
