// Web counterparts: frontend/tests/flows/design-system.spec.ts and frontend/scripts/apple-reference.mjs.
import XCTest

final class DesignCatalogUITests: SocialHubUITestCase {
    func testCatalogFoundationsInBothAppearances() {
        let app = launch(extra: ["-SHDesign"])
        let appearance = app.buttons["design-appearance"]
        waitFor(appearance)
        snapshot(app, "\(device)-light-design-foundations")
        appearance.tap()
        XCTAssertEqual(appearance.label, "Dark")
        snapshot(app, "\(device)-dark-design-foundations")
    }

    func testSampleReportErrorCanClose() {
        let app = launch(extra: ["-SHDesign"])
        app.buttons["Organisms"].tap()
        let opener = app.buttons["design-report-error"]
        for _ in 0..<8 where !opener.isHittable { app.swipeUp() }
        waitFor(opener)
        opener.tap()
        snapshot(app, "\(device)-light-design-sheet")
        app.buttons["report-category-harassment"].tap()
        waitFor(app.staticTexts["report-sheet-error"])
        snapshot(app, "\(device)-light-design-sheet-error")
        app.buttons["report-sheet-close"].tap()
        waitFor(opener)
    }
}
