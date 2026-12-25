// Web counterparts: frontend/tests/flows/media-grid-layout.spec.ts and posts-map-recovery.spec.ts.
import XCTest

final class MediaGridUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func snapshot(_ window: XCUIElement, _ name: String) {
        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testPostsAndProfileGridsAndReopenedMap() {
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHSeed", "apple-reference",
                                   "-SHAppearance", appearance, "-SHSection", "posts",
                                   "-ApplePersistenceIgnoreState", "YES"]
            app.launchWithWindow()
            let window = app.windows.firstMatch
            XCTAssertTrue(window.waitForExistence(timeout: 10))
            let gridToggle = app.buttons["toggle-grid"].firstMatch
            let mapToggle = app.buttons["toggle-map"].firstMatch
            XCTAssertTrue(gridToggle.waitForExistence(timeout: 5))
            gridToggle.click()
            let tile = app.buttons["post-tile-craft-night"]
            XCTAssertTrue(tile.waitForExistence(timeout: 5))
            let width = min(window.frame.width - 28, 1280)
            XCTAssertEqual(tile.frame.width, (width - 24) / 3, accuracy: 2)
            XCTAssertEqual(tile.frame.height, tile.frame.width, accuracy: 1)
            snapshot(window, "mac-\(appearance)-posts-grid")

            for _ in 0..<2 {
                mapToggle.click()
                let map = app.descendants(matching: .any)["posts-map"].firstMatch
                XCTAssertTrue(map.waitForExistence(timeout: 5))
                XCTAssertTrue(app.buttons["map-cluster"].firstMatch.waitForExistence(timeout: 5))
                mapToggle.click()
                XCTAssertTrue(tile.waitForExistence(timeout: 5))
            }
            mapToggle.click()
            XCTAssertTrue(app.buttons["map-cluster"].firstMatch.waitForExistence(timeout: 5))
            snapshot(window, "mac-\(appearance)-posts-map-reopened")
            mapToggle.click()

            app.buttons["tab-people"].click()
            let lena = app.buttons["person-lena"]
            XCTAssertTrue(lena.waitForExistence(timeout: 5))
            lena.click()
            let profile = app.scrollViews["person-profile"]
            XCTAssertTrue(profile.waitForExistence(timeout: 5))
            let profileTile = app.buttons["post-tile-drawing"]
            XCTAssertTrue(profileTile.waitForExistence(timeout: 5))
            let profileWidth = min(profile.frame.width - 28, 1280)
            let columns: CGFloat = profileWidth >= 768 ? 3 : 2
            XCTAssertEqual(profileTile.frame.width, (profileWidth - (columns - 1) * 12) / columns, accuracy: 2)
            XCTAssertEqual(profileTile.frame.height, profileTile.frame.width, accuracy: 1)
            snapshot(window, "mac-\(appearance)-person-posts-grid")
            app.buttons["toggle-grid"].firstMatch.click()
            let profileCard = profile.descendants(matching: .any)["post-drawing"].firstMatch
            XCTAssertTrue(profileCard.waitForExistence(timeout: 5))
            XCTAssertEqual(profileCard.frame.width, min(profileWidth, 720), accuracy: 2)
            snapshot(window, "mac-\(appearance)-person-posts-list")
            app.terminate()
        }
    }
}
