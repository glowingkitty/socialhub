import XCTest

// "Where are you" of the refined design: the pill, the map and its card. Nothing changes before "Show me here".
// Web counterpart: frontend/tests/flows/people-location.spec.ts
final class RefinedPeopleWhereUITests: SocialHubUITestCase {
    private func open() -> XCUIApplication {
        let app = launch(section: "people", extra: ["-SHLook", "refined", "-SHResetOwnLocation", "-SHTestSpot", "52.5208,13.4094", "-SHTestPlaces"])
        let pill = app.buttons["people-location-line"]
        waitFor(pill)
        pill.tap()
        waitFor(app.buttons["people-location-confirm"])
        return app
    }

    private func waitForPill(_ app: XCUIApplication, _ text: String) {
        let pill = app.buttons["people-location-line"]
        waitFor(pill)
        expectation(for: NSPredicate(format: "label CONTAINS %@", text), evaluatedWith: pill)
        waitForExpectations(timeout: 10)
    }

    private func chooseHamburg(_ app: XCUIApplication) {
        let search = app.textFields["people-location-search"]
        search.tap()
        typeText(into: search, "Hamb")
        let hamburg = app.buttons["people-location-option-Hamburg"]
        waitFor(hamburg)
        hamburg.tap()
    }

    func testAChosenCityCountsAfterShowMeHere() {
        let app = open()
        snapshot(app, "\(device)-light-refined-people-where")
        chooseHamburg(app)
        app.buttons["people-location-confirm"].tap()
        waitForPill(app, "Hamburg")
    }

    func testClosingTheMapChangesNothing() {
        let app = open()
        chooseHamburg(app)
        app.buttons["people-location-done"].tap()
        XCTAssertTrue(app.buttons["people-location-confirm"].waitForNonExistence(timeout: 5))
        waitForPill(app, "Berlin")
    }

    func testThisDevicesPlaceIsADraftToo() {
        let app = open()
        app.buttons["people-location-device"].tap()
        let confirm = app.buttons["people-location-confirm"]
        expectation(for: NSPredicate(format: "isEnabled == true"), evaluatedWith: confirm)
        waitForExpectations(timeout: 10)
        confirm.tap()
        waitForPill(app, "Berlin Mitte")
    }
}
