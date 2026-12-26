import XCTest

/// A saved contact's page in the refined design: the same three buttons as a person's page.
final class RefinedContactPageUITests: SocialHubUITestCase {
    func testMessageStandsBetweenCallAndHowYouKnowThem() {
        continueAfterFailure = false
        let app = launch(section: "add_contact", extra: ["-SHNoLocation", "-SHLook", "refined"])
        waitFor(app.buttons["manual-entry"])
        app.buttons["manual-entry"].tap()
        let name = app.textFields["contact-name"]
        waitFor(name)
        name.tap()
        typeText(into: name, "Robin Example\n")
        app.buttons["contact-save"].tap()
        let message = app.buttons["profile-message"]
        waitFor(message)
        XCTAssertFalse(app.buttons["profile-call"].isEnabled)
        XCTAssertTrue(app.buttons["profile-call-add-phone"].exists)
        let relation = app.buttons["profile-relation"]
        XCTAssertLessThan(message.frame.maxX, relation.frame.minX)
        snapshot(app, "\(device)-light-refined-contact")
        relation.tap()
        let close = app.buttons["relation-close-friend"]
        waitFor(close)
        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5))
        XCTAssertTrue(relation.label.hasPrefix("Close friend"), relation.label)
    }
}
