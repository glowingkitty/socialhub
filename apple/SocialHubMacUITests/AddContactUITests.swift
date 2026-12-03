import XCTest

final class AddContactUITests: XCTestCase {
    func testLinkedInProfileLinkInTheScanner() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion",
                               "-SHAppearance", "light", "-SHSection", "add_contact", "-SHNoLocation"]
        app.launch()
        let search = app.textFields["contact-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.click()
        search.typeText("https://www.linkedin.com/in/socialhub-example/?fromQR=1")
        let detected = app.buttons["detected-account"]
        XCTAssertTrue(detected.waitForExistence(timeout: 10))
        XCTAssertEqual(detected.label, "Add LinkedIn socialhub-example")
        detected.click()
        let linked = app.buttons.matching(NSPredicate(format: "label == %@", "LinkedIn linked: socialhub-example")).firstMatch
        XCTAssertTrue(linked.waitForExistence(timeout: 10))
        linked.click()
        let remove = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Remove'")).firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        let screenshot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        screenshot.name = "mac-light-contact-form-linkedin"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
