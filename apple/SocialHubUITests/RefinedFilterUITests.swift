import XCTest

// The filter sheets of Events and Spaces in the refined design.
// Web counterpart: frontend/tests/flows/refined-gathering-filters.spec.ts
final class RefinedFilterUITests: SocialHubUITestCase {
    private func openFilter(_ section: String, extra: [String] = []) -> XCUIApplication {
        let app = launch(section: section, extra: ["-SHLook", "refined"] + extra)
        waitFor(app.buttons["open-filter"].firstMatch)
        app.buttons["open-filter"].firstMatch.tap()
        waitFor(app.buttons["show-results"])
        return app
    }

    private func reveal(_ app: XCUIApplication, _ element: XCUIElement) {
        waitFor(element)
        for _ in 0..<6 where !element.isHittable { app.scrollViews["filter-content"].swipeUp(velocity: .slow) }
    }

    func testEventFiltersNarrowTheListAndResetBringsItBack() {
        let app = openFilter("events")
        let show = app.buttons["show-results"]
        let all = show.label
        let today = app.buttons["filter-when-today"]
        let week = app.buttons["filter-when-week"]
        week.tap()
        XCTAssertTrue(week.isSelected)
        today.tap()
        XCTAssertTrue(today.isSelected)
        XCTAssertFalse(week.isSelected)
        today.tap()
        XCTAssertFalse(today.isSelected)

        let friends = app.descendants(matching: .any)["filter-friends"].firstMatch
        reveal(app, friends)
        friends.tap()
        expectation(for: NSPredicate(format: "label != %@", all), evaluatedWith: show)
        waitForExpectations(timeout: 5)
        snapshot(app, "\(device)-light-refined-filter-events")

        app.buttons["reset-filter"].tap()
        expectation(for: NSPredicate(format: "label == %@", all), evaluatedWith: show)
        waitForExpectations(timeout: 5)
    }

    /// A phone has no other search field.
    func testTheSectionsCanBeSearched() {
        for section in ["events", "spaces", "chats"] {
            let app = openFilter(section)
            let search = app.textFields["filter-search"]
            waitFor(search)
            search.tap()
            typeText(into: search, "xhain")
            XCTAssertEqual(search.value as? String, "xhain")
            app.buttons["reset-filter"].tap()
            expectation(for: NSPredicate(format: "value != %@", "xhain"), evaluatedWith: search)
            waitForExpectations(timeout: 5)
            app.terminate()
        }
    }

    /// 26 Dec 2026: taps in the sheet reached the cards behind it and opened one.
    func testATapInTheSheetNeverOpensTheCardBehindIt() {
        for section in ["events", "spaces"] {
            let app = openFilter(section)
            let sort = app.buttons["filter-sort"]
            reveal(app, sort)
            sort.tap()
            XCTAssertTrue(app.buttons["sort-name"].waitForExistence(timeout: 5), "\(section): the sort page didn't open")
            XCTAssertFalse(app.buttons["breadcrumb"].exists, "\(section): the page behind opened a card")
            app.terminate()
        }
    }

    func testTheSortOrderIsAPageOfTheSheet() {
        let app = openFilter("events")
        let sort = app.buttons["filter-sort"]
        reveal(app, sort)
        sort.tap()
        let name = app.buttons["sort-name"]
        waitFor(name)
        name.tap()
        XCTAssertTrue(name.isSelected)
        snapshot(app, "\(device)-light-refined-filter-sort")
        app.buttons["filter-page-done"].tap()
        waitFor(app.buttons["show-results"])
        XCTAssertTrue(app.buttons["show-results"].isHittable)
    }

    func testASpaceTypeNarrowsTheListAndTheMainButtonCloses() {
        let app = openFilter("spaces")
        // Library, the third type.
        let type = app.buttons["filter-type-2"]
        waitFor(type)
        let show = app.buttons["show-results"]
        let all = show.label
        type.tap()
        expectation(for: NSPredicate(format: "label != %@", all), evaluatedWith: show)
        waitForExpectations(timeout: 5)
        snapshot(app, "\(device)-light-refined-filter-spaces")
        show.tap()
        XCTAssertTrue(show.waitForNonExistence(timeout: 5))
    }
}
