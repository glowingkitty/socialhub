import XCTest

final class AddContactUITests: XCTestCase {
    func testLinkedInProfileLinkInTheScanner() {
        checkProfileLink("https://www.linkedin.com/in/socialhub-example/?fromQR=1", name: "LinkedIn",
                         label: "socialhub-example", screenshot: "contact-form-linkedin")
    }

    func testMastodonProfileLinkInTheScanner() {
        checkProfileLink("https://social.example.org/@robin", name: "Mastodon",
                         label: "@robin@social.example.org", screenshot: "contact-form-mastodon")
    }

    private func checkProfileLink(_ url: String, name: String, label: String, screenshot screenshotName: String) {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion",
                               "-SHAppearance", "light", "-SHSection", "add_contact", "-SHNoLocation"]
        app.launch()
        let search = app.textFields["contact-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.click()
        search.typeText(url)
        let detected = app.buttons["detected-account"]
        XCTAssertTrue(detected.waitForExistence(timeout: 10))
        XCTAssertEqual(detected.label, "Add \(name) \(label)")
        detected.click()
        let linked = app.buttons.matching(NSPredicate(format: "label == %@", "\(name) linked: \(label)")).firstMatch
        XCTAssertTrue(linked.waitForExistence(timeout: 10))
        linked.click()
        let remove = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Remove'")).firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        let screenshot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        screenshot.name = "mac-light-\(screenshotName)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
