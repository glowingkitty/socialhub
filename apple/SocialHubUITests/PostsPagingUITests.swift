// No infinite scroll and AI labels: the Posts feed and grid show 10 posts, then "Around you"
// (people, events and spaces nearby, each row linking into its section) and "Show more posts",
// which reveals the next 10; media labelled AI generated show the "AI generated" badge (icon-only
// on grid tiles), the disclosure line under the card and, in the viewer, the label on the
// labelled items only. AI states use the web preview posts (`-SHPostsPreview ai`). Named
// screenshots match the web reference states in frontend/scripts/apple-reference.mjs
// (posts-paged, posts-paged-grid, around-you, post-card-ai-photos, post-card-ai-video,
// post-grid-ai, post-viewer-ai).
//
// Web counterparts: frontend/tests/components/posts-paging.spec.ts, post-ai-label.spec.ts,
// frontend/tests/flows/posts-paging.spec.ts
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
import XCTest

final class PostsPagingUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func reveal(_ app: XCUIApplication, _ target: XCUIElement, swipes: Int = 40) {
        for _ in 0..<swipes where !(target.exists && target.isHittable) { app.swipeUp() }
    }

    private func tiles(_ app: XCUIApplication) -> XCUIElementQuery {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "post-tile-"))
    }

    /// Scrolls until `target` is on screen and returns the ids of every element with the prefix
    /// seen on the way (lazy stacks only keep the ones near the viewport).
    private func collect(_ app: XCUIApplication, prefix: String, until target: XCUIElement, swipes: Int = 40) -> Set<String> {
        var seen: Set<String> = []
        let query = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix))
        for _ in 0..<swipes {
            seen.formUnion(query.allElementsBoundByIndex.map(\.identifier))
            if target.exists && target.isHittable { break }
            app.swipeUp()
        }
        return seen
    }

    // MARK: Paging

    func testFeedShowsTenPostsThenAroundYouAndShowMore() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts")
            waitFor(element(app, "posts-list"))
            let more = app.buttons["show-more-posts"]
            let cards = collect(app, prefix: "post-author-", until: more)
            XCTAssertTrue(more.isHittable, "the first page ends with Show more posts")
            // 10 posts plus the pinned latest own post above them.
            XCTAssertEqual(cards.count, 11, cards.sorted().joined(separator: ", "))
            XCTAssertEqual(more.label, "Show more posts")
            let around = element(app, "around-you")
            XCTAssertTrue(around.exists)
            XCTAssertEqual(around.label, "Around you")
            XCTAssertLessThanOrEqual(around.frame.maxY, more.frame.minY + 1, "the break comes before the button")
            for heading in ["Around you", "People nearby", "Events nearby", "Communities nearby"] {
                XCTAssertTrue(around.staticTexts[heading].exists, heading)
            }
            for (key, label) in [("people", "See people"), ("events", "See events"), ("spaces", "See communities")] {
                XCTAssertEqual(around.buttons["around-see-\(key)"].label, label)
            }
            let people = around.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "person-"))
            XCTAssertGreaterThan(people.count, 0)
            XCTAssertLessThanOrEqual(people.count, 4)
            XCTAssertLessThanOrEqual(around.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "around-event-")).count, 2)
            XCTAssertLessThanOrEqual(around.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "around-space-")).count, 2)
            // The break above the button (bare web preview: AroundYou alone).
            snapshot(app, "\(device)-\(appearance)-around-you")
            snapshot(app, "\(device)-\(appearance)-posts-paged")

            // The next 10 render only after the tap; the feed ends again with a break and the button.
            let before = more.frame.minY
            more.tap()
            XCTAssertTrue(more.waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 0.5)
            XCTAssertFalse(more.isHittable && abs(more.frame.minY - before) < 1, "new posts appear above the button")
            reveal(app, more)
            XCTAssertTrue(more.isHittable, "more posts follow (the fixture feed has more than 20)")
            app.terminate()
        }
    }

    func testAroundYouLinksIntoTheSections() {
        let app = launch(section: "posts")
        let more = app.buttons["show-more-posts"]
        reveal(app, more)
        let see = app.buttons["around-see-people"]
        waitFor(see)
        XCTAssertTrue(see.isHittable)
        see.tap()
        waitFor(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Close friends nearby")).firstMatch)
        expectation(for: NSPredicate(format: "isSelected == true"), evaluatedWith: app.buttons["tab-people"])
        waitForExpectations(timeout: 5)
        app.buttons["tab-posts"].tap()
        reveal(app, more)
        let events = app.buttons["around-see-events"]
        waitFor(events)
        events.tap()
        expectation(for: NSPredicate(format: "isSelected == true"), evaluatedWith: app.buttons["tab-events"])
        waitForExpectations(timeout: 5)
    }

    func testGridPagesTenTilesWithTheBreakBelowThem() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts")
            app.buttons["toggle-grid"].tap()
            waitFor(element(app, "posts-grid"))
            let more = app.buttons["show-more-posts"]
            let seen = collect(app, prefix: "post-tile-", until: more)
            XCTAssertTrue(more.isHittable)
            // The pinned latest own post counts towards the 10 (web: it leads the first group).
            XCTAssertEqual(seen.count, 10, seen.sorted().joined(separator: ", "))
            let around = element(app, "around-you")
            XCTAssertTrue(around.exists)
            let lowest = (0..<tiles(app).count).map { tiles(app).element(boundBy: $0).frame.maxY }.max() ?? 0
            XCTAssertGreaterThan(around.frame.minY, lowest)
            snapshot(app, "\(device)-\(appearance)-posts-paged-grid")
            more.tap()
            let next = collect(app, prefix: "post-tile-", until: more)
            XCTAssertGreaterThan(seen.union(next).count, 10)
            app.terminate()
        }
    }

    // MARK: AI labels

    private func aiPreview(_ appearance: String = "light") -> XCUIApplication {
        let app = launch(appearance: appearance, section: "posts", extra: ["-SHPostsPreview", "ai"])
        waitFor(element(app, "posts-list"))
        return app
    }

    func testCardsShowTheAiLabelAndTheDisclosure() {
        for appearance in ["light", "dark"] {
            let app = aiPreview(appearance)
            let photos = app.buttons["post-media-preview-ai-photos"]
            reveal(app, photos, swipes: 6)
            waitFor(photos)
            XCTAssertTrue(photos.label.hasSuffix(", AI generated"), photos.label)
            XCTAssertTrue(element(app, "post-ai-note-preview-ai-photos").label.hasPrefix("Item 1 of 3 is AI generated"))
            snapshot(app, "\(device)-\(appearance)-post-card-ai-photos")

            let video = app.buttons["post-media-preview-ai-video"]
            reveal(app, video, swipes: 6)
            XCTAssertEqual(video.label, "Open video fullscreen, AI generated")
            XCTAssertTrue(element(app, "post-ai-note-preview-ai-video").label.hasPrefix("Video is AI generated"))
            snapshot(app, "\(device)-\(appearance)-post-card-ai-video")

            let mixed = app.buttons["post-media-preview-ai-mixed"]
            reveal(app, mixed, swipes: 6)
            XCTAssertTrue(element(app, "post-ai-note-preview-ai-mixed").label.hasPrefix("2 of 3 items are AI generated"))
            let plain = app.buttons["post-media-preview-photos"]
            reveal(app, plain, swipes: 6)
            XCTAssertEqual(plain.label, "Open photo fullscreen")
            XCTAssertFalse(element(app, "post-ai-note-preview-photos").exists)
            app.terminate()
        }
    }

    func testGridTilesNameTheAiLabel() {
        for appearance in ["light", "dark"] {
            let app = aiPreview(appearance)
            app.buttons["toggle-grid"].tap()
            waitFor(element(app, "posts-grid"))
            let photos = app.buttons["post-tile-preview-ai-photos"]
            waitFor(photos)
            XCTAssertTrue(photos.label.hasSuffix(", AI generated"), photos.label)
            XCTAssertEqual(photos.value as? String, "3 photos")
            XCTAssertTrue(app.buttons["post-tile-preview-ai-video"].label.hasSuffix(", AI generated"))
            XCTAssertEqual(app.buttons["post-tile-preview-ai-video"].value as? String, "0:14")
            XCTAssertFalse(app.buttons["post-tile-preview-photos"].label.contains("AI generated"))
            snapshot(app, "\(device)-\(appearance)-post-grid-ai")
            app.terminate()
        }
    }

    func testViewerLabelsOnlyTheAiItems() {
        for appearance in ["light", "dark"] {
            let app = aiPreview(appearance)
            app.buttons["toggle-grid"].tap()
            let mixed = app.buttons["post-tile-preview-ai-mixed"]
            waitFor(mixed)
            mixed.tap()
            waitFor(element(app, "media-viewer"))
            let label = element(app, "media-ai-label")
            waitFor(label)
            XCTAssertEqual(label.label, "AI generated")
            let close = app.buttons["close-media"]
            XCTAssertLessThan(abs(label.frame.midY - close.frame.midY), 3, "level with the close button")
            XCTAssertLessThan(app.frame.maxX - label.frame.maxX, 30, "top right")
            snapshot(app, "\(device)-\(appearance)-post-viewer-ai")
            app.buttons["media-next"].tap()
            XCTAssertTrue(label.waitForNonExistence(timeout: 3), "the second photo is not labelled")
            app.buttons["media-next"].tap()
            waitFor(label)
            app.terminate()
        }
    }
}
