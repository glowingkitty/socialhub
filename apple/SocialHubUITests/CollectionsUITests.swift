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
            XCTAssertEqual(grid.label, "Show list")
            grid.tap()
            waitFor(person)
            XCTAssertGreaterThan(person.frame.width, personFrame.width)
            XCTAssertEqual(grid.label, "Show grid")
            grid.tap()
            snapshot(app, "ipad-landscape-\(appearance)-wide-people-collection")

            app.buttons["tab-posts"].tap()
            grid.tap()
            let tile = app.buttons["post-tile-demo-post-balcony-morning"]
            waitFor(tile)
            XCTAssertEqual(tile.frame.width, personFrame.width, accuracy: 1)
            XCTAssertEqual(tile.frame.height, personFrame.height, accuracy: 1)
            snapshot(app, "ipad-landscape-\(appearance)-wide-posts-collection")

            for (section, mapID) in [("events", "community-map-full"), ("spaces", "community-map-full"),
                                     ("people", "people-map"), ("posts", "posts-map")] {
                app.buttons["tab-\(section)"].tap()
                let map = app.buttons["toggle-map"]
                waitFor(map)
                if section == "events" || section == "spaces" {
                    XCTAssertFalse(grid.exists)
                    XCTAssertTrue(app.buttons["open-filter"].exists)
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
