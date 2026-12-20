// Web counterparts: frontend/tests/flows/removal-request.spec.ts and frontend/scripts/apple-reference.mjs.
import XCTest

final class CatalogRemovalUITests: SocialHubUITestCase {
    func testSpaceEventsAndRemovalMenu() {
        let app = launch(section: "spaces")
        let space = app.buttons["space-xhain"]
        for _ in 0..<4 where !space.isHittable { app.scrollViews.firstMatch.swipeUp() }
        waitFor(space)
        space.tap()
        let tab = app.buttons["space-tab-events"]
        for _ in 0..<4 where !tab.isHittable { app.scrollViews.firstMatch.swipeUp() }
        waitFor(tab)
        tab.tap()
        waitFor(app.buttons["space-event-crafting"])
        snapshot(app, "\(device)-light-space-linked-events")

        // No generic "Options" button: a quiet link opens the removal request directly.
        XCTAssertFalse(app.buttons["catalog-options"].exists)
        // "Request removal" is a small muted link at the very end of About.
        let about = app.buttons["space-tab-about"]
        for _ in 0..<4 where !about.isHittable { app.scrollViews.firstMatch.swipeDown() }
        about.tap()
        let request = app.buttons["catalog-request-removal"]
        for _ in 0..<8 where !request.isHittable { app.scrollViews.firstMatch.swipeUp() }
        waitFor(request)
        snapshot(app, "\(device)-light-space-about-removal-link")
        request.tap()
        waitFor(app.buttons["removal-reason-wrong_information"])
        XCTAssertTrue(app.textFields["removal-email"].exists)
        snapshot(app, "\(device)-light-space-removal-request")
    }
}
