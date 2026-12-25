// Web counterparts: frontend/tests/flows/shared-collections.spec.ts and wide-map-surfaces.spec.ts.
import XCTest

final class CollectionsUITests: XCTestCase {
    func testCommunityEventSourceHasNoHostControls() {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHSection", "events", "-SHAppearance", "light", "-SHCommunityListings"]
        app.launchWithWindow()
        let event = app.buttons["event-preview-community-event"]
        XCTAssertTrue(event.waitForExistence(timeout: 10))
        event.click()
        let source = app.descendants(matching: .any)["community-listing-source"].firstMatch
        XCTAssertTrue(source.waitForExistence(timeout: 5))
        XCTAssertEqual(source.label, "Source Community Workshop")
        XCTAssertFalse(app.buttons["event-going"].exists)
        XCTAssertFalse(app.buttons["event-edit"].exists)
        snapshot(app.windows.firstMatch, "mac-light-community-listing-source")
    }

    func testWideCollectionTilesPointerAndMaps() {
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHSeed", "apple-reference", "-SHAppearance", appearance,
                                   "-SHSection", "people", "-ApplePersistenceIgnoreState", "YES"]
            app.launchWithWindow()
            let window = app.windows.firstMatch
            XCTAssertTrue(window.waitForExistence(timeout: 10))
            let person = app.buttons["person-lena"]
            XCTAssertTrue(person.waitForExistence(timeout: 5))
            let personFrame = person.frame
            XCTAssertFalse(app.buttons["toggle-grid"].exists)
            let mapControl = app.buttons["toggle-map"]
            let filterControl = app.buttons["open-filter"]
            XCTAssertTrue(mapControl.waitForExistence(timeout: 5))
            XCTAssertTrue(filterControl.waitForExistence(timeout: 5))
            XCTAssertEqual(mapControl.frame.minX, window.frame.minX + 24, accuracy: 2)
            XCTAssertLessThan(mapControl.frame.maxX, filterControl.frame.minX)
            XCTAssertEqual(mapControl.frame.midY, app.buttons["tab-people"].frame.midY, accuracy: 2)
            XCTAssertEqual(filterControl.frame.midY, mapControl.frame.midY, accuracy: 2)
            person.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).hover()
            XCTAssertEqual(person.frame, personFrame)
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02)).hover()
            snapshot(window, "mac-\(appearance)-wide-people-collection")

            app.buttons["tab-posts"].click()
            let grid = app.buttons["toggle-grid"]
            let card = app.descendants(matching: .any)["post-craft-night"].firstMatch
            XCTAssertTrue(card.waitForExistence(timeout: 5))
            XCTAssertEqual(card.frame.width, 720, accuracy: 2)
            XCTAssertEqual(card.frame.midX, window.frame.midX, accuracy: 2)
            let corner = grid.frame
            snapshot(window, "mac-\(appearance)-wide-posts-feed")
            grid.click()
            let tile = app.buttons["post-tile-craft-night"]
            XCTAssertTrue(tile.waitForExistence(timeout: 5))
            XCTAssertEqual(tile.frame.width, personFrame.width, accuracy: 1)
            XCTAssertEqual(tile.frame.height, personFrame.height, accuracy: 1)
            XCTAssertEqual(grid.frame, corner)
            let tileFrame = tile.frame
            tile.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).hover()
            XCTAssertEqual(tile.frame, tileFrame)
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02)).hover()
            snapshot(window, "mac-\(appearance)-wide-posts-collection")

            for (section, mapID) in [("events", "community-map-full"), ("spaces", "community-map-full"),
                                     ("people", "people-map"), ("posts", "posts-map")] {
                app.buttons["tab-\(section)"].click()
                let map = app.buttons["toggle-map"]
                XCTAssertTrue(map.waitForExistence(timeout: 5))
                if section == "events" || section == "spaces" {
                    XCTAssertFalse(app.buttons["toggle-grid"].exists)
                    XCTAssertTrue(app.buttons["open-filter"].exists)
                    let ids = section == "events"
                        ? ["event-crafting", "event-garden-afternoon", "event-drawing-circle"]
                        : ["space-xhain", "space-garden", "space-studio"]
                    let cards = ids.map { app.buttons[$0] }
                    for card in cards { XCTAssertTrue(card.waitForExistence(timeout: 5)) }
                    let left = cards[0].frame, right = cards[1].frame, last = cards[2].frame
                    XCTAssertEqual(right.minY, left.minY, accuracy: 2)
                    XCTAssertEqual(right.height, left.height, accuracy: 2)
                    XCTAssertEqual(right.minX - left.maxX, 12, accuracy: 2)
                    XCTAssertEqual(last.minY - left.maxY, 12, accuracy: 2)
                    XCTAssertEqual(last.minX, left.minX, accuracy: 2)
                    XCTAssertEqual(last.width, left.width, accuracy: 2)
                    snapshot(window, "mac-\(appearance)-wide-\(section)-cards")
                }
                map.click()
                let surface = app.descendants(matching: .any).matching(identifier: mapID).firstMatch
                XCTAssertTrue(surface.waitForExistence(timeout: 5))
                XCTAssertEqual(surface.frame.width, window.frame.width, accuracy: 2)
                snapshot(window, "mac-\(appearance)-wide-\(section)-map")
                map.click()
            }
            app.terminate()
        }
    }

    func testPeopleCombinedSectionAndCurrentCityLayer() {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHSeed", "apple-reference",
                               "-SHAppearance", "light", "-SHSection", "people"]
        app.launchWithWindow()
        let heading = app.staticTexts["Close friends & people you met"]
        XCTAssertTrue(heading.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Close friends nearby"].exists)
        let window = app.windows.firstMatch
        snapshot(window, "mac-light-people-combined")

        app.buttons["toggle-map"].click()
        let current = app.buttons["map-layer-current"]
        XCTAssertTrue(current.waitForExistence(timeout: 5))
        XCTAssertEqual(current.value as? String, "Shown")
        snapshot(window, "mac-light-people-combined-map")
        current.click()
        XCTAssertEqual(current.value as? String, "Hidden")
        XCTAssertEqual(app.buttons["map-layer-home"].value as? String, "Shown")
        XCTAssertEqual(app.buttons["map-layer-met"].value as? String, "Shown")
        snapshot(window, "mac-light-people-current-city-hidden")
    }

    private func snapshot(_ element: XCUIElement, _ name: String) {
        let attachment = XCTAttachment(screenshot: element.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
