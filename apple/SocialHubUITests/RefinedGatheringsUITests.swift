// Events and Spaces in the refined design (`-SHLook refined`): cards, groups, joining and saving in the list.
// Web counterparts: frontend/tests/components/gathering-card.spec.ts, refined-gathering-filters.spec.ts and frontend/scripts/apple-reference.mjs.
import XCTest

final class RefinedGatheringsUITests: SocialHubUITestCase {
    private func refined(section: String, appearance: String = "light", extra: [String] = []) -> XCUIApplication {
        launch(appearance: appearance, section: section, extra: ["-SHLook", "refined"] + extra)
    }

    private func reveal(_ element: XCUIElement, in app: XCUIApplication, startingUp: Bool = false, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.reveal(element, startingUp: startingUp), "Missing \(element)", file: file, line: line)
    }

    func testAnEventIsJoinedAndLeftFromItsCard() {
        let app = refined(section: "events")
        reveal(app.buttons["event-crafting"], in: app)
        let join = app.buttons["event-card-join-crafting"]
        reveal(join, in: app)
        XCTAssertTrue(join.label.hasPrefix("Join"), join.label)
        join.tap()
        let going = app.buttons.matching(NSPredicate(format: "identifier == 'event-card-join-crafting' AND label CONTAINS 'Leave'")).firstMatch
        // Joined, the card stands at the top under "You're going".
        reveal(going, in: app, startingUp: true)
        // The button answers on its own: the card didn't open.
        XCTAssertFalse(app.buttons["event-calendar"].exists)
        going.tap()
        reveal(app.buttons.matching(NSPredicate(format: "identifier == 'event-card-join-crafting' AND label BEGINSWITH 'Join'")).firstMatch, in: app)
    }

    func testTheCardOpensTheEventAndSaysWhatItShows() {
        let app = refined(section: "events")
        let card = app.buttons["event-crafting"]
        reveal(card, in: app)
        XCTAssertTrue(card.label.contains("Christopher +2"), card.label)
        card.tap()
        waitFor(app.buttons["event-calendar"])
    }

    func testASpaceIsSavedFromItsCard() {
        let app = refined(section: "spaces")
        reveal(app.buttons["space-xhain"], in: app)
        let save = app.buttons["space-card-save-xhain"]
        reveal(save, in: app)
        let wasSaved = save.isSelected
        save.tap()
        // Saved, the card may move to another group.
        reveal(save, in: app, startingUp: true)
        let predicate = NSPredicate(format: "isSelected == %@", NSNumber(value: !wasSaved))
        expectation(for: predicate, evaluatedWith: app.buttons["space-card-save-xhain"])
        waitForExpectations(timeout: 5)
    }

    func testScreenshots() {
        for appearance in ["light", "dark"] {
            for (section, card) in [("events", "event-crafting"), ("spaces", "space-xhain")] {
                let app = refined(section: section, appearance: appearance)
                waitFor(app.firstCard(of: section))
                Thread.sleep(forTimeInterval: 1.5)
                snapshot(app, "\(device)-\(appearance)-refined-\(section)")
                reveal(app.buttons[card], in: app)
                app.terminate()
            }
        }
    }

    func testScreenshotsWithoutSamplePictures() {
        let app = launch(section: "events", extra: ["-SHLook", "refined"], media: "none")
        waitFor(app.firstCard(of: "events"))
        snapshot(app, "\(device)-light-refined-events-media-off")
        reveal(app.buttons["event-crafting"], in: app)
    }
}
