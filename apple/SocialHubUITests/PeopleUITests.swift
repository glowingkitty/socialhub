// People UI tests: the grid opens a person, the map button shows the People map, and
// the filter panel's search narrows the grid. Named screenshots match the web reference
// states in frontend/scripts/apple-reference.mjs: people, people-map, people-filter.
//
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
//
// Web counterparts: frontend/src/lib/pages/PeoplePage.tsx, frontend/tests (People flows)
import XCTest

final class PeopleUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func card(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.buttons["person-\(id)"]
    }

    func testGridOpensPersonAndReturns() {
        let app = launch()
        let mapControl = app.buttons["toggle-map"]
        let filterControl = app.buttons["open-filter"]
        waitFor(card(app, "lena"))
        waitFor(mapControl)
        waitFor(filterControl)
        XCTAssertFalse(app.buttons["toggle-grid"].exists)
        XCTAssertEqual(card(app, "lena").frame.width, card(app, "lena").frame.height, accuracy: 1)
        XCTAssertLessThan(mapControl.frame.maxY, filterControl.frame.minY)
        card(app, "lena").tap()
        waitFor(app.buttons["breadcrumb"])
        app.buttons["breadcrumb"].tap()
        waitFor(card(app, "lena"))
    }

    func testPinchChangesPeopleCardDensity() {
        #if os(iOS)
        let app = launch()
        let lena = card(app, "lena")
        waitFor(lena)
        let list = app.scrollViews["people-list"]
        for _ in 0..<4 where !lena.isHittable { list.swipeUp(velocity: .slow) }
        let regularWidth = lena.frame.width
        list.pinch(withScale: 0.6, velocity: -1)
        XCTAssertLessThan(lena.frame.width, regularWidth * 0.58)
        XCTAssertEqual(lena.frame.width, lena.frame.height, accuracy: 1)
        snapshot(app, "\(device)-light-people-compact")
        list.pinch(withScale: 1.6, velocity: 1)
        XCTAssertEqual(lena.frame.width, regularWidth, accuracy: 2)
        #endif
    }

    func testMapToggleShowsPeopleMap() {
        let app = launch()
        waitFor(app.buttons["toggle-map"])
        app.buttons["toggle-map"].tap()
        let map = app.descendants(matching: .any).matching(identifier: "people-map").firstMatch
        waitFor(map)
        XCTAssertFalse(card(app, "lena").exists)
        waitFor(app.buttons["map-zoom-out"])
        for _ in 0..<4 { app.buttons["map-zoom-out"].tap() }
        XCTAssertTrue(map.exists)
        snapshot(app, "\(device)-light-people-map")
        app.buttons["toggle-map"].tap()
        waitFor(card(app, "lena"))
    }

    func testCombinedPeopleSectionAndCurrentCityLayer() {
        let app = launch()
        // Default order (people-location.md): In town now first, people you've met who live here later.
        // Headings combine kicker and title ("Visiting Berlin, In town now").
        let inTown = NSPredicate(format: "label CONTAINS %@", "In town now")
        let heading = app.staticTexts.matching(inTown).firstMatch
        let list = app.scrollViews["people-list"]
        for _ in 0..<4 where !heading.isHittable { list.swipeUp(velocity: .slow) }
        waitFor(heading)
        XCTAssertEqual(app.staticTexts.matching(inTown).count, 1)
        XCTAssertFalse(app.staticTexts["Close friends nearby"].exists)
        let local = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "People you've met who live here")).firstMatch
        for _ in 0..<20 where !local.exists { list.swipeUp() }
        waitFor(local)
        snapshot(app, "\(device)-light-people-combined")

        app.buttons["toggle-map"].tap()
        let current = app.buttons["map-layer-current"]
        waitFor(current)
        XCTAssertEqual(current.value as? String, "Shown")
        waitFor(app.buttons["map-layer-home"])
        waitFor(app.buttons["map-layer-met"])
        snapshot(app, "\(device)-light-people-combined-map")

        current.tap()
        XCTAssertEqual(current.value as? String, "Hidden")
        XCTAssertEqual(app.buttons["map-layer-home"].value as? String, "Shown")
        XCTAssertEqual(app.buttons["map-layer-met"].value as? String, "Shown")
        snapshot(app, "\(device)-light-people-current-city-hidden")
    }

    /// docs/specs/people-map.md: where-we-met pins (handshake), the tap card with place and date,
    /// View profile, and the legend toggles (remembered). Screenshots: people-map-met, people-map-met-card.
    func testWhereWeMetPinsCardAndLegend() {
        let app = launch()
        waitFor(app.buttons["toggle-map"])
        app.buttons["toggle-map"].tap()
        let legend = app.descendants(matching: .any).matching(identifier: "people-map-legend").firstMatch
        waitFor(legend)
        let home = app.buttons["map-layer-home"], met = app.buttons["map-layer-met"]
        waitFor(home)
        waitFor(met)
        app.buttons["map-layer-current"].tap()
        let lena = app.buttons["map-pin-lena#met"]
        waitFor(lena)
        XCTAssertEqual(lena.label, "Lena, where you met")
        XCTAssertTrue(app.buttons["map-pin-marco"].exists, "Marco's home pin keeps its house")
        snapshot(app, "people-map-met")
        lena.tap()
        let card = app.descendants(matching: .any).matching(identifier: "met-card").firstMatch
        waitFor(card)
        XCTAssertTrue(card.staticTexts["You met at Neighbourhood Garden"].exists)
        snapshot(app, "people-map-met-card")
        app.buttons["met-card-open"].tap()
        waitFor(app.buttons["breadcrumb"])
        app.buttons["breadcrumb"].tap()
        waitFor(met)
        // Hide where-we-met pins: the handshake pins go, the house stays; remembered after a relaunch.
        met.tap()
        XCTAssertFalse(app.buttons["map-pin-lena#met"].waitForExistence(timeout: 1))
        XCTAssertTrue(app.buttons["map-pin-marco"].exists)
        app.terminate()
        let again = launch(extra: ["-SHKeepMapLayers"])
        waitFor(again.buttons["map-layer-met"])
        XCTAssertFalse(again.buttons["map-pin-lena#met"].exists)
        again.buttons["map-layer-met"].tap()
        waitFor(again.buttons["map-pin-lena#met"])
    }

    func testFilterPanelSearchNarrowsTheGrid() {
        let app = launch()
        waitFor(card(app, "marco"))
        app.buttons["open-filter"].tap()
        let panel = app.descendants(matching: .any).matching(identifier: "filter-panel").firstMatch
        waitFor(panel)
        XCTAssertFalse(app.buttons["people-view-list"].exists)
        XCTAssertFalse(app.buttons["people-view-grid"].exists)
        XCTAssertFalse(app.buttons["people-view-map"].exists)
        waitFor(app.buttons["people-filter-sort"])
        waitFor(app.buttons["people-filter-close"])
        let search = app.textFields["filter-search"]
        waitFor(search)
        search.tap()
        typeText(into: search, "Lena")
        XCTAssertEqual(search.value as? String, "Lena")
        app.buttons["filter-apply"].tap()
        XCTAssertTrue(panel.waitForNonExistence(timeout: 5))
        // The request cards above the results can fill a phone viewport. Reveal the lazy grid.
        let list = app.scrollViews["people-list"]
        for _ in 0..<4 where !card(app, "lena").isHittable { list.swipeUp() }
        waitFor(card(app, "lena"))
        XCTAssertTrue(card(app, "marco").waitForNonExistence(timeout: 5))
        let heading = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'People matching'")).firstMatch
        waitFor(heading)

        // Reset filters brings everyone back.
        app.buttons["open-filter"].tap()
        waitFor(panel)
        app.buttons["filter-reset"].tap()
        app.buttons["filter-close"].tap()
        waitFor(card(app, "marco"))
    }

    func testFilterSheetAndProfileSetupScroll() {
        let app = launch()
        app.buttons["open-filter"].tap()
        let panel = app.descendants(matching: .any).matching(identifier: "filter-panel").firstMatch
        waitFor(panel)
        let close = app.buttons["filter-close"]
        let heading = panel.staticTexts.matching(NSPredicate(format: "label ==[c] 'Filter people'")).firstMatch
        waitFor(heading)
        XCTAssertLessThan(heading.frame.maxX, close.frame.minX)
        XCTAssertTrue(close.isHittable)
        snapshot(app, "\(device)-light-people-filter")

        let scroller = app.scrollViews["people-filter-scroll"]
        let setupButton = app.buttons["people-setup-languages"]
        for _ in 0..<12 where !setupButton.isHittable { scroller.swipeUp() }
        XCTAssertTrue(setupButton.isHittable)
        XCTAssertTrue(app.buttons["filter-apply"].isHittable)
        setupButton.tap()
        let field = app.textFields["people-setup-languages"]
        waitFor(field)
        field.tap()
        typeText(into: field, "English")
        app.buttons["people-setup-private"].tap()
        app.buttons["people-setup-copy"].tap()
        XCTAssertEqual(field.value as? String, "English")
        snapshot(app, "\(device)-light-people-filter-setup")
        app.buttons["people-setup-save"].tap()
        waitFor(app.buttons["people-filter-language"])
        XCTAssertTrue(app.buttons["filter-apply"].isHittable)
    }

    func testCloseFriendsTabHidesOtherConnections() {
        let app = launch()
        app.buttons["open-filter"].tap()
        waitFor(app.buttons["people-filter-close"])
        app.buttons["people-filter-close"].tap()
        app.buttons["filter-apply"].tap()
        waitFor(card(app, "lena"))
        XCTAssertTrue(card(app, "christopher").waitForNonExistence(timeout: 5))
    }

    func testGuestSignupHeaderAndSyncCopy() {
        let normal = launch()
        XCTAssertFalse(normal.buttons["guest-signup"].exists)
        normal.terminate()

        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, extra: ["-SHGuestPreview"])
            let signup = app.buttons["guest-signup"]
            waitFor(signup)
            waitFor(card(app, "lena"))
            XCTAssertTrue(card(app, "lena").label.contains("dummy profile"))
            snapshot(app, "\(device)-\(appearance)-guest-people")
            signup.tap()
            waitFor(app.staticTexts["guest-signup-web-only"])
            snapshot(app, "\(device)-\(appearance)-guest-signup")
            app.terminate()

            let withData = launch(appearance: appearance, extra: ["-SHGuestPreview", "-SHGuestDataPreview"])
            waitFor(withData.buttons["guest-signup"])
            XCTAssertEqual(withData.buttons["guest-signup"].label, "Sign up to sync")
            snapshot(withData, "\(device)-\(appearance)-guest-sync")
            withData.terminate()
        }
    }

    /// Named screenshots for the web comparison (light and dark).
    func testPeopleScreenshots() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance)
            waitFor(card(app, "lena"))
            Thread.sleep(forTimeInterval: 0.8)
            snapshot(app, "\(device)-\(appearance)-people")

            app.buttons["toggle-map"].tap()
            waitFor(app.descendants(matching: .any).matching(identifier: "people-map").firstMatch)
            // Let map tiles load.
            Thread.sleep(forTimeInterval: 2.5)
            snapshot(app, "\(device)-\(appearance)-people-map")

            app.buttons["toggle-map"].tap()
            waitFor(card(app, "lena"))
            app.buttons["open-filter"].tap()
            waitFor(app.descendants(matching: .any).matching(identifier: "filter-panel").firstMatch)
            Thread.sleep(forTimeInterval: 0.6)
            snapshot(app, "\(device)-\(appearance)-people-filter")
            app.terminate()
        }
    }

    /// The Connections filters lead with the audience icons (people = Connected people, star =
    /// Close friends), the same set the Posts filters use (web PeoplePage / PostsPage tabs).
    func testPeopleAndPostsFiltersUseTheAudienceIcons() {
        let app = launch(section: "people")
        app.buttons.matching(identifier: "open-filter").firstMatch.tap()
        waitFor(app.buttons["people-filter-close"])
        XCTAssertEqual(app.buttons["people-filter-close"].value as? String, "glyph:star")
        XCTAssertEqual(app.buttons["people-filter-met"].value as? String, "glyph:people")
        XCTAssertFalse((app.buttons["people-filter-all"].value as? String ?? "").hasPrefix("glyph:"))
        app.terminate()
        let posts = launch(section: "posts")
        posts.buttons.matching(identifier: "open-filter").firstMatch.tap()
        waitFor(posts.buttons["post-filter-close"])
        XCTAssertEqual(posts.buttons["post-filter-close"].value as? String, "glyph:star")
        XCTAssertEqual(posts.buttons["post-filter-met"].value as? String, "glyph:people")
    }
}
