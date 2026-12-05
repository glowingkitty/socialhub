// "Hide AI-generated media" (owner request, 29 Nov 2026): one switch in the Posts filter, for the
// feed and every profile's Posts tab, in list, grid and map; a count of hidden posts with a way
// back; the pinned latest own post collapsed instead of hidden; remembered on the device; an
// own-post link always shows its post. The demo's AI-labelled post is Lena's `studio-motion`.
//
// Web counterparts: frontend/tests/flows/posts-ai-filter.spec.ts,
// frontend/tests/components/posts-ai-filter.spec.ts (PostsOverview preview `aiFilterPinned`).
import XCTest

final class AiMediaFilterUITests: SocialHubUITestCase {
    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func reveal(_ app: XCUIApplication, _ target: XCUIElement) {
        for _ in 0..<12 where !(target.exists && target.isHittable) { app.swipeUp() }
    }

    private func setFilter(_ app: XCUIApplication, on: Bool) {
        app.buttons.matching(identifier: "open-filter").firstMatch.tap()
        let toggle = element(app, "hide-ai-media")
        waitFor(toggle)
        XCTAssertEqual(toggle.label, "Hide AI-generated media")
        if toggle.isSelected != on { toggle.tap() }
        XCTAssertEqual(toggle.isSelected, on)
        app.buttons["show-results"].tap()
    }

    func testTheFeedHidesAiLabelledPostsSaysHowManyAndShowsThemAgain() {
        let app = launch(section: "posts")
        let studio = element(app, "post-studio-motion")
        reveal(app, studio)
        waitFor(studio)
        app.swipeDown(); app.swipeDown(); app.swipeDown()
        setFilter(app, on: true)
        XCTAssertTrue(studio.waitForNonExistence(timeout: 3))
        let note = element(app, "ai-hidden-note")
        waitFor(note)
        XCTAssertEqual(note.label, "1 post with AI media hidden")
        XCTAssertTrue(app.buttons.matching(identifier: "open-filter").firstMatch.isSelected, "the filter button shows its active state")
        // Met and close-friends posts carry no AI check: nothing is guessed or hidden.
        XCTAssertTrue(element(app, "post-craft-night").exists)
        // The grid follows the same filter.
        app.buttons["toggle-grid"].tap()
        XCTAssertFalse(element(app, "post-tile-studio-motion").exists)
        XCTAssertTrue(element(app, "ai-hidden-note").exists)
        app.buttons["toggle-grid"].tap()
        // "Show them" turns the filter off again.
        element(app, "ai-hidden-show").tap()
        XCTAssertTrue(note.waitForNonExistence(timeout: 3))
        reveal(app, studio)
        XCTAssertTrue(studio.exists)
    }

    func testTheChoiceIsRememberedAndCombinesWithSearch() {
        let app = launch(section: "posts", extra: ["-SHHideAiMedia"])
        let note = element(app, "ai-hidden-note")
        waitFor(note)
        app.buttons.matching(identifier: "open-filter").firstMatch.tap()
        XCTAssertTrue(element(app, "hide-ai-media").isSelected)
        let search = app.textFields["search-posts"]
        waitFor(search)
        typeText(into: search, "colour")
        app.buttons["show-results"].tap()
        XCTAssertFalse(element(app, "post-studio-motion").exists)
        XCTAssertEqual(element(app, "ai-hidden-note").label, "1 post with AI media hidden")
    }

    func testResetFiltersTurnsItOff() {
        let app = launch(section: "posts", extra: ["-SHHideAiMedia"])
        waitFor(element(app, "ai-hidden-note"))
        app.buttons.matching(identifier: "open-filter").firstMatch.tap()
        app.buttons["reset-filters"].tap()
        XCTAssertFalse(element(app, "hide-ai-media").isSelected)
        app.buttons["show-results"].tap()
        XCTAssertFalse(element(app, "ai-hidden-note").exists)
    }

    func testAProfilesPostsTabFollowsTheSameFilter() {
        let app = launch(extra: ["-SHOpenPerson", "lena"])
        waitFor(element(app, "person-profile"))
        let studio = element(app, "post-tile-studio-motion")
        reveal(app, studio)
        XCTAssertTrue(studio.exists)
        setFilter(app, on: true)
        XCTAssertTrue(studio.waitForNonExistence(timeout: 3))
        let note = element(app, "ai-hidden-note")
        reveal(app, note)
        XCTAssertEqual(note.label, "1 post with AI media hidden")
        XCTAssertTrue(app.buttons.matching(identifier: "open-filter").firstMatch.isSelected)
    }

    func testTheLatestOwnPostWithAiMediaIsCollapsedNotHidden() {
        continueAfterFailure = false
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts", extra: ["-SHPostsPreview", "aiFilterPinned"])
            let collapsed = element(app, "pinned-collapsed")
            waitFor(collapsed)
            XCTAssertTrue(collapsed.staticTexts["Hidden by your filter: this post has AI media."].exists)
            XCTAssertTrue(collapsed.descendants(matching: .any).matching(identifier: "media-ai-label").firstMatch.exists)
            XCTAssertEqual(element(app, "ai-hidden-note").label, "3 posts with AI media hidden")
            snapshot(app, "\(device)-\(appearance)-posts-ai-filter-pinned")
            element(app, "pinned-show-post").tap()
            // "Show post" brings back the compact row (LatestOwnPost.swift).
            waitFor(app.buttons["latest-own-row"])
            XCTAssertFalse(collapsed.exists)
            app.terminate()
        }
    }

    func testAnOwnPostLinkAlwaysShowsItsPost() {
        let app = launch(extra: ["-SHPostsPreview", "aiFilterPinned", "-SHOpenURL", "socialhub://profile/own/posts/my-workbench-update"])
        let card = element(app, "post-my-workbench-update")
        waitFor(card)
        XCTAssertTrue(card.isHittable)
        XCTAssertFalse(element(app, "ai-hidden-note").exists)
    }
}
