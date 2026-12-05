// Your own About me edited in place (owner request, 5 Dec 2026; web tests/flows/own-about.spec.ts):
// no Edit profile button, the header name jumps to the name field, the text, city and name are
// edited and saved in place and kept, a new way to reach you opens its link and can be shown to
// everyone (globe), camera badges never on someone else's profile, other people's "From" line
// has only a city, and the profile Events and Projects tabs say what is empty and use the shared +.
// The camera badges on your own picture and background need a signed-in account (live core),
// covered by the web's tests/real/own-about.spec.ts; here only their absence is checked.
//
// Written, not run (apple/README.md "Written but unrun"): Apple tests are not run on the Mac.
import XCTest

final class OwnAboutUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func reveal(_ app: XCUIApplication, _ target: XCUIElement) {
        let page = app.scrollViews.firstMatch
        for _ in 0..<12 where !(target.exists && target.isHittable) { page.swipeUp() }
    }

    private func openOwnAbout(_ app: XCUIApplication) {
        waitFor(app.buttons["my-profile"])
        app.buttons["my-profile"].tap()
        let tab = app.buttons["profile-tab-About me"]
        waitFor(tab)
        tab.tap()
        waitFor(any(app, "own-about"))
    }

    private func openTab(_ app: XCUIApplication, _ name: String) {
        let tab = app.buttons["profile-tab-\(name)"]
        let tabs = any(app, "profile-tabs")
        waitFor(tabs)
        for _ in 0..<3 where !tab.isHittable { tabs.swipeLeft() }
        tab.tap()
    }

    func testNoEditProfileButtonAndTheNameEditsInPlace() {
        let app = launch()
        waitFor(app.buttons["my-profile"])
        app.buttons["my-profile"].tap()
        waitFor(app.buttons["profile-name"])
        XCTAssertFalse(app.buttons["edit-profile"].exists)
        // The fixtures demo has no editable account pictures: no camera badges.
        XCTAssertFalse(any(app, "profile-picture-badge").exists)
        XCTAssertFalse(any(app, "profile-background-badge").exists)

        // The name jumps to About me and starts editing the private name.
        app.buttons["profile-name"].tap()
        let field = app.textFields["name-private-input"]
        waitFor(field)
        XCTAssertEqual(field.value as? String, "Alex")
        field.typeText(" B.")
        app.buttons["name-private-save"].tap()
        waitFor(any(app, "name-private-saved"))
        XCTAssertEqual(app.buttons["profile-name"].label, "Alex B.")
    }

    func testAboutCityAndPublicNameAreSavedInPlaceAndKept() {
        let app = launch()
        openOwnAbout(app)
        XCTAssertEqual(any(app, "about-private").label.contains("People you’ve met"), true)

        // A little about me, for people you've met: tap, type, ✓ Save.
        app.buttons["about-private-value"].tap()
        let about = app.textViews["about-private-input"].exists ? app.textViews["about-private-input"] : app.textFields["about-private-input"]
        waitFor(about)
        waitFor(any(app, "about-private-count"))
        let current = (about.value as? String) ?? ""
        about.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count) + "Bread, bikes and a little choir.")
        XCTAssertEqual(any(app, "about-private-count").label, "31 of 1000 characters")
        app.buttons["about-private-save"].tap()
        waitFor(any(app, "about-private-saved"))
        XCTAssertEqual(app.buttons["about-private-value"].label, "People you’ve met: Bread, bikes and a little choir.. Edit")

        // Cancel restores the text.
        app.buttons["about-public-value"].tap()
        waitFor(app.buttons["about-public-cancel"])
        app.buttons["about-public-cancel"].tap()
        XCTAssertEqual(app.buttons["about-public-value"].label, "Write something for everyone. Everyone")

        // Home city with a suggestion.
        let city = app.buttons["city-private-value"]
        reveal(app, city)
        city.tap()
        let cityField = app.textFields["city-private-input"]
        waitFor(cityField)
        let typed = (cityField.value as? String) ?? ""
        cityField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: typed.count) + "Berl")
        let option = app.buttons["Berlin, Germany"]
        waitFor(option)
        option.tap()
        waitFor(any(app, "city-private-saved"))

        // The public display name; leaving the field (another field) saves it.
        let publicName = app.buttons["name-public-value"]
        reveal(app, publicName)
        publicName.tap()
        let nameField = app.textFields["name-public-input"]
        waitFor(nameField)
        nameField.typeText("Alex the maker")
        let other = app.buttons["about-public-value"]
        reveal(app, other)
        other.tap()
        waitFor(any(app, "name-public-saved"))

        // Kept after leaving About me and coming back.
        openTab(app, "Posts")
        openTab(app, "About me")
        waitFor(any(app, "own-about"))
        XCTAssertTrue(app.buttons["about-private-value"].label.contains("Bread, bikes and a little choir."))
        XCTAssertTrue(app.buttons["city-private-value"].label.contains("Berlin, Germany"))
        reveal(app, app.buttons["name-public-value"])
        XCTAssertTrue(app.buttons["name-public-value"].label.contains("Alex the maker"))
        snapshot(app, "\(device)-light-own-about-edit")
    }

    func testAWayToReachYouOpensItsLinkAndCanBePublic() {
        let app = launch()
        openOwnAbout(app)
        waitFor(any(app, "own-shared-messengers"))
        XCTAssertEqual(any(app, "own-shared-hint").label, "People you’ve met see these. The ones with a globe everyone sees.")
        app.buttons["private-add"].tap()
        app.buttons["private-type-telegram"].tap()
        typeText(into: app.textFields["private-input"], "ari_bikes")
        let toggle = app.buttons["private-public-toggle"]
        waitFor(toggle)
        XCTAssertEqual(toggle.value as? String, "Off")
        toggle.tap()
        XCTAssertEqual(toggle.value as? String, "On")
        app.buttons["private-save"].tap()
        waitFor(any(app, "own-shared-status"))
        XCTAssertEqual(any(app, "own-shared-status").label, "Saved. Everyone can see it on your public profile.")
        let circle = app.buttons["messenger-telegram"]
        waitFor(circle)
        XCTAssertTrue(circle.label.hasPrefix("Open Telegram"), "the circle opens its link")
        XCTAssertTrue(any(app, "messenger-public-telegram").exists, "a small globe marks a public one")
    }

    func testEventsAndProjectsTabsSayWhatIsEmptyAndUseTheSharedPlus() {
        let app = launch()
        waitFor(app.buttons["my-profile"])
        app.buttons["my-profile"].tap()
        openTab(app, "Events")
        let addEvent = app.buttons["profile-new-event"]
        waitFor(addEvent)
        XCTAssertEqual(addEvent.label, "Create event")
        if app.staticTexts["No events match your search."].exists {
            XCTFail("with no search, an empty tab says what is missing")
        }
        addEvent.tap()
        waitFor(any(app, "event-composer"))
        app.terminate()

        // Someone else's profile: no + and the short empty texts.
        let other = launch(extra: ["-SHOpenPerson", "lena"])
        openTab(other, "Projects")
        XCTAssertFalse(other.buttons["profile-new-project"].exists)
        let empty = any(other, "profile-projects-empty")
        if empty.waitForExistence(timeout: 3) { XCTAssertEqual(empty.label, "No projects yet.") }
        XCTAssertFalse(other.staticTexts["No shared projects to show yet."].exists)
    }

    func testOtherPeoplesAboutShowsOnlyACityAndNoBadges() {
        let app = launch(extra: ["-SHOpenPerson", "lena"])
        waitFor(app.buttons["profile-tab-About me"])
        XCTAssertFalse(any(app, "profile-picture-badge").exists)
        XCTAssertFalse(any(app, "profile-background-badge").exists)
        app.buttons["profile-tab-About me"].tap()
        let from = any(app, "profile-about-city")
        waitFor(from)
        XCTAssertTrue(from.label.hasPrefix("From "))
        XCTAssertFalse(from.label.contains("@"), "no handle in the From line")
        XCTAssertFalse(any(app, "own-about").exists)
    }
}
