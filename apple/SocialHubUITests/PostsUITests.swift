// Posts UI tests: like toggles the count, comments expand and take a new comment, a composed
// post opens in the profile, the map toggle; plus the named screenshots compared with the web
// reference (frontend/scripts/apple-reference.mjs states posts, posts-comments, posts-map).
//
// Web counterparts: frontend/tests (posts flows), frontend/src/lib/pages/PostsPage.tsx
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
import XCTest

final class PostsUITests: SocialHubUITestCase {
    /// First discovery card in the close-friends group.
    let firstPost = "craft-night"

    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    func testPostAuthorOpensProfileWithPictureBackgroundAndPosts() {
        let app = launch(section: "posts")
        let author = app.buttons["post-author-drawing"]
        for _ in 0..<12 where !author.isHittable { app.swipeUp() }
        waitFor(author)
        author.tap()
        let name = element(app, "profile-name")
        waitFor(name)
        XCTAssertEqual(name.label, "Lena")
        waitFor(app.buttons["profile-change-pictures"])
        waitFor(app.buttons["profile-change-background"])
        waitFor(element(app, "profile-posts-grid"))
        snapshot(app, "\(device)-light-post-author-profile")
    }

    func testLikeTogglesCount() {
        let app = launch(section: "posts")
        let like = app.buttons["like-\(firstPost)"]
        waitFor(like)
        XCTAssertEqual(like.value as? String, "12 likes")
        like.tap()
        XCTAssertEqual(like.label, "Unlike post")
        XCTAssertEqual(like.value as? String, "13 likes")
        like.tap()
        XCTAssertEqual(like.label, "Like post")
        XCTAssertEqual(like.value as? String, "12 likes")
    }

    func testCommentsExpandAndAcceptAComment() {
        let app = launch(section: "posts")
        let toggle = app.buttons["comments-\(firstPost)"]
        waitFor(toggle)
        XCTAssertEqual(toggle.label, "1 · Lena")
        toggle.tap()
        waitFor(app.staticTexts["Already looking forward to the next one!"])
        let input = element(app, "comment-input-\(firstPost)")
        waitFor(input)
        input.tap()
        typeText(into: input, "See you at the workbench")
        app.buttons["comment-send-\(firstPost)"].tap()
        waitFor(app.staticTexts["See you at the workbench"])
        waitFor(app.staticTexts["Comments · 2"])
        XCTAssertEqual(toggle.label, "2 · Lena and Alex")
        toggle.tap()
        XCTAssertTrue(app.staticTexts["See you at the workbench"].waitForNonExistence(timeout: 3))
    }

