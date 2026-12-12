// Floating view options in section lists and profile tabs. Run on Marco’s Mac.
// Web counterpart: frontend/src/lib/components/ViewControls.tsx.
import XCTest

final class ViewOptionsUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func dragContent(_ scroll: XCUIElement, by distance: CGFloat, at y: CGFloat = 0.47) {
        waitFor(scroll)
        let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: 0.65, dy: y))
        let end = start.withOffset(CGVector(dx: 0, dy: -distance))
        start.press(forDuration: 0.06, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.22)
    }

    private func openLena(_ app: XCUIApplication) -> XCUIElement {
        let lena = app.buttons["person-lena"]
        waitFor(lena)
        lena.tap()
        let profile = app.scrollViews["person-profile"]
        waitFor(profile)
        return profile
    }

    func testPostsControlsCollapseOnScrollInBothDirections() {
        let app = launch(section: "posts")
        let list = app.scrollViews["posts-list"]
        let filter = app.buttons["open-filter"]
        let map = app.buttons["toggle-map"]
        let grid = app.buttons["toggle-grid"]
        let options = app.buttons["show-controls"]
        waitFor(grid)
        XCTAssertFalse(options.exists)
        let filterFrame = filter.frame
        let add = app.buttons["add-fab"]
        let addFrame = add.frame
        let tabs = app.buttons["tab-posts"]
        let menu = app.buttons["open-menu"]
        let share = app.buttons["share-profile"]
        let profile = app.buttons["my-profile"]

        dragContent(list, by: 120)
        waitFor(options)
        XCTAssertEqual(options.label, "Show controls")
        XCTAssertFalse(filter.exists)
        XCTAssertFalse(map.exists)
        XCTAssertFalse(grid.exists)
        XCTAssertFalse(tabs.exists)
        XCTAssertFalse(menu.exists)
        XCTAssertFalse(share.exists)
        XCTAssertFalse(profile.exists)
        XCTAssertTrue(add.isHittable)
        XCTAssertLessThan(options.frame.maxX, add.frame.minX)
        XCTAssertGreaterThan(add.frame.minY, addFrame.minY)
        XCTAssertEqual(options.frame.minX, filterFrame.minX, accuracy: 1)
        XCTAssertGreaterThan(options.frame.minY, filterFrame.minY)

        dragContent(list, by: -34)
        XCTAssertTrue(options.isHittable)
        XCTAssertFalse(tabs.exists)
        XCTAssertFalse(menu.exists)

        options.tap()
        waitFor(filter)
        waitFor(map)
        waitFor(grid)
        waitFor(tabs)
        waitFor(menu)
        waitFor(share)
        waitFor(profile)
        XCTAssertEqual(add.frame.minY, addFrame.minY, accuracy: 2)
        XCTAssertFalse(options.exists)
        dragContent(list, by: -54)
        waitFor(options)
        options.tap()
        waitFor(grid)
        grid.tap()
        waitFor(app.scrollViews["posts-grid"])
    }

    func testPeopleEventsAndSpacesUseTheSameFloatingOptions() {
        for section in ["people", "events", "spaces"] {
            let app = launch(section: section)
            let map = app.buttons["toggle-map"]
            waitFor(map)
            dragContent(app.scrollViews["\(section)-list"], by: 72, at: 0.72)
            let options = app.buttons["show-controls"]
            waitFor(options)
            XCTAssertFalse(map.exists, section)
            options.tap()
            waitFor(map)
            waitFor(app.buttons["open-filter"])
            app.terminate()
        }
    }

    func testProfilePostsAndEventsCollapseTheirOwnOptions() {
        let app = launch()
        let profile = openLena(app)
        let grid = app.buttons["toggle-grid"]
        let options = app.buttons["show-controls"]
        waitFor(grid)
        grid.tap()
        waitFor(app.descendants(matching: .any)["profile-posts-list"])

        dragContent(profile, by: 72)
        waitFor(options)
        XCTAssertFalse(grid.exists)
        XCTAssertFalse(app.buttons["open-menu"].exists)
        options.tap()
        waitFor(grid)
        dragContent(profile, by: -55)
        waitFor(options)
        options.tap()
        waitFor(app.buttons["open-menu"])

        let tabs = app.descendants(matching: .any)["profile-tabs"].firstMatch
        let events = app.buttons["profile-tab-Events"]
        waitFor(tabs)
        if !events.isHittable { tabs.swipeLeft() }
        events.tap()
        waitFor(app.buttons["toggle-map"])
        XCTAssertFalse(options.exists)
        dragContent(profile, by: 72, at: 0.33)
        waitFor(options)
        XCTAssertFalse(app.buttons["toggle-map"].exists)
        options.tap()
        waitFor(app.buttons["toggle-map"])
        XCTAssertFalse(grid.exists)
    }

    func testSplitPaneScrollDoesNotCollapseTheOtherStack() throws {
        try XCTSkipIf(device != "ipad", "The split pane needs an iPad in landscape.")
        let precedingOrientation = XCUIDevice.shared.orientation
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = precedingOrientation }

        let app = launch()
        let profile = openLena(app)
        let grid = app.buttons["toggle-grid"]
        waitFor(grid)
        XCTAssertGreaterThanOrEqual(app.frame.width, 900)
        grid.tap()
        waitFor(app.descendants(matching: .any)["profile-posts-list"])

        let mainList = app.scrollViews["people-list"]
        dragContent(mainList, by: 72)
        let options = app.buttons["show-controls"]
        waitFor(options)
        XCTAssertLessThan(options.frame.midX, profile.frame.minX)
        XCTAssertTrue(grid.isHittable)
        XCTAssertTrue(app.buttons["open-menu"].isHittable)
        XCTAssertTrue(app.buttons["tab-people"].isHittable)
        options.tap()
        waitFor(app.buttons["open-filter"].firstMatch)

        dragContent(profile, by: 72)
        waitFor(options)
        XCTAssertGreaterThan(options.frame.midX, profile.frame.minX)
        XCTAssertFalse(grid.exists)
        XCTAssertTrue(app.buttons["open-filter"].firstMatch.isHittable)
        XCTAssertTrue(app.buttons["open-menu"].isHittable)
        XCTAssertTrue(app.buttons["tab-people"].isHittable)
    }

    func testLandscapeBottomRowAndTouchRestore() throws {
        try XCTSkipIf(device != "ipad", "The wide touch layout needs a landscape iPad.")
        let precedingOrientation = XCUIDevice.shared.orientation
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = precedingOrientation }

        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts")
            let posts = app.buttons["tab-posts"]
            let filter = app.buttons["open-filter"]
            let map = app.buttons["toggle-map"]
            let grid = app.buttons["toggle-grid"]
            let plus = app.buttons["add-fab"]
            let restore = app.buttons["show-controls"]
            waitFor(grid)
            XCTAssertGreaterThanOrEqual(app.frame.width, 900)
            let row = posts.frame.midY
            let viewport = app.frame
            let edge: CGFloat = 24
            XCTAssertEqual(grid.frame.minX, viewport.minX + edge, accuracy: 2)
            XCTAssertEqual(plus.frame.maxX, viewport.maxX - edge, accuracy: 2)
            for button in [filter, map, grid, plus] {
                XCTAssertEqual(button.frame.midY, row, accuracy: 1)
            }
            XCTAssertLessThan(filter.frame.maxX, app.buttons["tab-people"].frame.minX)
            XCTAssertLessThan(app.buttons["tab-chats"].frame.maxX, plus.frame.minX)
            snapshot(app, "ipad-landscape-\(appearance)-wide-posts-controls")

            let list = app.scrollViews["posts-list"]
            dragContent(list, by: 72)
            waitFor(restore)
            XCTAssertFalse(posts.exists)
            XCTAssertEqual(restore.frame.midY, row, accuracy: 1)
            XCTAssertEqual(plus.frame.midY, row, accuracy: 1)
            snapshot(app, "ipad-landscape-\(appearance)-wide-posts-controls-collapsed")
            dragContent(list, by: -30)
            XCTAssertTrue(restore.isHittable)
            restore.tap()
            waitFor(posts)

            app.buttons["tab-people"].tap()
            let profile = openLena(app)
            let mainFilter = app.buttons.matching(identifier: "open-filter").firstMatch
            XCTAssertLessThan(mainFilter.frame.maxX, app.buttons["tab-people"].frame.minX)
            XCTAssertLessThan(app.buttons["tab-chats"].frame.maxX, plus.frame.minX)
            XCTAssertEqual(plus.frame.maxX, profile.frame.minX - 24, accuracy: 2)
            XCTAssertEqual(plus.frame.midY, app.buttons["tab-people"].frame.midY, accuracy: 1)
            snapshot(app, "ipad-landscape-\(appearance)-wide-person-controls")
            app.terminate()
        }
    }

    func testDetailScrollMovesBreadcrumbAndShowsRestoreControl() {
        let app = launch(section: "events")
        let detail = openEventDetail(app)
        let breadcrumb = app.buttons["breadcrumb"]
        let menu = app.buttons["open-menu"]
        let options = app.buttons["show-controls"]
        let originalTop = breadcrumb.frame.minY

        dragContent(detail, by: 72)
        waitFor(options)
        XCTAssertFalse(menu.exists)
        XCTAssertTrue(breadcrumb.isHittable)
        XCTAssertLessThan(breadcrumb.frame.minY, originalTop - 28)
        XCTAssertFalse(app.buttons["toggle-grid"].exists)
        XCTAssertFalse(app.buttons["toggle-map"].exists)
        options.tap()
        waitFor(menu)
        XCTAssertEqual(breadcrumb.frame.minY, originalTop, accuracy: 2)
    }

    func testComposerPlusRestoresControlsAndFocusesTheField() {
        let app = launch(section: "posts")
        dragContent(app.scrollViews["posts-list"], by: 72)
        waitFor(app.buttons["show-controls"])
        app.buttons["add-fab"].tap()
        let field = app.descendants(matching: .any).matching(identifier: "post-text-input").firstMatch
        waitFor(field)
        expectation(for: NSPredicate(format: "hasKeyboardFocus == true"), evaluatedWith: field)
        waitForExpectations(timeout: 5)
        waitFor(app.buttons["open-menu"])
        waitFor(app.buttons["tab-posts"])
        waitFor(app.buttons["toggle-grid"])
        XCTAssertFalse(app.buttons["show-controls"].exists)
    }

    private func openEventDetail(_ app: XCUIApplication) -> XCUIElement {
        let event = app.buttons["event-crafting"]
        waitFor(event)
        event.tap()
        let detail = app.descendants(matching: .any)["event-detail"]
        waitFor(detail)
        return detail
    }

    func testViewOptionsScreenshots() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "posts")
            dragContent(app.scrollViews["posts-list"], by: 72)
            waitFor(app.buttons["show-controls"])
            snapshot(app, "\(device)-\(appearance)-posts-controls-collapsed")
            app.terminate()

            let postsApp = launch(appearance: appearance)
            let posts = openLena(postsApp)
            postsApp.buttons["toggle-grid"].tap()
            waitFor(postsApp.descendants(matching: .any)["profile-posts-list"])
            dragContent(posts, by: 72)
            waitFor(postsApp.buttons["show-controls"])
            snapshot(postsApp, "\(device)-\(appearance)-person-posts-controls-collapsed")
            postsApp.terminate()

            let eventsApp = launch(appearance: appearance)
            let events = openLena(eventsApp)
            let tab = eventsApp.buttons["profile-tab-Events"]
            if !tab.isHittable { eventsApp.descendants(matching: .any)["profile-tabs"].firstMatch.swipeLeft() }
            tab.tap()
            waitFor(eventsApp.buttons["toggle-map"])
            dragContent(events, by: 72, at: 0.33)
            waitFor(eventsApp.buttons["show-controls"])
            snapshot(eventsApp, "\(device)-\(appearance)-person-events-controls-collapsed")
            eventsApp.terminate()

            let detailApp = launch(appearance: appearance, section: "events")
            dragContent(openEventDetail(detailApp), by: 72)
            waitFor(detailApp.buttons["show-controls"])
            snapshot(detailApp, "\(device)-\(appearance)-event-detail-controls-hidden")
            detailApp.terminate()
        }
    }
}
