// People: "Shown around …" (docs/specs/people-location.md): the caption-style line at the top,
// tap or pull down past the top to reveal the area map, pick another city, use this device's
// location (fixed test spot, synthetic geocoder), back home, and the pull hint that shows twice.
//
// Simulator only, on the build Mac (AGENTS.md). Web counterpart:
// frontend/tests/flows/people-location.spec.ts
import XCTest

final class PeopleLocationUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private let spot = ["-SHTestSpot", "52.5208,13.4094", "-SHTestPlaces"]

    private func line(_ app: XCUIApplication) -> XCUIElement { app.buttons["people-location-line"] }

    /// Section headings combine kicker and title into one element ("Visiting Berlin, In town now").
    private func heading(_ app: XCUIApplication, containing value: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", value)).firstMatch
    }

    private func waitForLabel(_ element: XCUIElement, containing text: String, file: StaticString = #filePath, line: UInt = #line) {
        let predicate = NSPredicate(format: "label CONTAINS %@", text)
        let found = expectation(for: predicate, evaluatedWith: element)
        wait(for: [found], timeout: 10)
    }

    func testTapRevealsTheAreaMapPickAnotherCityThenBackHome() {
        let app = launch(extra: ["-SHResetOwnLocation"] + spot)
        waitFor(line(app))
        waitForLabel(line(app), containing: "Shown around Berlin")
        // Default order: Lena (lives in Hamburg) is in Berlin now.
        waitFor(heading(app, containing: "In town now"))
        line(app).tap()
        let panel = app.descendants(matching: .any).matching(identifier: "people-location-panel").firstMatch
        waitFor(panel)
        waitFor(app.descendants(matching: .any).matching(identifier: "people-location-map").firstMatch)
        snapshot(app, "\(device)-light-people-location")

        let search = app.textFields["people-location-search"]
        typeText(into: search, "Hamb")
        let hamburg = app.buttons["people-location-option-Hamburg"]
        waitFor(hamburg)
        hamburg.tap()
        waitForLabel(line(app), containing: "Shown around Hamburg")
        waitFor(heading(app, containing: "People you've met in Hamburg"))

        app.buttons["people-location-home"].tap()
        waitForLabel(line(app), containing: "Shown around Berlin")
        waitFor(heading(app, containing: "Visiting Berlin"))
    }

    func testUseMyLocationShowsTheAreaNameOnly() {
        let app = launch(extra: ["-SHResetOwnLocation"] + spot)
        waitFor(line(app))
        line(app).tap()
        let device = app.buttons["people-location-device"]
        waitFor(device)
        device.tap()
        waitForLabel(line(app), containing: "Shown around Berlin Mitte")
        let auto = app.switches["people-location-auto"]
        waitFor(auto)
        XCTAssertEqual(auto.value as? String, "1")
    }

    func testPullHintShowsTwiceAndPullingDownRevealsThePanel() {
        var app = launch(extra: ["-SHResetOwnLocation"] + spot)
        waitFor(app.staticTexts["people-location-hint"])
        app.terminate()
        app = launch(extra: spot)
        waitFor(app.staticTexts["people-location-hint"])
        app.terminate()
        app = launch(extra: spot)
        waitFor(line(app))
        XCTAssertFalse(app.staticTexts["people-location-hint"].exists)

        // Pull the list down past its top (instead of pull to refresh).
        let list = app.scrollViews["people-list"]
        let start = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25))
        start.press(forDuration: 0.05, thenDragTo: list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75)))
        waitFor(app.descendants(matching: .any).matching(identifier: "people-location-panel").firstMatch)
        snapshot(app, "\(device)-light-people-location-pulled")
    }
}
