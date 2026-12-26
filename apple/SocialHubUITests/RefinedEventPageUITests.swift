// An opened event in the refined design (`-SHLook refined`).
// Web counterparts: frontend/tests/components/refined-opened.spec.ts and frontend/scripts/apple-reference.mjs.
import XCTest

final class RefinedEventPageUITests: SocialHubUITestCase {
    private func open(_ card: String, section: String, appearance: String = "light", media: String? = nil) -> XCUIApplication {
        let look = ["-SHLook", "refined"]
        let app = media.map { launch(appearance: appearance, section: section, extra: look, media: $0) }
            ?? launch(appearance: appearance, section: section, extra: look)
        let button = app.buttons[card]
        waitFor(button)
        for _ in 0..<8 where !button.isHittable { app.swipeUp(velocity: .slow) }
        button.tap()
        return app
    }

    func testAnEventIsJoinedAndLeftOnItsPage() {
        let app = open("event-crafting", section: "events")
        let join = app.buttons["event-going"]
        waitFor(join)
        XCTAssertFalse(join.isSelected)
        join.tap()
        expectation(for: NSPredicate(format: "isSelected == true"), evaluatedWith: app.buttons["event-going"])
        waitForExpectations(timeout: 5)
        app.buttons["event-going"].tap()
        expectation(for: NSPredicate(format: "isSelected == false"), evaluatedWith: app.buttons["event-going"])
        waitForExpectations(timeout: 5)
    }

    func testTheFriendsPillOpensThePeopleGoing() {
        let app = open("event-crafting", section: "events")
        waitFor(app.buttons["event-attending"])
        app.buttons["event-attending"].tap()
        XCTAssertTrue(app.buttons["event-tab-people"].isSelected)
    }

    func testTheDateAddsTheEventToTheCalendar() {
        let app = open("event-crafting", section: "events")
        waitFor(app.buttons["event-calendar"])
        app.buttons["event-calendar"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["event-calendar-entry"].waitForExistence(timeout: 5))
    }

    func testScreenshots() {
        for appearance in ["light", "dark"] {
            let app = open("event-crafting", section: "events", appearance: appearance)
            waitFor(app.buttons["event-going"])
            Thread.sleep(forTimeInterval: 1.5)
            snapshot(app, "\(device)-\(appearance)-refined-events-open")
            app.terminate()
        }
    }

    func testAnOpenedEventWithoutSamplePictures() {
        let app = open("event-crafting", section: "events", media: "none")
        waitFor(app.buttons["event-going"])
        snapshot(app, "\(device)-light-refined-events-open-media-off")
    }
}
