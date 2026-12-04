import XCTest

final class WatchNavigationTests: XCTestCase {
    func testFreshInstallShowsIndependentPairing() {
        let app = XCUIApplication()
        app.launchArguments = ["-SHWatchUITest", "-SHWatchPairingPreview"]
        app.launch()
        XCTAssertTrue(app.buttons["watch-link-device"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["watch-section-menu"].exists)
        let proof = XCTAttachment(screenshot: app.screenshot())
        proof.name = "watch-link-device"
        proof.lifetime = .keepAlways
        add(proof)
    }

    func testTabsAndAnOfflineChatOpen() {
        let app = XCUIApplication()
        app.launchArguments = ["-SHWatchUITest"]
        app.launch()
        XCTAssertTrue(app.staticTexts["Lena"].waitForExistence(timeout: 10))
        let menu = app.buttons["watch-section-menu"].firstMatch
        for section in ["people", "posts", "events", "spaces", "chats"] {
            menu.tap()
            let choice = app.buttons["watch-tab-\(section)"].firstMatch
            if !choice.isHittable { app.swipeUp() }
            XCTAssertTrue(choice.waitForExistence(timeout: 5))
            choice.tap()
            XCTAssertTrue(app.staticTexts[section == "chats" ? "Lena" : section.capitalized].firstMatch.exists)
        }
        app.staticTexts["Lena"].tap()
        XCTAssertTrue(app.staticTexts["This chat hasn’t synced to your watch."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Send message"].isEnabled)
        let proof = XCTAttachment(screenshot: app.screenshot())
        proof.name = "watch-offline-chat"
        proof.lifetime = .keepAlways
        add(proof)
    }
}
