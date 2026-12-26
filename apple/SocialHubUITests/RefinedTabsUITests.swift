// Web counterparts: frontend/tests/components/profile-sections.spec.ts (refined), frontend/src/lib/refined.css (`.back`).
import XCTest

/// The way back and the section titles, on every page that has them.
final class RefinedTabsUITests: SocialHubUITestCase {
    func testTheSectionsOfASpaceOpenWithATapAndBackReturns() {
        let app = launch(section: "spaces", extra: ["-SHLook", "refined"])
        XCTAssertTrue(app.reveal(app.buttons["space-xhain"]))
        app.buttons["space-xhain"].tap()
        let events = app.buttons["space-tab-events"]
        waitFor(events)
        events.tap()
        XCTAssertTrue(events.isSelected)
        snapshot(app, "\(device)-light-refined-space-tabs")
        app.buttons["breadcrumb"].tap()
        waitFor(app.buttons["space-xhain"])
    }
}
