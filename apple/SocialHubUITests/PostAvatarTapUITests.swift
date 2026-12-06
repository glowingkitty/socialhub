// Owner request (6 Dec 2026): in Posts, a post author's picture and name are one tap target of
// their own that opens the person's profile on its Posts tab, never the post; the rest of the
// "Your latest post" row still opens the post. Written, not run (no Apple test runs, owner rule
// 28 Nov 2026). Web counterpart: frontend/tests/flows/posts-avatar.spec.ts.
import XCTest

final class PostAvatarTapUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func reveal(_ app: XCUIApplication, _ target: XCUIElement) {
        for _ in 0..<12 where !(target.exists && target.isHittable) { app.swipeUp() }
    }

    private func expectPostsTab(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let tab = element(app, "profile-tab-Posts")
        waitFor(tab, file: file, line: line)
        XCTAssertTrue(tab.isSelected, "the profile opens on its Posts tab", file: file, line: line)
    }

    func testFeedAvatarOpensTheAuthorsPostsTabEvenAfterAnotherTab() {
        let app = launch(section: "posts")
        let marco = app.buttons["post-author-craft-night"]
        reveal(app, marco)
        waitFor(marco)
        XCTAssertGreaterThanOrEqual(marco.frame.height, 44, "a 44pt hit area")
        // Choose About me on Marco's profile, go back, then tap his picture again.
        marco.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 23, dy: 0)).tap()
        waitFor(element(app, "person-profile"))
        let about = element(app, "profile-tab-About me")
        waitFor(about)
        about.tap()
        XCTAssertTrue(about.isSelected)
        element(app, "breadcrumb").tap()
        reveal(app, marco)
        marco.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 23, dy: 0)).tap()
        waitFor(element(app, "person-profile"))
        expectPostsTab(app)
        snapshot(app, "\(device)-light-post-avatar-profile-posts")
    }

    func testLatestOwnRowPictureOpensYourPostsAndTheRestOpensThePost() {
        var app = launch(section: "posts")
        let picture = app.buttons["latest-own-author"].firstMatch
        waitFor(picture)
        XCTAssertGreaterThanOrEqual(picture.frame.width, 44)
        XCTAssertGreaterThanOrEqual(picture.frame.height, 44)
        XCTAssertEqual(picture.label, "Open your profile")
        picture.tap()
        waitFor(element(app, "own-profile"))
        expectPostsTab(app)
        XCTAssertFalse(element(app, "media-viewer").exists, "the picture never opens the post")
        snapshot(app, "\(device)-light-latest-own-avatar-profile")
        app.terminate()

        app = launch(section: "posts")
        let row = app.buttons["latest-own-row"].firstMatch
        waitFor(row)
        XCTAssertTrue(row.label.hasPrefix("Open your latest post"))
        row.tap()
        XCTAssertFalse(element(app, "own-profile").waitForExistence(timeout: 2), "the text opens the post, not the profile")
    }
}
