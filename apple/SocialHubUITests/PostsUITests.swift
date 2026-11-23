// Posts UI tests: like toggles the count, comments expand and take a new comment, a composed
// post appears in the feed, the map toggle; plus the named screenshots compared with the web
// reference (frontend/scripts/apple-reference.mjs states posts, posts-comments, posts-map).
//
// Web counterparts: frontend/tests (posts flows), frontend/src/lib/pages/PostsPage.tsx
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
import XCTest

final class PostsUITests: SocialHubUITestCase {
    /// The viewer's own post: first in the list ("Your posts" · Berlin).
    let firstPost = "my-community-note"

    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    func testLikeTogglesCount() {
        let app = launch(section: "posts")
        let like = app.buttons["like-\(firstPost)"]
        waitFor(like)
        XCTAssertEqual(like.value as? String, "3 likes")
        like.tap()
        XCTAssertEqual(like.label, "Unlike post")
        XCTAssertEqual(like.value as? String, "4 likes")
        like.tap()
        XCTAssertEqual(like.label, "Like post")
        XCTAssertEqual(like.value as? String, "3 likes")
    }

    func testCommentsExpandAndAcceptAComment() {
        let app = launch(section: "posts")
        let toggle = app.buttons["comments-\(firstPost)"]
        waitFor(toggle)
        toggle.tap()
        waitFor(app.staticTexts["Start the conversation."])
        let input = element(app, "comment-input-\(firstPost)")
        waitFor(input)
        input.tap()
        typeText(into: input, "See you at the workbench")
        app.buttons["comment-send-\(firstPost)"].tap()
        waitFor(app.staticTexts["See you at the workbench"])
        waitFor(app.staticTexts["Comments · 1"])
        XCTAssertEqual(app.buttons["comment-count-\(firstPost)"].label, "3 likes, 1 comments")
        toggle.tap()
        XCTAssertTrue(app.staticTexts["See you at the workbench"].waitForNonExistence(timeout: 3))
    }

    func testComposedPostAppearsInFeed() {
        let app = launch(section: "posts")
        waitFor(app.buttons["add-fab"])
        app.buttons["add-fab"].tap()
        waitFor(element(app, "post-composer"))
        let text = element(app, "post-text-input")
        waitFor(text)
        text.tap()
        typeText(into: text, "Native test post from the workshop")
        app.buttons["share-post"].tap()
        XCTAssertTrue(element(app, "post-composer").waitForNonExistence(timeout: 3))
        waitFor(app.staticTexts["Native test post from the workshop"])
        waitFor(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Just now'")).firstMatch)
    }

    func testMapToggle() {
        let app = launch(section: "posts")
        waitFor(app.buttons["toggle-map"])
        app.buttons["toggle-map"].tap()
        waitFor(element(app, "posts-map"))
        XCTAssertEqual(app.buttons["toggle-map"].label, "Show list")
        app.buttons["toggle-map"].tap()
        waitFor(element(app, "posts-list"))
        XCTAssertTrue(app.buttons["like-\(firstPost)"].waitForExistence(timeout: 5))
    }

    /// Named screenshots in light and dark for the web comparison.
    func testPostsScreenshots() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts")
            waitFor(app.buttons["like-\(firstPost)"])
            Thread.sleep(forTimeInterval: 0.8)
            snapshot(app, "\(device)-\(appearance)-posts")

            app.buttons["comments-\(firstPost)"].tap()
            waitFor(app.staticTexts["Start the conversation."])
            Thread.sleep(forTimeInterval: 0.6)
            snapshot(app, "\(device)-\(appearance)-posts-comments")
            app.buttons["comments-\(firstPost)"].tap()

            app.buttons["toggle-map"].tap()
            waitFor(element(app, "posts-map"))
            // Let the map tiles load and the clusters settle.
            Thread.sleep(forTimeInterval: 3)
            snapshot(app, "\(device)-\(appearance)-posts-map")
            app.terminate()
        }
    }
}
