// Events and Spaces in the refined design (`-SHLook refined`): cards, groups, joining and saving in the list.
// Web counterparts: frontend/tests/components/gathering-card.spec.ts, refined-gathering-filters.spec.ts and frontend/scripts/apple-reference.mjs.
import XCTest

final class RefinedGatheringsUITests: SocialHubUITestCase {
    private func refined(section: String, appearance: String = "light", extra: [String] = []) -> XCUIApplication {
        launch(appearance: appearance, section: section, extra: ["-SHLook", "refined"] + extra)
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<8 where !element.isHittable { app.swipeUp(velocity: .slow) }
    }

    func testAnEventIsJoinedAndLeftFromItsCard() {
        let app = refined(section: "events")
        waitFor(app.buttons["event-crafting"])
        let join = app.buttons["event-card-join-crafting"]
        reveal(join, in: app)
        XCTAssertTrue(join.label.hasPrefix("Join"), join.label)
        join.tap()
        let going = app.buttons.matching(NSPredicate(format: "identifier == 'event-card-join-crafting' AND label CONTAINS 'Leave'")).firstMatch
        waitFor(going)
        // The button answers on its own: the card didn't open.
        XCTAssertFalse(app.buttons["event-calendar"].exists)
        reveal(going, in: app)
        going.tap()
        waitFor(app.buttons.matching(NSPredicate(format: "identifier == 'event-card-join-crafting' AND label BEGINSWITH 'Join'")).firstMatch)
    }

    func testTheCardOpensTheEventAndSaysWhatItShows() {
        let app = refined(section: "events")
        let card = app.buttons["event-crafting"]
        waitFor(card)
        XCTAssertTrue(card.label.contains("Christopher +2"), card.label)
        reveal(card, in: app)
        card.tap()
        waitFor(app.buttons["event-calendar"])
    }

    func testASpaceIsSavedFromItsCard() {
        let app = refined(section: "spaces")
        waitFor(app.buttons["space-xhain"])
        let save = app.buttons["space-card-save-xhain"]
        reveal(save, in: app)
        let wasSaved = save.isSelected
        save.tap()
        let predicate = NSPredicate(format: "isSelected == %@", NSNumber(value: !wasSaved))
        expectation(for: predicate, evaluatedWith: app.buttons["space-card-save-xhain"])
        waitForExpectations(timeout: 5)
    }

    func testScreenshots() {
        for appearance in ["light", "dark"] {
            for (section, card) in [("events", "event-crafting"), ("spaces", "space-xhain")] {
                let app = refined(section: section, appearance: appearance)
                waitFor(app.buttons[card])
                Thread.sleep(forTimeInterval: 1.5)
                snapshot(app, "\(device)-\(appearance)-refined-\(section)")
                app.terminate()
            }
        }
    }

    func testScreenshotsWithoutSamplePictures() {
        let app = launch(section: "events", extra: ["-SHLook", "refined"], media: "none")
        waitFor(app.buttons["event-crafting"])
        snapshot(app, "\(device)-light-refined-events-media-off")
    }
}
