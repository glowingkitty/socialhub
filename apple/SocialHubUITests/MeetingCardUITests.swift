// "We met here" on a saved contact's profile (Marco, 21 Dec): the date, then the place once.
// A SocialHub space is the same card as the Spaces tab and opens the space page; any other place
// is its name with a short address. No map, no text links.
// Web counterpart: frontend/tests/flows/met-card.spec.ts.
// Launched with -SHNoLocation so the place picker opens on the place search.
import XCTest

final class MeetingCardUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    /// People → + → manual entry → name → "Add where you met" → search for `query` → `choose` → Save.
    private func saveContact(_ app: XCUIApplication, search query: String, choose: ((XCUIApplication) -> XCUIElement)? = nil) {
        waitFor(app.buttons["add-fab"])
        app.buttons["add-fab"].tap()
        waitFor(app.buttons["manual-entry"])
        app.buttons["manual-entry"].tap()
        let name = app.textFields["contact-name"]
        waitFor(name)
        name.tap()
        typeText(into: name, "Robin Example\n")
        waitFor(app.buttons["place-add"])
        app.buttons["place-add"].tap()
        let search = app.textFields["place-search"]
        waitFor(search)
        search.tap()
        // Return keeps the typed text as the place, so a SocialHub row is tapped without it.
        typeText(into: search, choose == nil ? query + "\n" : query)
        if let choose {
            let row = choose(app)
            waitFor(row)
            row.tap()
        } else {
            waitFor(any(app, "place-chosen")) // Return picks the first match
        }
        app.buttons["contact-save"].tap()
        waitFor(app.buttons["profile-met-at"])
        app.buttons["profile-met-at"].tap()
        // Each test waits for its own card or place: the scroll to the section can move the heading
        // of a tall SocialHub card out of the accessibility tree.
    }

    func testASocialHubSpaceIsTheSpacesCardAndOpensItsPage() {
        let app = launch(appearance: "light", extra: ["-SHNoLocation"])
        saveContact(app, search: "xHain") { $0.otherElements["place-socialhub"].buttons.firstMatch }
        let card = app.buttons["profile-meeting-open"]
        waitFor(card)
        XCTAssertTrue(card.label.contains("xHain"))
        XCTAssertFalse(any(app, "profile-meeting-place").exists, "the name is shown once, as the card")
        XCTAssertFalse(any(app, "profile-meeting-map").exists, "no map")
        card.tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 10), "the space page opened")
    }

    func testAnotherPlaceIsItsNameOnceWithAShortAddress() {
        let app = launch(appearance: "light", extra: ["-SHNoLocation"])
        saveContact(app, search: "Café Kranzler")
        waitFor(app.staticTexts["We met here"])
        let place = any(app, "profile-meeting-place")
        waitFor(place)
        XCTAssertTrue(place.label.contains("Café Kranzler"))
        XCTAssertFalse(app.buttons["profile-meeting-open"].exists, "not a SocialHub place")
        XCTAssertFalse(any(app, "profile-meeting-map").exists, "no map")
    }
}
