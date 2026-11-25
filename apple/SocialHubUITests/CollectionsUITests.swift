// Web counterparts: frontend/tests/flows/shared-collections.spec.ts and wide-map-surfaces.spec.ts.
import XCTest

final class CollectionsUITests: SocialHubUITestCase {
    func testLandscapeCollectionTilesAndMaps() throws {
        try XCTSkipIf(device != "ipad", "This geometry case uses the landscape iPad.")
        let precedingOrientation = XCUIDevice.shared.orientation
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = precedingOrientation }

        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "people")
            let person = app.buttons["person-lena"]
            let grid = app.buttons["toggle-grid"]
            waitFor(person)
            let personFrame = person.frame
            XCTAssertEqual(personFrame.width, personFrame.height, accuracy: 1)
            XCTAssertFalse(grid.exists)
            let mapControl = app.buttons["toggle-map"]
            let filterControl = app.buttons["open-filter"]
            waitFor(mapControl)
            waitFor(filterControl)
            XCTAssertLessThan(mapControl.frame.maxX, filterControl.frame.minX)
            XCTAssertEqual(mapControl.frame.midY, app.buttons["tab-people"].frame.midY, accuracy: 2)
            XCTAssertEqual(filterControl.frame.midY, mapControl.frame.midY, accuracy: 2)
            snapshot(app, "ipad-landscape-\(appearance)-wide-people-collection")

            app.buttons["tab-posts"].tap()
            let card = app.descendants(matching: .any).matching(identifier: "post-craft-night").firstMatch
            waitFor(card)
            XCTAssertEqual(card.frame.width, 720, accuracy: 2)
            XCTAssertEqual(card.frame.midX, app.frame.midX, accuracy: 2)
            let corner = grid.frame
            snapshot(app, "ipad-landscape-\(appearance)-wide-posts-feed")
            grid.tap()
            let tile = app.buttons["post-tile-craft-night"]
            waitFor(tile)
            XCTAssertEqual(tile.frame.width, personFrame.width, accuracy: 1)
            XCTAssertEqual(tile.frame.height, personFrame.height, accuracy: 1)
            XCTAssertEqual(grid.frame, corner)
            snapshot(app, "ipad-landscape-\(appearance)-wide-posts-collection")

            for (section, mapID) in [("events", "community-map-full"), ("spaces", "community-map-full"),
                                     ("people", "people-map"), ("posts", "posts-map")] {
                app.buttons["tab-\(section)"].tap()
                let map = app.buttons["toggle-map"]
                waitFor(map)
                if section == "events" || section == "spaces" {
                    XCTAssertFalse(grid.exists)
                    XCTAssertTrue(app.buttons["open-filter"].exists)
                    let ids = section == "events"
                        ? ["event-crafting", "event-garden-afternoon", "event-drawing-circle"]
                        : ["space-xhain", "space-garden", "space-studio"]
                    let cards = ids.map { app.buttons[$0] }
                    for card in cards { waitFor(card) }
                    let left = cards[0].frame, right = cards[1].frame, last = cards[2].frame
                    XCTAssertEqual(right.minY, left.minY, accuracy: 2)
                    XCTAssertEqual(right.height, left.height, accuracy: 2)
                    XCTAssertEqual(right.minX - left.maxX, 12, accuracy: 2)
                    XCTAssertEqual(last.minY - left.maxY, 12, accuracy: 2)
                    XCTAssertEqual(last.minX, left.minX, accuracy: 2)
                    XCTAssertEqual(last.width, left.width, accuracy: 2)
                    snapshot(app, "ipad-landscape-\(appearance)-wide-\(section)-cards")
                }
                map.tap()
                let surface = app.descendants(matching: .any).matching(identifier: mapID).firstMatch
                waitFor(surface)
                XCTAssertEqual(surface.frame.width, app.frame.width, accuracy: 2)
                snapshot(app, "ipad-landscape-\(appearance)-wide-\(section)-map")
                map.tap()
            }
            app.terminate()
        }
    }
}
