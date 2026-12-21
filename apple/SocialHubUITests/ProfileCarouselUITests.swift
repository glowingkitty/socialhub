import XCTest

final class ProfileCarouselUITests: XCTestCase {
    func testPersonProfileCentresSelectedTabsWithoutFloatingViewControls() {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHAppearance", "light",
                               "-SHSeed", "apple-reference", "-SHSection", "people", "-SHOpenPerson", "marco"]
        app.launch()
#if os(macOS)
        app.activate()
        if !app.windows.firstMatch.exists {
            app.typeKey("n", modifierFlags: .command)
        }
#endif
        let profile = app.scrollViews["person-profile"].firstMatch
        guard profile.waitForExistence(timeout: 20) else {
            XCTFail("The person profile did not open")
            return
        }
        let posts = app.buttons["profile-tab-Posts"].firstMatch
        for _ in 0..<4 where !posts.isHittable {
#if os(macOS)
            profile.scroll(byDeltaX: 0, deltaY: -160)
#else
            profile.swipeUp()
#endif
        }
        assertCentered(posts, in: profile)
        assertNoViewButtons(app, in: profile)
        snapshot(app, "profile-carousel-posts")

        let windowWidth = app.windows.firstMatch.frame.width
        let wide = max(windowWidth, profile.frame.width) >= 900 || profile.frame.minX - app.frame.minX > 200
        let mutuals = app.buttons["profile-tab-We both have met"].firstMatch
        let second = app.buttons[wide ? "profile-tab-Events" : "profile-tab-About me"].firstMatch
        select(second)
        let middle = wide ? app.buttons["profile-tab-Projects"].firstMatch
                          : (mutuals.exists ? mutuals : app.buttons["profile-tab-Events"].firstMatch)
        select(middle)
        assertCentered(middle, in: profile)
        assertNoViewButtons(app, in: profile)
        snapshot(app, "profile-carousel-middle")
    }

    private func select(_ tab: XCUIElement) {
        XCTAssertTrue(tab.waitForExistence(timeout: 10))
#if os(macOS)
        tab.click()
#else
        tab.tap()
#endif
    }

    private func assertCentered(_ tab: XCUIElement, in profile: XCUIElement,
                                file: StaticString = #filePath, line: UInt = #line) {
        let centered = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            tab.exists && tab.isSelected && abs(tab.frame.midX - profile.frame.midX) <= 4
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [centered], timeout: 8), .completed,
                       "Expected \(tab.identifier) to be selected and within 4 pt of the profile centre",
                       file: file, line: line)
    }

    private func assertNoViewButtons(_ app: XCUIApplication, in profile: XCUIElement,
                                     file: StaticString = #filePath, line: UInt = #line) {
        let frame = profile.frame
        for id in ["toggle-grid", "toggle-map", "open-filter"] {
            let buttons = app.buttons.matching(identifier: id).allElementsBoundByIndex
            XCTAssertFalse(buttons.contains { button in
                button.isHittable && frame.contains(CGPoint(x: button.frame.midX, y: button.frame.midY))
            }, "Unexpected profile control \(id)", file: file, line: line)
        }
    }

    private func snapshot(_ app: XCUIApplication, _ name: String) {
#if os(macOS)
        let device = "mac"
#else
        let device = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
#endif
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "\(device)-light-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
