// The Posts page, comments and the full-screen viewer in the refined design (`-SHLook refined`).
//
// Web counterparts: frontend/tests/components/refined-posts.spec.ts, frontend/tests/real/refined-posts.spec.ts
import XCTest

final class RefinedPostsUITests: SocialHubUITestCase {
    private let photo = "craft-night"

    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func open() -> XCUIApplication {
        let app = launch(section: "posts", extra: ["-SHLook", "refined"])
        waitFor(element(app, "post-composer"))
        return app
    }

    private func scroll(_ app: XCUIApplication, to target: XCUIElement) {
        for _ in 0..<16 where !target.isHittable {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.34)))
        }
        waitFor(target)
        XCTAssertTrue(target.isHittable)
    }

    func testFeedShowsTheCards() {
        let app = open()
        snapshot(app, "\(device)-light-refined-posts-top")
        let like = app.buttons["like-\(photo)"]
        scroll(app, to: like)
        XCTAssertGreaterThanOrEqual(like.frame.height, 44)
        XCTAssertGreaterThanOrEqual(app.buttons["comments-\(photo)"].frame.height, 44)
        snapshot(app, "\(device)-light-refined-posts-card")
    }

    /// The whole text, round buttons, and "Post details" in the menu.
    func testViewerHasDetailsInItsMenu() {
        let app = open()
        let media = app.buttons["post-media-\(photo)"]
        scroll(app, to: media)
        media.tap()
        waitFor(app.buttons["close-media"])
        waitFor(element(app, "media-caption"))
        XCTAssertFalse(app.buttons["media-caption-toggle"].exists)
        XCTAssertGreaterThanOrEqual(app.buttons["media-like"].frame.width, 44)
        snapshot(app, "\(device)-light-refined-viewer")
        app.buttons["post-options-\(photo)"].firstMatch.tap()
        waitFor(app.buttons["post-menu-details"])
        snapshot(app, "\(device)-light-refined-viewer-menu")
    }

    /// The comments lie below or beside the picture, which stays visible.
    func testViewerCommentsLeaveThePictureVisible() {
        let app = open()
        let media = app.buttons["post-media-\(photo)"]
        scroll(app, to: media)
        media.tap()
        waitFor(app.buttons["media-comments"])
        app.buttons["media-comments"].tap()
        let heading = element(app, "comments-heading-\(photo)")
        waitFor(heading)
        let picture = element(app, "media-stage").frame
        XCTAssertGreaterThan(picture.height, 100)
        XCTAssertFalse(picture.intersects(heading.frame))
        XCTAssertTrue(app.buttons["close-media"].isHittable)
        snapshot(app, "\(device)-light-refined-viewer-comments")
    }
}
