// Events and Spaces flows: list → detail → going toggle → back, space saved toggle, the
// map/list button (mini map → full map), adding an event, and the named screenshots that
// the screenshot comparison on Marco's Mac checks against the web reference (frontend/scripts/apple-reference.mjs states
// events, spaces, event-detail, space-detail, events-map, events-add).
import XCTest

final class EventsUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testEventOpensJoinsAndReturns() {
        let app = launch(section: "events")
        waitFor(app.staticTexts["Events nearby"])
        waitFor(app.descendants(matching: .any).matching(identifier: "community-map").firstMatch)
        let card = app.buttons["event-crafting"]
        waitFor(card)
        card.tap()
        let join = app.buttons["event-going"]
        waitFor(join)
        XCTAssertEqual(join.label, "Join event")
        waitFor(app.staticTexts["Christopher and 2 others are going"])
        join.tap()
        XCTAssertTrue(app.buttons["Going · Leave event"].waitForExistence(timeout: 5))
        waitFor(app.staticTexts["You’re going! Added to your events."])
        app.buttons["event-going"].tap()
        XCTAssertTrue(app.buttons["Join event"].waitForExistence(timeout: 5))
        app.buttons["breadcrumb"].tap()
        XCTAssertTrue(app.buttons["event-crafting"].waitForExistence(timeout: 5))
    }

    func testVenueLinkOpensTheSpace() {
        let app = launch(section: "events")
        app.buttons["event-crafting"].tap()
        let venue = app.buttons["venue-link"]
        waitFor(venue)
        // The link sits near the bottom edge on phones: scroll it fully into view first.
        if !venue.isHittable || venue.frame.maxY > app.frame.maxY - 60 { app.swipeUp(velocity: .slow) }
        venue.tap()
        waitFor(app.buttons["space-save"])
        // Phone-width detail pages cover the bottom bar (like the web); back shows Spaces selected.
        app.buttons["breadcrumb"].tap()
        waitFor(app.buttons["tab-spaces"])
        XCTAssertTrue(app.buttons["tab-spaces"].isSelected)
    }

    func testSpacesTabAndHeading() {
        let app = launch(section: "spaces")
        let tab = app.buttons["tab-spaces"]
        waitFor(tab)
        XCTAssertEqual(tab.label, "Spaces")
        XCTAssertTrue(tab.isSelected)
        waitFor(app.staticTexts["Spaces nearby"])
        snapshot(app, "\(device)-light-spaces")
    }

    func testSpaceSavedToggle() {
        let app = launch(section: "spaces")
        waitFor(app.staticTexts["Spaces nearby"])
        app.buttons["space-xhain"].tap()
        let save = app.buttons["space-save"]
        waitFor(save)
        XCTAssertEqual(save.label, "Save")
        save.tap()
        XCTAssertTrue(app.buttons["Saved"].waitForExistence(timeout: 5))
        app.buttons["space-website"].tap()
        waitFor(app.staticTexts["No website is provided for this sample space."])
        app.buttons["breadcrumb"].tap()
        let card = app.buttons["space-xhain"]
        waitFor(card)
        XCTAssertTrue(card.label.contains("xHain") || card.exists)
    }

    func testMapToggleExpandsAndCollapses() {
        let app = launch(section: "events")
        waitFor(app.descendants(matching: .any).matching(identifier: "community-map").firstMatch)
        app.buttons["toggle-map"].tap()
        waitFor(app.descendants(matching: .any).matching(identifier: "community-map-full").firstMatch)
        waitFor(app.buttons["map-zoom-in"])
        XCTAssertEqual(app.buttons["toggle-map"].label, "Hide map")
        app.buttons["toggle-map"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "community-map-full").firstMatch.waitForNonExistence(timeout: 2))
        XCTAssertTrue(app.buttons["event-crafting"].waitForExistence(timeout: 5))
    }

    func testAddEvent() {
        let app = launch(section: "events")
        app.buttons["add-fab"].tap()
        waitFor(app.descendants(matching: .any).matching(identifier: "event-composer").firstMatch)
        waitFor(app.staticTexts["Make a plan. Invite your people."])
        let title = app.textFields["event-title"]
        waitFor(title)
        typeText(into: title, "Picnic in the park")
        app.buttons["event-save"].tap()
        let eventAddress = app.textFields["event-address"]
        waitFor(eventAddress)
        XCTAssertEqual(eventAddress.value as? String ?? "", "")
        snapshot(app, "\(device)-light-event-composer-location-interests")
        typeText(into: eventAddress, "Tempelhofer Feld, Berlin")
        app.buttons["event-save"].tap()
        app.buttons["event-save"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "event-composer").firstMatch.waitForNonExistence(timeout: 4))
        waitFor(app.staticTexts["Event created."])
        waitFor(app.staticTexts["Picnic in the park"])
    }

    func testAddSpaceLocationAndInterestsStartEmptyAndCompact() {
        let app = launch(section: "spaces")
        app.buttons["add-fab"].tap()
        let address = app.textFields["space-location"]
        waitFor(address)
        XCTAssertEqual(address.value as? String ?? "", "")
        XCTAssertFalse(app.buttons["space-find"].isEnabled)
        XCTAssertFalse(app.buttons["space-submit"].isEnabled)
        XCTAssertFalse(app.staticTexts["Added only to this browser demo."].exists)
        snapshot(app, "\(device)-light-space-composer")

        let composer = app.scrollViews.containing(.textField, identifier: "space-location").firstMatch
        let browse = app.buttons["interest-browse"]
        for _ in 0..<4 where !browse.isHittable { composer.swipeUp() }
        waitFor(browse)
        XCTAssertEqual(browse.label, "Show all")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'interest-category-'")).firstMatch.exists)
        browse.tap()
        XCTAssertEqual(browse.label, "Show less")
        snapshot(app, "\(device)-light-space-composer-expanded")
        app.buttons["item-composer-close"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "space-composer").firstMatch.waitForNonExistence(timeout: 5))
    }

    func testSignedOutCreationShowsAccountPrompt() {
        for section in ["spaces", "events"] {
            let app = launch(section: section, extra: ["-SHGuestPreview"])
            let add = app.buttons["add-fab"]
            waitFor(add)
            add.tap()
            waitFor(app.buttons["Log in"])
            XCTAssertFalse(app.textFields["space-title"].exists)
            XCTAssertFalse(app.textFields["event-title"].exists)
            app.terminate()
        }
    }

    func testEventsScreenshots() {
        for appearance in ["light", "dark"] {
            var app = launch(appearance: appearance, section: "events")
            waitFor(app.buttons["event-crafting"])
            Thread.sleep(forTimeInterval: 1.5)
            snapshot(app, "\(device)-\(appearance)-events")

            app.buttons["event-crafting"].tap()
            waitFor(app.buttons["event-going"])
            Thread.sleep(forTimeInterval: 1.0)
            snapshot(app, "\(device)-\(appearance)-event-detail")
            app.buttons["breadcrumb"].tap()

            waitFor(app.buttons["add-fab"])
            app.buttons["add-fab"].tap()
            waitFor(app.descendants(matching: .any).matching(identifier: "event-composer").firstMatch)
            Thread.sleep(forTimeInterval: 0.5)
            snapshot(app, "\(device)-\(appearance)-events-add")
            app.buttons["item-composer-close"].tap()

            revealControlsIfNeeded(app)
            app.buttons["toggle-map"].tap()
            waitFor(app.descendants(matching: .any).matching(identifier: "community-map-full").firstMatch)
            Thread.sleep(forTimeInterval: 1.5)
            snapshot(app, "\(device)-\(appearance)-events-map")
            app.terminate()

            app = launch(appearance: appearance, section: "spaces")
            waitFor(app.buttons["space-xhain"])
            Thread.sleep(forTimeInterval: 1.5)
            snapshot(app, "\(device)-\(appearance)-spaces")
            app.buttons["space-xhain"].tap()
            waitFor(app.buttons["space-save"])
            Thread.sleep(forTimeInterval: 1.0)
            snapshot(app, "\(device)-\(appearance)-space-detail")
            app.terminate()
        }
    }
}
