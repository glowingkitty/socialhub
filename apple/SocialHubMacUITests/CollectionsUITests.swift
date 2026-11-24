// Web counterparts: frontend/tests/flows/shared-collections.spec.ts and wide-map-surfaces.spec.ts.
import XCTest

final class CollectionsUITests: XCTestCase {
    func testWideCollectionTilesPointerAndMaps() {
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-SHUITest", "-SHSeed", "apple-reference", "-SHAppearance", appearance,
                                   "-SHSection", "people", "-ApplePersistenceIgnoreState", "YES"]
            app.launch()
            let window = app.windows.firstMatch
            XCTAssertTrue(window.waitForExistence(timeout: 10))
            let person = app.buttons["person-lena"]
            XCTAssertTrue(person.waitForExistence(timeout: 5))
            let personFrame = person.frame
            person.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).hover()
            XCTAssertEqual(person.frame, personFrame)
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.02)).hover()
            snapshot(window, "mac-\(appearance)-wide-people-collection")

            app.buttons["tab-posts"].click()
            app.buttons["toggle-grid"].click()
            let tile = app.buttons["post-tile-demo-post-balcony-morning"]
            XCTAssertTrue(tile.waitForExistence(timeout: 5))
            XCTAssertEqual(tile.frame.width, personFrame.width, accuracy: 1)
            XCTAssertEqual(tile.frame.height, personFrame.height, accuracy: 1)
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

    private func snapshot(_ element: XCUIElement, _ name: String) {
        let attachment = XCTAttachment(screenshot: element.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
