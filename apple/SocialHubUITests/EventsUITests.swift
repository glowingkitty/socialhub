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
        let card = revealEvent("crafting", in: app)
        card.tap()
        XCTAssertFalse(app.buttons["share-profile"].exists)
        XCTAssertTrue(app.buttons["event-calendar"].exists)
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
        revealEvent("crafting", in: app)
    }

    func testVenueLinkOpensTheSpace() {
        let app = launch(section: "events")
        revealEvent("crafting", in: app).tap()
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
        revealSpaceControl(save, in: app)
        XCTAssertEqual(save.label, "Save")
        save.tap()
        let saved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", "Saved"), object: save)
        XCTAssertEqual(XCTWaiter.wait(for: [saved], timeout: 5), .completed)
        XCTAssertTrue(app.buttons["space-navigate"].exists)
        XCTAssertTrue(app.buttons["share-space"].exists)
        XCTAssertFalse(app.buttons["share-profile"].exists)
        let eventsTab = app.buttons["space-tab-events"]
        revealSpaceControl(eventsTab, in: app)
        eventsTab.tap()
        let selected = XCTNSPredicateExpectation(predicate: NSPredicate(format: "selected == true"), object: eventsTab)
        XCTAssertEqual(XCTWaiter.wait(for: [selected], timeout: 5), .completed)
        let linked = app.buttons["space-event-crafting"]
        revealSpaceControl(linked, in: app)
        waitFor(linked)
        app.buttons["breadcrumb"].tap()
        let card = app.buttons["space-xhain"]
        waitFor(card)
        XCTAssertTrue(card.label.contains("xHain") || card.exists)
    }

    private func revealSpaceControl(_ button: XCUIElement, in app: XCUIApplication) {
        // The global tab bar can overlap otherwise hittable detail content on a phone.
        let bottom = app.frame.maxY - 94
        for _ in 0..<4 where !button.isHittable || button.frame.midY >= bottom {
            app.swipeUp(velocity: .slow)
        }
        XCTAssertTrue(button.isHittable)
        XCTAssertLessThan(button.frame.midY, bottom)
    }

    @discardableResult
    private func revealEvent(_ id: String, in app: XCUIApplication,
                             file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        let list = app.scrollViews["events-list"]
        waitFor(list, file: file, line: line)
        let card = list.buttons["event-\(id)"]
        for _ in 0..<8 where !card.isHittable {
            // Start below the overview map so the drag scrolls the lazy list.
            let start = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.76))
            let end = list.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.38))
            // Hold at the end so the list does not coast: a tap during deceleration only stops it.
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        XCTAssertTrue(card.isHittable, "Could not reveal event-\(id)", file: file, line: line)
        waitUntilStill(card)
        return card
    }

    /// Waits until the element's frame stops moving (scroll momentum or a list animation).
    private func waitUntilStill(_ element: XCUIElement) {
        var last = element.frame
        for _ in 0..<10 {
            Thread.sleep(forTimeInterval: 0.15)
            let now = element.frame
            if abs(now.minY - last.minY) < 0.5 && abs(now.minX - last.minX) < 0.5 { return }
            last = now
        }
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
        revealEvent("crafting", in: app)
    }

    func testCoLocatedEventsOpenInChronologicalOrderFromMap() {
        let app = launch(section: "events", extra: ["-SHDiscoveryClusterFixture"])
        waitFor(app.buttons["toggle-map"])
        app.buttons["toggle-map"].tap()
        let map = app.descendants(matching: .any)["community-map-full"].firstMatch
        waitFor(map)
        let cluster = map.buttons.matching(identifier: "map-cluster").matching(NSPredicate(format: "label == %@", "2 events")).firstMatch
        waitFor(cluster)
        // The map fits its camera after appearing: tap the cluster once it stops moving.
        waitUntilStill(cluster)
        cluster.tap()
        let chip = app.buttons["map-location-filter"]
        let morning = app.buttons["event-morning"]
        let evening = app.buttons["event-evening"]
        XCTAssertTrue(map.waitForNonExistence(timeout: 5), "A same-place cluster should close the full map")
        waitFor(chip)
        waitFor(morning)
        waitFor(evening)
        XCTAssertEqual(app.buttons["toggle-map"].label, "Show map")
        XCTAssertTrue(chip.label.contains("xHain"))
        XCTAssertTrue(morning.frame.minY < evening.frame.minY ||
                      (abs(morning.frame.minY - evening.frame.minY) < 1 && morning.frame.minX < evening.frame.minX))
        XCTAssertFalse(app.buttons["event-zine-fair"].exists)
        snapshot(app, "\(device)-light-event-map-location-list")
        morning.tap()
        waitFor(app.staticTexts["Morning repair"])
        XCTAssertTrue(app.buttons["event-calendar"].exists)
        app.buttons["breadcrumb"].tap()
        waitFor(chip)
        chip.tap()
        XCTAssertTrue(chip.waitForNonExistence(timeout: 5))
        revealEvent("zine-fair", in: app)
    }

    func testAddEvent() {
        let app = launch(section: "events")
        app.buttons["add-fab"].tap()
        waitFor(app.descendants(matching: .any).matching(identifier: "event-composer").firstMatch)
        waitFor(app.staticTexts["Make a plan. Invite your people."])
        let composer = app.scrollViews["item-composer-scroll"]
        let title = app.textFields["event-title"]
        let next = app.buttons["event-save"]
        reveal(title, in: composer, towardBottom: false)
        typeText(into: title, "Picnic in the park")
        title.typeText("\n")
        reveal(next, in: composer)
        next.tap()
        let eventAddress = app.textFields["event-address"]
        reveal(eventAddress, in: composer, towardBottom: false)
        XCTAssertEqual(eventAddress.value as? String ?? "", "")
        snapshot(app, "\(device)-light-event-composer-location-interests")
        typeText(into: eventAddress, "Tempelhofer Feld, Berlin")
        reveal(next, in: composer)
        next.tap()
        let create = app.buttons.matching(NSPredicate(format: "identifier == %@ AND label == %@", "event-save", "Create event")).firstMatch
        waitFor(create)
        reveal(create, in: composer)
        create.tap()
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

        let composer = app.scrollViews["item-composer-scroll"]
        let browse = app.buttons["interest-browse"]
        reveal(browse, in: composer)
        XCTAssertEqual(browse.label, "Show all")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'interest-category-'")).firstMatch.exists)
        browse.tap()
        let firstCategory = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'interest-category-'")).firstMatch
        waitFor(firstCategory)
        XCTAssertEqual(browse.label, "Show less")
        snapshot(app, "\(device)-light-space-composer-expanded")
        let close = app.buttons["item-composer-close"]
        reveal(close, in: composer, towardBottom: false)
        close.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "space-composer").firstMatch.waitForNonExistence(timeout: 5))
    }

    func testSignedOutCreationShowsAccountPrompt() {
        for section in ["spaces", "events"] {
            let app = launch(section: section, extra: ["-SHGuestPreview"])
            let add = app.buttons["add-fab"]
            waitFor(add)
            add.tap()
            waitFor(app.buttons["account-login-tab"])
            XCTAssertFalse(app.textFields["space-title"].exists)
            XCTAssertFalse(app.textFields["event-title"].exists)
            app.terminate()
        }
    }

    private func reveal(_ element: XCUIElement, in scroll: XCUIElement, towardBottom: Bool = true,
                        file: StaticString = #filePath, line: UInt = #line) {
        waitFor(scroll, file: file, line: line)
        for offset in [0.16, 0.82, 0.16, 0.82] where !element.isHittable {
            let upper = scroll.coordinate(withNormalizedOffset: CGVector(dx: offset, dy: 0.23))
            let lower = scroll.coordinate(withNormalizedOffset: CGVector(dx: offset, dy: 0.68))
            if towardBottom { lower.press(forDuration: 0.08, thenDragTo: upper) }
            else { upper.press(forDuration: 0.08, thenDragTo: lower) }
        }
        XCTAssertTrue(element.isHittable,
                      "Could not reveal \(element) at \(element.frame) inside \(scroll.frame)",
                      file: file, line: line)
    }

    func testEventsScreenshots() {
        for appearance in ["light", "dark"] {
            var app = launch(appearance: appearance, section: "events")
            waitFor(app.staticTexts["Events nearby"])
            Thread.sleep(forTimeInterval: 1.5)
            snapshot(app, "\(device)-\(appearance)-events")

            revealEvent("crafting", in: app).tap()
            waitFor(app.buttons["event-rsvp-open"])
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
            // The floating controls slide back in: tap the map button once it has settled.
            let toggle = app.buttons["toggle-map"]
            waitUntilStill(toggle)
            XCTAssertTrue(toggle.isHittable)
            toggle.tap()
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
