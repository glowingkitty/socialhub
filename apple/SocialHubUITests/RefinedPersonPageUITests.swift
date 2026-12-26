import XCTest

// The person's page in the refined design: three buttons under the name and "How do you know …".
// Web counterpart: frontend/tests/components/relation-sheet.spec.ts
final class RefinedPersonPageUITests: SocialHubUITestCase {
    private func open(_ id: String) -> XCUIApplication {
        let app = launch(section: "people", extra: ["-SHLook", "refined"])
        let person = app.buttons["person-\(id)"]
        let list = app.scrollViews["people-list"]
        waitFor(list)
        // Cards further down exist only once the list comes near them.
        if !person.waitForExistence(timeout: 2) || !person.isHittable {
            for _ in 0..<12 where !(person.exists && person.isHittable) { list.swipeUp(velocity: .slow) }
        }
        waitFor(person)
        person.tap()
        waitFor(app.buttons["profile-message"])
        return app
    }

    func testMessageStandsBetweenCallAndHowYouKnowEachOther() {
        let app = open("marco")
        let call = app.buttons["profile-call"]
        let message = app.buttons["profile-message"]
        let relation = app.buttons["profile-relation"]
        XCTAssertLessThan(call.frame.maxX, message.frame.minX)
        XCTAssertLessThan(message.frame.maxX, relation.frame.minX)
        XCTAssertEqual((call.frame.midX + relation.frame.midX) / 2, message.frame.midX, accuracy: 1)
        snapshot(app, "\(device)-light-refined-person")
    }

    func testOneTapChangesHowYouKnowEachOther() {
        let app = open("marco")
        let relation = app.buttons["profile-relation"]
        let close = relation.label.hasPrefix("Close friend")
        relation.tap()
        let other = app.buttons[close ? "relation-met" : "relation-close-friend"]
        waitFor(other)
        XCTAssertTrue(app.buttons["relation-remove"].exists)
        snapshot(app, "\(device)-light-refined-relation-sheet")
        other.tap()
        XCTAssertTrue(other.waitForNonExistence(timeout: 5))
        XCTAssertTrue(relation.label.hasPrefix(close ? "Met" : "Close friend"), relation.label)
    }

    func testRemoveAsksFirst() {
        let app = open("marco")
        app.buttons["profile-relation"].tap()
        let remove = app.buttons["relation-remove"]
        waitFor(remove)
        remove.tap()
        waitFor(app.buttons["confirm-cancel"])
        app.buttons["confirm-cancel"].tap()
        waitFor(app.buttons["profile-relation"])
    }

    func testAnotherPlaceCountsAfterSave() {
        let app = open("marco")
        let card = app.buttons["profile-met-at"]
        waitFor(card)
        let before = card.label
        card.tap()
        let save = app.buttons["met-save"]
        waitFor(save)
        snapshot(app, "\(device)-light-refined-met-sheet")
        let other = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'met-tile-' AND isSelected == false")).firstMatch
        waitFor(other)
        let name = other.label
        other.tap()
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 5))
        XCTAssertNotEqual(card.label, before)
        XCTAssertTrue(card.label.contains(name), card.label)
    }

    func testAboutMeHasRoundWaysToReachThemThenInterestsAndDescription() {
        let app = open("lena")
        app.buttons["profile-tab-About me"].tap()
        let toggle = app.buttons["reach-toggle"]
        waitFor(toggle)
        XCTAssertFalse(app.buttons["private-add-instagram"].exists)
        XCTAssertTrue(app.staticTexts["Interests"].exists)
        XCTAssertTrue(app.staticTexts["Description"].exists)
        snapshot(app, "\(device)-light-refined-person-about")
        toggle.tap()
        waitFor(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'private-add-'")).firstMatch)
    }
}
