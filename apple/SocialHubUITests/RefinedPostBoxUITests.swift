// The post box in the refined design (`-SHLook refined`).
//
// Web counterparts: frontend/tests/components/post-box.spec.ts, frontend/tests/flows/post-schedule-copy.spec.ts
import XCTest

final class RefinedPostBoxUITests: SocialHubUITestCase {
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

    private func write(_ app: XCUIApplication, _ text: String) {
        let field = element(app, "post-text-input")
        waitFor(field)
        field.tap()
        field.typeText(text)
    }

    /// Tonight, tomorrow or a time of your own; Post then reads "Schedule" and sends it.
    func testPostLaterSetsATimeFirst() {
        let app = open()
        write(app, "The garden opens tomorrow morning.")
        waitFor(app.buttons["share-post"])
        snapshot(app, "\(device)-light-refined-post-box-writing")
        app.buttons["post-more"].tap()
        waitFor(app.buttons["post-scheduled"])
        snapshot(app, "\(device)-light-refined-post-box-add")
        app.buttons["post-scheduled"].tap()
        waitFor(app.buttons["post-choice-tomorrow"])
        app.buttons["post-choice-tomorrow"].tap()
        snapshot(app, "\(device)-light-refined-post-box-later")
        app.buttons["post-schedule-set"].tap()
        waitFor(app.buttons["post-time"])
        XCTAssertEqual(app.buttons["share-post"].label, "Schedule")
        // The time goes away again on its own ×, the text stays.
        app.buttons["post-time-remove"].tap()
        XCTAssertTrue(app.buttons["post-time"].waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.buttons["share-post"].label, "Post")
    }

    /// Closing the box keeps the whole text; Post stays in the row.
    func testClosingKeepsTheTextWhole() {
        let app = open()
        write(app, "One\nTwo\nThree\nFour")
        let field = element(app, "post-text-input")
        let height = field.frame.height
        app.buttons["post-box-close"].tap()
        XCTAssertTrue(app.buttons["post-box-close"].waitForNonExistence(timeout: 5))
        XCTAssertGreaterThanOrEqual(field.frame.height, height - 2)
        XCTAssertTrue(app.buttons["share-post"].isHittable)
        snapshot(app, "\(device)-light-refined-post-box-closed")
    }
}
