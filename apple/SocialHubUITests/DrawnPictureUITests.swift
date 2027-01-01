// The picture step without a photo (docs/specs/drawn-pictures.md), like the web's
// tests/components/drawn-picture-picker.spec.ts.
import XCTest
#if os(iOS)
import UIKit
#endif

final class DrawnPictureUITests: XCTestCase {
    private func launch(_ variant: String, appearance: String = "light") -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHSeed", "apple-reference",
                               "-SHAppearance", appearance, "-SHSection", "chats", "-SHDrawnPicturePreview", variant]
        app.launch()
        XCTAssertTrue(app.buttons["drawn-use"].waitForExistence(timeout: 15))
        return app
    }

    func testAnAnimalIsOfferedAndOthersCanBeShown() {
        let app = launch("things")
        XCTAssertEqual(app.staticTexts["drawn-title"].label, "You’re the owl")
        let before = app.buttons["drawn-offer-1"].label
        activate(app.buttons["drawn-offer-1"])
        XCTAssertTrue(app.buttons["drawn-offer-1"].isSelected)
        snapshot(app, "things-light")
        activate(app.buttons["drawn-others"])
        XCTAssertNotEqual(app.buttons["drawn-offer-1"].label, before)
        activate(app.buttons["drawn-use"])
        XCTAssertTrue(app.staticTexts["drawn-last"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.staticTexts["drawn-last"].label, "use " + before)
    }

    func testNoPersonIsChosenUntilSomeoneTapsOne() {
        let app = launch("things")
        activate(app.buttons["drawn-tab-people"])
        XCTAssertEqual(app.staticTexts["drawn-title"].label, "Choose a person")
        XCTAssertTrue(app.staticTexts["It doesn’t have to look like you."].exists)
        for index in 0..<4 { XCTAssertFalse(app.buttons["drawn-offer-\(index)"].isSelected) }
        XCTAssertFalse(app.buttons["drawn-use"].isEnabled)
        XCTAssertFalse(app.buttons["drawn-change"].isEnabled)
        activate(app.buttons["drawn-offer-0"])
        XCTAssertTrue(app.buttons["drawn-use"].isEnabled)
    }

    func testAPersonCanBeChanged() {
        let app = launch("person")
        snapshot(app, "person-light")
        activate(app.buttons["drawn-change"])
        XCTAssertTrue(app.buttons["drawn-done"].waitForExistence(timeout: 5))
        snapshot(app, "editor-light")
        activate(app.buttons["drawn-part-glasses"])
        XCTAssertTrue(app.buttons["drawn-part-glasses"].isSelected)
        activate(app.buttons["drawn-done"])
        XCTAssertTrue(app.buttons["drawn-use"].waitForExistence(timeout: 5))
        activate(app.buttons["drawn-use"])
        XCTAssertTrue(app.staticTexts["drawn-last"].label.contains("glasses"))
    }

    func testWhenSavingFailsItSaysSo() {
        let app = launch("failed", appearance: "dark")
        snapshot(app, "things-dark")
        activate(app.buttons["drawn-use"])
        XCTAssertTrue(app.staticTexts["drawn-failed"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["drawn-use"].isEnabled)
    }

    /// In Lockdown mode the own profile offers the drawings; the chosen one is the picture at once.
    func testTheProfileOffersADrawingInLockdownMode() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHSeed", "apple-reference", "-SHAppearance", "light",
                               "-SHSection", "people", "-SHLockdownOn"]
        app.launch()
        let profile = app.buttons["my-profile"].firstMatch
        XCTAssertTrue(profile.waitForExistence(timeout: 15))
        activate(profile)
        let change = app.buttons["profile-change-pictures"].firstMatch
        XCTAssertTrue(change.waitForExistence(timeout: 10))
        activate(change)
        XCTAssertTrue(app.buttons["drawn-use"].waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["drawn-lockdown"].exists, "Lockdown is on already")
        snapshot(app, "profile-choosing")
        activate(app.buttons["drawn-use"])
        XCTAssertTrue(app.buttons["drawn-use"].waitForNonExistence(timeout: 10))
        XCTAssertTrue(app.descendants(matching: .any)["profile-generated-avatar"].firstMatch.waitForExistence(timeout: 5))
        snapshot(app, "profile-chosen")
    }

    private func activate(_ element: XCUIElement) {
        #if os(macOS)
        element.click()
        #else
        element.tap()
        #endif
    }

    private func snapshot(_ app: XCUIApplication, _ state: String) {
        #if os(macOS)
        let device = "mac"
        let screenshot = app.windows.firstMatch.screenshot()
        #else
        let device = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        let screenshot = app.screenshot()
        #endif
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "\(device)-drawn-picture-\(state)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
