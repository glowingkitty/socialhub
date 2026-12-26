// Past events (Upcoming / Past on a profile's Events tab and in My events, "Went" on events you
// went to) and card columns that follow the available width (two on iPad portrait).
// Web counterparts: frontend/tests/flows/events-past.spec.ts, shared-collections.spec.ts;
// reference states my-events-past, profile-events-past, events-ipad-portrait-columns.
import XCTest

final class EventsPastUITests: SocialHubUITestCase {
    /// Cards below the first screen (a banner or the map can push them down) exist only once scrolled to.
    private func reveal(_ app: XCUIApplication, _ target: XCUIElement) {
        let page = app.scrollViews.firstMatch
        for _ in 0..<8 where !target.exists { page.swipeUp() }
        waitFor(target)
    }

    /// Taps a switch option until it reads as selected (the first tap can land during a transition).
    private func choose(_ option: XCUIElement) {
        for _ in 0..<3 where !option.isSelected {
            option.tap()
            Thread.sleep(forTimeInterval: 1)
        }
        XCTAssertTrue(option.isSelected, "Missing selection \(option)")
    }

    func testOwnProfileSwitchesToPastEventsThatSayWent() {
        let app = launch()
        waitFor(app.buttons["my-profile"])
        app.buttons["my-profile"].tap()
        let tab = app.buttons["profile-tab-Events"]
        waitFor(tab)
        tab.tap()
        waitFor(app.buttons["events-time-upcoming"])
        XCTAssertTrue(app.buttons["events-time-upcoming"].isSelected)
        reveal(app, app.buttons["event-drawing-circle"])
        choose(app.buttons["events-time-past"])
        reveal(app, app.buttons["event-repair-cafe-sep"])
        reveal(app, app.buttons["event-harvest-day"])
        XCTAssertFalse(app.buttons["event-drawing-circle"].exists)
        // Newest first is covered by JoinedTests (kit).
        XCTAssertTrue(app.staticTexts["Went"].firstMatch.exists)
        XCTAssertFalse(app.staticTexts["Going"].exists)
        snapshot(app, "\(device)-profile-events-past")
    }

    func testShowAllOpensMyEventsWithUpcomingAndPast() {
        let app = launch(section: "events")
        let showAll = app.buttons["events-show-all"]
        reveal(app, showAll)
        showAll.tap()
        waitFor(app.buttons["my-events-back"])
        reveal(app, app.buttons["event-drawing-circle"])
        choose(app.buttons["events-time-past"])
        reveal(app, app.buttons["event-canal-sketching"])
        reveal(app, app.buttons["event-repair-cafe-sep"])
        reveal(app, app.buttons["event-harvest-day"])
        snapshot(app, "\(device)-my-events-past")
        app.buttons["event-harvest-day"].tap()
        waitFor(app.staticTexts["Harvest Day in the Garden"].firstMatch)
    }

    func testMyEventsGoesBackToTheEventsTab() {
        let app = launch(section: "events")
        reveal(app, app.buttons["events-show-all"])
        app.buttons["events-show-all"].tap()
        waitFor(app.buttons["my-events-back"])
        app.buttons["my-events-back"].tap()
        reveal(app, app.buttons["events-show-all"])
        XCTAssertFalse(app.buttons["my-events-back"].exists)
    }

    /// iPad portrait (a width under the 900pt split): two cards side by side, not one wide column.
    func testIPadPortraitShowsTwoCardColumns() throws {
        try XCTSkipIf(device != "ipad", "The portrait iPad case.")
        let preceding = XCUIDevice.shared.orientation
        XCUIDevice.shared.orientation = .portrait
        defer { XCUIDevice.shared.orientation = preceding }
        let app = launch(section: "events")
        for (section, ids) in [("events", ["event-crafting", "event-garden-afternoon"]), ("spaces", ["space-xhain", "space-garden"])] {
            app.buttons["tab-\(section)"].tap()
            let cards = ids.map { app.buttons[$0] }
            for card in cards { waitFor(card) }
            let left = cards[0].frame, right = cards[1].frame
            XCTAssertEqual(right.minY, left.minY, accuracy: 2, "\(section): two cards side by side")
            XCTAssertEqual(right.minX - left.maxX, 12, accuracy: 2)
            XCTAssertLessThanOrEqual(left.width, 640)
            snapshot(app, "ipad-portrait-\(section)-cards")
        }
    }

    /// iPhone: one card per row (the list is narrower than 700pt).
    func testPhoneKeepsOneCardColumn() throws {
        try XCTSkipIf(device != "iphone", "The iPhone case.")
        let app = launch(section: "events")
        let first = app.buttons["event-crafting"], second = app.buttons["event-garden-afternoon"]
        reveal(app, first)
        waitFor(second)
        XCTAssertEqual(second.frame.minX, first.frame.minX, accuracy: 2)
        XCTAssertGreaterThan(second.frame.minY, first.frame.maxY)
    }
}
