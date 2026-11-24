// Fixture search and its screenshot states. Web counterpart: frontend/tests/flows/section-search.spec.ts.
import XCTest

final class SectionSearchUITests: SocialHubUITestCase {
    func testPostSearchAndCaptionHighlights() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts")
            app.buttons["open-filter"].tap()
            let search = app.textFields["search-posts"]
            waitFor(search)
            typeText(into: search, "BÁLCONY")
            app.buttons["show-results"].tap()
            let photo = app.buttons["post-media-demo-post-balcony-morning"]
            waitFor(photo)
            XCTAssertFalse(app.buttons["post-media-demo-post-soup-tally"].exists)
            snapshot(app, "\(device)-\(appearance)-posts-search-highlight")
            photo.tap()
            waitFor(element(app, "media-viewer"))
            waitFor(app.buttons["close-media"])
            snapshot(app, "\(device)-\(appearance)-posts-search-viewer")
            app.terminate()
        }
    }
}
