import XCTest
#if os(iOS)
import UIKit
#endif

final class CommunityReviewUITests: XCTestCase {
    func testCommunityReviewDisclosureAndSave() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHSeed", "apple-reference",
                               "-SHAppearance", "light", "-SHSection", "chats", "-SHCommunityReviewPreview"]
        app.launchWithWindow()
        let local = app.buttons["community-review-tier-on_device_only"]
        XCTAssertTrue(local.waitForExistence(timeout: 10))
        let save = app.buttons["community-review-save"]
        XCTAssertFalse(save.isEnabled)
        snapshot(app, "local")
        activate(app.buttons["community-review-tier-off"])
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "Harmful media")).firstMatch.exists)
        XCTAssertTrue(save.isEnabled)
        snapshot(app, "off")
        activate(app.buttons["community-review-tier-cloud_review"])
        let rules = app.descendants(matching: .any)["community-review-rules"].firstMatch
        XCTAssertTrue(rules.waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "no longer fully end-to-end private")).firstMatch.exists)
        activate(app.buttons["community-review-scope-images_and_text"])
        XCTAssertFalse(save.isEnabled)
        activate(rules)
        rules.typeText("Only post about repairing items.")
        activate(app.buttons["community-review-confirm"])
        XCTAssertTrue(save.isEnabled)
        activate(save)
        XCTAssertTrue(rules.exists)
        XCTAssertFalse(save.isEnabled)
        snapshot(app, "cloud")
    }

    private func activate(_ element: XCUIElement) {
        #if os(macOS)
        element.click()
        #else
        element.tap()
        #endif
    }

    private func snapshot(_ app: XCUIApplication, _ tier: String) {
        #if os(macOS)
        let device = "mac"
        let screenshot = app.windows.firstMatch.screenshot()
        #else
        let device = UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        let screenshot = app.screenshot()
        #endif
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = "\(device)-light-community-review-\(tier)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
