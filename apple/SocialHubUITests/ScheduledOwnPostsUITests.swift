// "Your scheduled post" (owner, 23 Dec 2026), matching web tests/flows/scheduled-own-posts.spec.ts:
// the next scheduled post shows on Posts, opens as the post with Edit, Change time, Post now and
// Delete, and Delete removes the section.
import XCTest

final class ScheduledOwnPostsUITests: SocialHubUITestCase {
    func testTheNextScheduledPostShowsAndCanBeDeleted() {
        let app = launch(section: "posts")
        let input = app.descendants(matching: .any)["post-text-input"].firstMatch
        waitFor(input)
        input.tap()
        typeText(into: input, "First market morning")
        let post = app.buttons["share-post"]
        waitFor(post)
        post.press(forDuration: 0.65)
        waitFor(app.buttons["schedule-save"])
        app.buttons["schedule-save"].tap()
        // The composer may show its list after scheduling; close it if so.
        let close = app.buttons["schedule-close"]
        if close.waitForExistence(timeout: 3) { close.tap() }

        let row = app.buttons["scheduled-own-row"].firstMatch
        waitFor(row)
        XCTAssertTrue(row.label.contains("First market morning"), row.label)
        row.tap()
        waitFor(app.buttons["scheduled-detail-post-now"])
        XCTAssertTrue(app.buttons["scheduled-detail-edit"].exists)
        XCTAssertTrue(app.buttons["scheduled-detail-time"].exists)
        app.buttons["scheduled-detail-delete"].tap()
        app.buttons["scheduled-detail-delete-confirm"].tap()
        XCTAssertTrue(app.buttons["scheduled-own-row"].waitForNonExistence(timeout: 6))
    }
}
