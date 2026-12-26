import XCTest

// The filter sheet of People in the refined design.
// Web counterpart: frontend/tests/flows/refined-filter.spec.ts
final class RefinedPeopleFilterUITests: SocialHubUITestCase {
    private func openFilter() -> XCUIApplication {
        let app = launch(section: "people", extra: ["-SHLook", "refined"])
        waitFor(app.buttons["open-filter"].firstMatch)
        app.buttons["open-filter"].firstMatch.tap()
        waitFor(app.buttons["show-results"])
        return app
    }

    private func reveal(_ app: XCUIApplication, _ element: XCUIElement) {
        waitFor(element)
        for _ in 0..<6 where !element.isHittable { app.scrollViews["filter-content"].swipeUp(velocity: .slow) }
    }

    func testCloseFriendsNarrowTheListAndResetBringsItBack() {
        let app = openFilter()
        let show = app.buttons["show-results"]
        let all = show.label
        snapshot(app, "\(device)-light-refined-people-filter")
        let close = app.buttons["people-filter-close"]
        close.tap()
        XCTAssertTrue(close.isSelected)
        expectation(for: NSPredicate(format: "label != %@", all), evaluatedWith: show)
        waitForExpectations(timeout: 5)
        app.buttons["reset-filter"].tap()
        expectation(for: NSPredicate(format: "label == %@", all), evaluatedWith: show)
        waitForExpectations(timeout: 5)
        show.tap()
        XCTAssertTrue(show.waitForNonExistence(timeout: 5))
    }

    /// What a search finds is one group with the search as its name.
    func testSearchShowsOneGroupOfResults() {
        let app = openFilter()
        let search = app.textFields["filter-search"]
        waitFor(search)
        search.tap()
        typeText(into: search, "Lena")
        app.buttons["show-results"].tap()
        waitFor(app.buttons["person-lena"])
        XCTAssertFalse(app.buttons["person-marco"].exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Lena")).firstMatch.exists)
        snapshot(app, "\(device)-light-refined-people-results")
    }

    func testAPageOfTheSheetGoesBackToTheFilters() {
        let app = openFilter()
        let meeting = app.buttons["people-filter-meeting"]
        reveal(app, meeting)
        meeting.tap()
        let online = app.buttons["meeting-online"]
        waitFor(online)
        online.tap()
        XCTAssertTrue(online.isSelected)
        snapshot(app, "\(device)-light-refined-people-filter-meeting")
        app.buttons["filter-page-done"].tap()
        reveal(app, meeting)
        XCTAssertNotEqual(meeting.value as? String, "")
    }

    /// The last row stays reachable, and the detail's own sheet leaves the filters open behind it.
    func testADetailOfYoursIsAddedAboveTheFilters() {
        let app = openFilter()
        let mine = app.buttons["people-filter-profile"]
        reveal(app, mine)
        XCTAssertTrue(mine.isHittable)
        mine.tap()
        let languages = app.buttons["people-setup-languages"]
        waitFor(languages)
        languages.tap()
        waitFor(app.buttons["people-setup-save"])
        app.buttons["people-setup-close"].tap()
        XCTAssertTrue(app.buttons["people-setup-save"].waitForNonExistence(timeout: 5))
        waitFor(app.buttons["filter-page-done"])
    }
}
