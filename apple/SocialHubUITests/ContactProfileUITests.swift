// Saved-contact profile UI tests: a contact saved through the add-contact form opens the
// same unified profile as SocialHub people (header with "Lives in …" and "You met at …",
// Invite | Message | Met ▾, About me first), the other tabs show the invite state, and
// "You met at …" switches back to About me and scrolls to the We met here card.
// Screenshot "<device>-light-contact-profile" matches the web reference state
// "contact-profile" (frontend/scripts/apple-reference.mjs).
//
// Launched with -SHNoLocation so the place picker opens on the place search.
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
import XCTest

final class ContactProfileUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func waitForLabel(_ element: XCUIElement, containing text: String, timeout: TimeInterval = 10,
                              file: StaticString = #filePath, line: UInt = #line) {
        let predicate = NSPredicate(format: "label CONTAINS %@", text)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: timeout), .completed,
                       "\(element) never showed “\(text)”", file: file, line: line)
    }

    /// People → + → "Add a contact manually" → name, home city, where you met → Save.
    private func saveContact(_ app: XCUIApplication) {
        waitFor(app.buttons["add-fab"])
        app.buttons["add-fab"].tap()
        waitFor(app.buttons["manual-entry"])
        app.buttons["manual-entry"].tap()

        let name = app.textFields["contact-name"]
        waitFor(name)
        name.tap()
        typeText(into: name, "Robin Example\n")

        XCTAssertFalse(app.textFields["home-cities"].exists)
        waitFor(any(app, "contact-name"))
        let addPlace = app.buttons["place-add"]
        waitFor(addPlace)
        addPlace.tap()
        let placeSearch = app.textFields["place-search"]
        waitFor(placeSearch)
        placeSearch.tap()
        typeText(into: placeSearch, "Café Kranzler\n")
        waitFor(any(app, "place-chosen"))
        waitForLabel(any(app, "place-chosen"), containing: "Café Kranzler")

        app.buttons["contact-save"].tap()
    }

    func testSavedContactOpensTheUnifiedProfile() {
        let app = launch(appearance: "light", extra: ["-SHNoLocation", "-SHTestHomeAddress"])
        saveContact(app)

        // Header: name, "You met at …", then Invite | Message | Met ▾ in that order.
        let heading = app.staticTexts["profile-name"]
        waitFor(heading)
        waitForLabel(heading, containing: "Robin Example")
        let metAt = app.buttons["profile-met-at"]
        waitForLabel(metAt, containing: "You met at Café Kranzler")
        let invite = app.buttons["profile-invite"]
        let message = app.buttons["profile-message"]
        let relation = app.buttons["profile-relation"]
        waitFor(invite)
        waitFor(message)
        waitFor(relation)
        XCTAssertLessThan(invite.frame.maxX, message.frame.minX + 1)
        XCTAssertLessThan(message.frame.maxX, relation.frame.minX + 1)
        XCTAssertGreaterThan(message.frame.width, invite.frame.width)
        XCTAssertTrue(relation.label.contains("Met"))
        // No Follow / We've met for saved contacts, and the old layout is gone.
        XCTAssertFalse(app.buttons["profile-follow"].exists)
        XCTAssertFalse(app.buttons["profile-we-met"].exists)
        XCTAssertFalse(app.staticTexts["contact-name-heading"].exists)

        // About me is the first tab and selected, with the contact's cards.
        let about = app.buttons["profile-tab-About me"]
        let posts = app.buttons["profile-tab-Posts"]
        waitFor(about)
        waitFor(posts)
        XCTAssertLessThan(about.frame.minX, posts.frame.minX)
        XCTAssertTrue(about.isSelected)
        // Messenger circles (the plus adds one) and simple rows instead of the old cards.
        waitFor(app.buttons["private-add"])
        waitFor(app.staticTexts["Home cities"])
        waitFor(app.staticTexts["We met here"])

        // Let the "saved" toast go, then the screenshot compared with the web.
        Thread.sleep(forTimeInterval: 3.8)
        snapshot(app, "\(device)-light-contact-profile")

        // Connection menu: Met / Close friend, no Remove connection for saved contacts.
        relation.tap()
        waitFor(app.buttons["relation-close-friend"])
        XCTAssertFalse(app.buttons["relation-remove"].exists)
        app.buttons["relation-close-friend"].tap()
        XCTAssertTrue(app.buttons["profile-relation"].label.contains("Close friend"))

        // The other tabs invite them instead of showing content.
        posts.tap()
        waitFor(app.buttons["contact-invite-state"])
        waitFor(app.staticTexts["Invite Robin to SocialHub to see their posts and the events you both went to"])

        // "You met at …" switches back to About me and scrolls to the We met here card.
        app.buttons["profile-met-at"].tap()
        let card = any(app, "profile-met-here")
        waitFor(card)
        let window = app.windows.firstMatch.frame
        let inView = NSPredicate { _, _ in
            let frame = card.frame
            return frame.minY >= window.minY && frame.minY < window.midY
        }
        expectation(for: inView, evaluatedWith: card)
        waitForExpectations(timeout: 5)
        XCTAssertTrue(app.buttons["profile-tab-About me"].isSelected)
        waitFor(app.buttons["contact-edit"])
    }

    func testMeetingDateCanKeepOnlyTheYearOrMonthAndYear() {
        let app = launch(section: "add_contact", extra: ["-SHNoLocation", "-SHTestSpot", "52.5132,13.4537", "-SHTestPlaces"])
        waitFor(app.buttons["manual-entry"])
        app.buttons["manual-entry"].tap()
        let addPlace = app.buttons["place-add"]
        waitFor(addPlace)
        addPlace.tap()
        let placeSearch = app.textFields["place-search"]
        waitFor(placeSearch)
        placeSearch.tap()
        typeText(into: placeSearch, "xHain\n")
        waitFor(any(app, "place-chosen"))
        let precision = app.buttons["contact-meeting-precision"]
        waitFor(precision)
        precision.tap()
        app.buttons["Year only"].tap()
        let year = app.textFields["contact-meeting-year"]
        year.tap()
        typeText(into: year, "2024")
        XCTAssertFalse(app.buttons["contact-meeting-month"].exists)
        snapshot(app, "\(device)-light-contact-meeting-year-only")
        precision.tap()
        app.buttons["Month and year"].tap()
        app.buttons["contact-meeting-month"].tap()
        app.buttons["June"].tap()
        XCTAssertEqual(year.value as? String, "2024")
        snapshot(app, "\(device)-light-contact-meeting-month-and-year")
    }
}