    func testGuestCanReadCommentsAndOpenSignup() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts", extra: ["-SHGuestPreview"])
            let toggle = app.buttons["comments-repair-cafe-update"]
            for _ in 0..<12 where !toggle.isHittable { app.swipeUp() }
            waitFor(toggle)
            toggle.tap()
            let signup = app.buttons["Sign up to comment"]
            if !signup.isHittable { app.swipeUp() }
            waitFor(signup)
            waitFor(app.staticTexts["I’ll bring my bike light and its charger this time."])
            XCTAssertFalse(element(app, "comment-input-repair-cafe-update").exists)
            snapshot(app, "\(device)-\(appearance)-guest-comments")
            signup.tap()
            waitFor(app.staticTexts["guest-signup-web-only"])
            app.terminate()
        }
    }

    func testMapToggle() {
        let app = launch(section: "posts")
        waitFor(app.buttons["toggle-map"])
        app.buttons["toggle-map"].tap()
        waitFor(element(app, "posts-map"))
        XCTAssertEqual(app.buttons["toggle-map"].label, "Hide map")
        app.buttons["toggle-map"].tap()
        waitFor(element(app, "posts-list"))
        XCTAssertTrue(app.buttons["like-\(firstPost)"].waitForExistence(timeout: 5))
    }

    func testMediaGridGeometryAndPostDetail() {
        let app = launch(section: "posts")
        waitFor(element(app, "posts-list"))
        XCTAssertEqual(app.buttons["open-filter"].label, "Search and filter")
        XCTAssertEqual(app.buttons["toggle-map"].label, "Show map")
        XCTAssertEqual(app.buttons["toggle-grid"].label, "Show grid")
        app.buttons["toggle-grid"].tap()
        waitFor(element(app, "posts-grid"))

        // Own posts are never in the others' grid (their own row above: LatestOwnPostUITests).
        let tiles = ["craft-night", "drawing", "studio-motion", "quiet-sunday"].map {
            app.buttons["post-tile-\($0)"]
        }
        tiles.forEach { waitFor($0) }
        let rows = Dictionary(grouping: tiles.map(\.frame), by: { $0.minY.rounded() })
        let width = min(app.frame.width - 28, 1280)
        let columns = width >= 768 ? 3 : 2
        let first = tiles[0].frame
        XCTAssertEqual(rows[first.minY.rounded()]?.count, columns)
        XCTAssertEqual(first.width, (width - CGFloat(columns - 1) * 12) / CGFloat(columns), accuracy: 2)
        XCTAssertEqual(first.minX - app.frame.minX, (app.frame.width - width) / 2, accuracy: 2)
        XCTAssertEqual(tiles[columns].frame.minY - first.maxY, 12, accuracy: 1)
        for tile in tiles {
            XCTAssertEqual(tile.frame.width, first.width, accuracy: 1)
            XCTAssertEqual(tile.frame.height, first.width, accuracy: 1)
        }
        for row in rows.values {
            let frames = row.sorted { $0.minX < $1.minX }
            for index in 1..<frames.count {
                XCTAssertEqual(frames[index].minX - frames[index - 1].maxX, 12, accuracy: 1)
            }
        }
        XCTAssertFalse(app.buttons["post-tile-demo-post-balcony-morning"].exists)
        XCTAssertTrue(tiles[2].label.hasPrefix("Open video post:"))
        XCTAssertFalse(app.buttons["post-tile-my-workbench-update"].exists)

        app.buttons["toggle-map"].tap()
        waitFor(element(app, "posts-map"))
        XCTAssertEqual(app.buttons["toggle-map"].label, "Hide map")
        app.buttons["toggle-map"].tap()
        waitFor(element(app, "posts-grid"))

        tiles[0].tap()
        waitFor(element(app, "media-viewer"))
        app.buttons["media-view-post"].tap()
        waitFor(element(app, "post-detail"))
        waitFor(app.buttons["breadcrumb"])
        XCTAssertFalse(element(app, "post-dialog").exists)
        app.buttons["breadcrumb"].tap()
        waitFor(element(app, "posts-grid"))
        app.buttons["toggle-grid"].tap()
        waitFor(element(app, "posts-list"))
    }

    func testGridMapListSwitchesRepeatedly() {
        let app = launch(section: "posts")
        let grid = app.buttons["toggle-grid"]
        let map = app.buttons["toggle-map"]
        waitFor(grid)
        for _ in 0..<3 {
            grid.tap()
            waitFor(element(app, "posts-grid"))
            map.tap()
            waitFor(element(app, "posts-map"))
            XCTAssertEqual(map.label, "Hide map")
            XCTAssertEqual(grid.label, "Show list")
            XCTAssertTrue(map.isSelected)
            grid.tap()
            waitFor(element(app, "posts-list"))
            XCTAssertFalse(map.isSelected)
            map.tap()
            waitFor(element(app, "posts-map"))
            map.tap()
            waitFor(element(app, "posts-list"))
        }
    }

    /// Named screenshots in light and dark for the web comparison.
    func testPostsScreenshots() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts")
            waitFor(app.buttons["like-\(firstPost)"])
            Thread.sleep(forTimeInterval: 0.8)
            snapshot(app, "\(device)-\(appearance)-posts")

            app.buttons["comments-\(firstPost)"].tap()
            waitFor(app.staticTexts["Already looking forward to the next one!"])
            Thread.sleep(forTimeInterval: 0.6)
            snapshot(app, "\(device)-\(appearance)-posts-comments")
            app.buttons["comments-\(firstPost)"].tap()

            app.buttons["toggle-map"].tap()
            waitFor(element(app, "posts-map"))
            // Let the map tiles load and the clusters settle.
            Thread.sleep(forTimeInterval: 3)
            snapshot(app, "\(device)-\(appearance)-posts-map")

            app.buttons["toggle-grid"].tap()
            waitFor(element(app, "posts-grid"))
            let tile = app.buttons["post-tile-demo-post-folded-light"]
            waitFor(app.buttons["post-tile-craft-night"])
            snapshot(app, "\(device)-\(appearance)-posts-grid")
            app.buttons["toggle-map"].tap()
            waitFor(element(app, "posts-map"))
            Thread.sleep(forTimeInterval: 3)
            snapshot(app, "\(device)-\(appearance)-posts-map-reopened")
            app.buttons["toggle-map"].tap()
            for _ in 0..<5 where !tile.isHittable { app.swipeUp() }
            waitFor(tile)
            tile.tap()
            waitFor(element(app, "media-viewer"))
            app.buttons["media-view-post"].tap()
            waitFor(element(app, "post-detail"))
            snapshot(app, "\(device)-\(appearance)-post-grid-detail")
            app.terminate()
        }
    }
}
