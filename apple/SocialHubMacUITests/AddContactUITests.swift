import XCTest

final class AddContactUITests: XCTestCase {
    func testPeoplePlusOpensTheContactSheetDirectly() {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion",
                               "-SHAppearance", "light", "-SHSection", "people", "-SHNoLocation"]
        app.launch()

        let add = app.buttons["add-fab"]
        XCTAssertTrue(add.waitForExistence(timeout: 10))
        add.click()
        XCTAssertTrue(app.descendants(matching: .any)["add-contact-scanner-title"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["people-add-scan"].exists)
        XCTAssertFalse(app.buttons["tab-people"].exists)
        let importInstead = app.buttons["signal-open"]
        XCTAssertTrue(importInstead.exists)

        let screenshot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        screenshot.name = "mac-light-people-add-contact-sheet"
        screenshot.lifetime = .keepAlways
        self.add(screenshot)

        importInstead.click()
        XCTAssertTrue(app.staticTexts["Add your people"].waitForExistence(timeout: 10))
    }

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
                               "-SHAppearance", "light", "-SHSection", "add_contact", "-SHNoLocation",
                               // The Mac may take unknown launch arguments for files to open, and then opens no window.
                               "-NSTreatUnknownArgumentsAsOpen", "NO"]
        app.launch()
        app.activate()
        // On the CI Macs the app can start without a window: open one, as a person would.
        let window = app.windows.firstMatch
        if !window.waitForExistence(timeout: 5) { app.typeKey("n", modifierFlags: .command) }
        XCTAssertTrue(window.waitForExistence(timeout: 20))
        let search = app.textFields["contact-search"]
        XCTAssertTrue(search.waitForExistence(timeout: 10))
        search.click()
        search.typeText(url)
        let detected = app.buttons["detected-account"]
        XCTAssertTrue(detected.waitForExistence(timeout: 10))
        XCTAssertEqual(detected.label, "Add \(name) \(label)")
        detected.click()
        let linked = app.buttons.matching(NSPredicate(format: "label == %@", "Open \(name) \(label)")).firstMatch
        XCTAssertTrue(linked.waitForExistence(timeout: 10))
        // A long press shows Remove (a click edits the account). In a small window the Save bar covers
        // the lower half of the tile, so press its upper part.
        let tile = linked.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2))
        // Hold it as a person does until it reacts: an app still busy after a cold start handles a short
        // press and its release together, and that is a click (it opened the link editor in CI).
        tile.click(forDuration: 3, thenDragTo: tile)
        let remove = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Remove'")).firstMatch
        XCTAssertTrue(remove.waitForExistence(timeout: 5))
        let screenshot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        screenshot.name = "mac-light-\(screenshotName)"
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }
}
