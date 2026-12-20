// The space page's tabs (About, Events, Communities, People met here), "Create event here" with
// the space preselected, and the shared share sheet (short link, QR code, recent chats) for a
// space, an event and a profile. Screenshot names match the web states in
// frontend/scripts/apple-reference.mjs: space-about-removal-link, space-events-explainer,
// space-communities-explainer, space-people-met, space-people-met-empty, share-sheet-space,
// share-sheet-event, share-sheet-profile. Written, not run on the Mac (owner rule, 28 Nov 2026).
import XCTest

final class SpaceShareUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func openSpace(_ app: XCUIApplication) {
        waitFor(app.staticTexts["Spaces nearby"])
        let space = app.buttons["space-xhain"]
        for _ in 0..<4 where !space.isHittable { app.scrollViews.firstMatch.swipeUp() }
        waitFor(space)
        space.tap()
        waitFor(app.buttons["space-save"])
    }

    private func openTab(_ app: XCUIApplication, _ name: String) {
        let tab = app.buttons["space-tab-\(name)"]
        for _ in 0..<4 where !tab.isHittable { app.scrollViews.firstMatch.swipeUp() }
        waitFor(tab)
        tab.tap()
    }

    func testTabsAreAboutEventsCommunitiesPeopleMet() {
        let app = launch(section: "spaces")
        openSpace(app)
        let names = ["about", "events", "communities", "met"].map { app.buttons["space-tab-\($0)"] }
        for tab in names { for _ in 0..<4 where !tab.exists { app.scrollViews.firstMatch.swipeUp() } }
        XCTAssertEqual(names.map(\.label), ["About", "Events", "Communities", "People met here"])
        for pair in zip(names, names.dropFirst()) { XCTAssertLessThan(pair.0.frame.minX, pair.1.frame.minX) }
    }

    func testRequestRemovalIsTheLastThingInAbout() {
        let app = launch(section: "spaces")
        openSpace(app)
        let request = app.buttons["catalog-request-removal"]
        // Not on the first screen; at the end of About, below the map.
        XCTAssertFalse(request.isHittable)
        for _ in 0..<8 where !request.isHittable { app.scrollViews.firstMatch.swipeUp() }
        waitFor(request)
        XCTAssertGreaterThan(request.frame.minY, app.descendants(matching: .any).matching(identifier: "community-map").firstMatch.frame.minY)
        snapshot(app, "\(device)-light-space-about-removal-link")
    }

    func testEventsTabExplainsAndCreatesAnEventHere() {
        let app = launch(section: "spaces")
        openSpace(app)
        openTab(app, "events")
        waitFor(app.descendants(matching: .any).matching(identifier: "space-events-explainer").firstMatch)
        snapshot(app, "\(device)-light-space-events-explainer")
        let create = app.buttons["space-create-event"]
        waitFor(create)
        create.tap()
        // The event composer opens with this space already chosen as the place.
        let composer = app.descendants(matching: .any).matching(identifier: "event-composer").firstMatch
        waitFor(composer)
        let title = app.textFields["event-title"]
        waitFor(title)
        title.tap()
        title.typeText("Open repair afternoon")
        // Step 2 (where): the place is this space, no search needed.
        app.buttons["event-save"].tap()
        waitFor(app.descendants(matching: .any).matching(identifier: "event-space-chosen").firstMatch)
    }

    func testCommunitiesTabExplainsTheFeature() {
        let app = launch(section: "spaces")
        openSpace(app)
        openTab(app, "communities")
        waitFor(app.descendants(matching: .any).matching(identifier: "space-communities-explainer").firstMatch)
        snapshot(app, "\(device)-light-space-communities-explainer")
    }

    func testPeopleMetHereIsAnEmptyStateWithNoMeetingsOrAListOfRows() {
        let app = launch(section: "spaces")
        openSpace(app)
        openTab(app, "met")
        waitFor(app.descendants(matching: .any).matching(identifier: "space-met").firstMatch)
        if app.staticTexts["space-met-empty"].exists {
            snapshot(app, "\(device)-light-space-people-met-empty")
        } else {
            waitFor(app.staticTexts["space-met-note"])
            snapshot(app, "\(device)-light-space-people-met")
        }
    }

    func testSpaceShareSheetShowsShortLinkQrAndRecentChats() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "spaces")
            openSpace(app)
            let share = app.buttons["share-space"]
            for _ in 0..<4 where !share.isHittable { app.scrollViews.firstMatch.swipeUp() }
            share.tap()
            let link = app.descendants(matching: .any).matching(identifier: "share-space-panel-link").firstMatch
            waitFor(link)
            let value = link.value as? String ?? ""
            // `<host>/s/<code>`, no scheme; never the long ?panel= link.
            XCTAssertNotNil(value.range(of: #"^[^/]+/s/[a-z0-9-]{3,15}$"#, options: .regularExpression), value)
            waitFor(app.buttons["share-space-panel-qr"])
            waitFor(app.buttons["share-space-panel-copy"])
            XCTAssertFalse(app.buttons["share-repost"].exists, "Repost and Quote are for posts only")
            snapshot(app, "\(device)-\(appearance)-share-sheet-space")
            app.buttons["share-space-panel-close"].tap()
            XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "share-space-panel").firstMatch.waitForNonExistence(timeout: 5))
            app.terminate()
        }
    }

    func testEventShareSheetUsesTheSameSheet() {
        let app = launch(section: "events")
        let card = app.buttons["event-crafting"]
        waitFor(card)
        card.tap()
        let share = app.buttons["share-event"]
        for _ in 0..<4 where !share.isHittable { app.scrollViews.firstMatch.swipeUp() }
        share.tap()
        waitFor(app.buttons["share-event-panel-qr"])
        waitFor(app.descendants(matching: .any).matching(identifier: "share-event-panel-link").firstMatch)
        snapshot(app, "\(device)-light-share-sheet-event")
    }
}
