// Add contact UI tests: open from the People add button, the simulator's no-camera state, a
// pasted Instagram link recognised and linked, the form (name, typed meeting place), Save →
// the saved contact's profile and its card in People, and swipe up / tap to the empty form.
// Screenshots use the web reference state ids (frontend/scripts/apple-reference.mjs):
// "add_contact" and "contact-form".
//
// Launched with -SHNoLocation so the place picker never shows the location permission alert
// (it opens on the place search, like a denied permission on the web).
//
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
import XCTest

final class AddContactUITests: SocialHubUITestCase {
    /// The first start on a cold simulator took 92 of the 180 seconds a test may take (Tier 1 run
    /// 51846880013). It happens here, before the first test's clock runs; every test still starts the app itself.
    override class func setUp() {
        super.setUp()
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHNoLocation"]
        app.launch()
        app.terminate()
    }

    override func setUp() {
        continueAfterFailure = false
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func waitForLabel(_ element: XCUIElement, containing text: String, timeout: TimeInterval = 10,
                              file: StaticString = #filePath, line: UInt = #line) {
        let predicate = NSPredicate(format: "label CONTAINS %@", text)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: timeout), .completed,
                       "\(element) never showed “\(text)”", file: file, line: line)
    }

    /// The sheet's visible strip (its circle continues below the screen).
    private func sheetPoint(_ app: XCUIApplication) -> XCUICoordinate {
        app.buttons["manual-entry"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
    }

    func testPeopleAddButtonOpensTheScannerWithTheNoCameraState() {
        let app = launch(extra: ["-SHNoLocation"])
        waitFor(app.buttons["add-fab"])
        app.buttons["add-fab"].tap()
        let title = any(app, "add-contact-scanner-title")
        waitFor(title)
        waitForLabel(title, containing: "Tap via NFC or scan QR code")
        waitFor(app.staticTexts["camera-note"])
        waitForLabel(app.staticTexts["camera-note"], containing: "No camera was found")
        waitFor(app.buttons["camera-retry"])
        waitFor(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Scan the QR code from SocialHub'")).firstMatch)
        waitFor(app.textFields["contact-search"])
        waitFor(app.buttons["manual-entry"])
        XCTAssertFalse(app.buttons["people-add-scan"].exists)
        waitFor(app.buttons["signal-open"])
        let sheet = any(app, "add-contact")
        XCTAssertGreaterThan(sheet.frame.minY, app.frame.minY)
        XCTAssertLessThan(abs(app.frame.maxY - sheet.frame.maxY), 55)
        // The sheet hides the app chrome from accessibility while it is open.
        XCTAssertFalse(app.buttons["tab-people"].exists)
        XCTAssertFalse(app.buttons["add-contact-close"].exists)
        XCTAssertEqual(app.buttons["task-back"].label, "Back to people")
        snapshot(app, "\(device)-light-people-add-contact-sheet")
        app.buttons["task-back"].tap()
        waitFor(app.buttons["tab-people"])
    }

    func testInstagramLinkIsRecognisedAndTheContactIsSaved() {
        // The app's fixed place answers: Apple Maps answers "Berlin" by where the test machine stands
        // ("Berlin, United States" in Tier 1 run 51814747566).
        let app = launch(extra: ["-SHNoLocation", "-SHTestSpot", "52.5132,13.4537", "-SHTestPlaces"])
        waitFor(app.buttons["add-fab"])
        app.buttons["add-fab"].tap()

        let search = app.textFields["contact-search"]
        waitFor(search)
        search.tap()
        typeText(into: search, "https://www.instagram.com/natgeo?utm_source=qr")
        let detected = app.buttons["detected-account"]
        waitFor(detected)
        waitForLabel(detected, containing: "Add Instagram @natgeo")
        detected.tap()

        let name = app.textFields["contact-name"]
        waitFor(name)
        waitFor(app.buttons["messenger-instagram"])
        name.tap()
        typeText(into: name, "Robin Example\n")

        // A home city puts the card into that city's People grid.
        let address = app.textFields["home-address"]
        waitFor(address)
        // The form continues under the Save bar: scroll the field into view, as a person would.
        let save = app.buttons["contact-save"]
        func scrollAboveSave(_ element: XCUIElement, _ what: String) {
            for _ in 0..<5 where element.frame.maxY > save.frame.minY - 8 { app.swipeUp(velocity: .slow) }
            XCTAssertLessThan(element.frame.maxY, save.frame.minY, "\(what) can be scrolled above Save")
        }
        scrollAboveSave(address, "the address field")
        address.tap()
        typeText(into: address, "Berlin")
        let berlin = app.buttons["Berlin, Germany"]
        waitFor(berlin)
        scrollAboveSave(berlin, "the suggestion")
        berlin.tap()
        waitFor(app.staticTexts["Berlin, Germany"])

        let addPlace = app.buttons["place-add"]
        waitFor(addPlace)
        addPlace.tap()
        let placeSearch = app.textFields["place-search"]
        waitFor(placeSearch)
        placeSearch.tap()
        typeText(into: placeSearch, "Café Kranzler\n")
        waitFor(any(app, "place-chosen"))
        waitForLabel(any(app, "place-chosen"), containing: "Café Kranzler")

        app.buttons["contact-save"].tap()
        // The unified profile: name, "You met at …" and Message | Met.
        let heading = app.staticTexts["profile-name"]
        waitFor(heading)
        waitForLabel(heading, containing: "Robin Example")
        waitForLabel(app.buttons["profile-met-at"], containing: "You met at Café Kranzler")
        waitFor(app.buttons["profile-message"])

        // Back in People, the saved contact has a card. It is far down the list, so search for it,
        // as a person would; swiping could pass the card before the list had built it.
        app.buttons["breadcrumb"].tap()
        waitFor(app.scrollViews["people-list"])
        app.buttons["open-filter"].tap()
        let find = app.textFields["filter-search"]
        waitFor(find)
        typeText(into: find, "Robin")
        app.buttons["filter-apply"].tap()
        let card = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Robin Example'")).firstMatch
        waitFor(card)
    }

    func testTypedUsernameOffersTheAppsAndExplainsErrors() {
        let app = launch(section: "add_contact", extra: ["-SHNoLocation"])
        let search = app.textFields["contact-search"]
        waitFor(search)
        search.tap()
        typeText(into: search, "@ab")
        waitFor(app.buttons["choose-telegram"])
        app.buttons["choose-telegram"].tap()
        waitForLabel(app.staticTexts["entry-error"], containing: "Telegram usernames start with a letter")
    }

    func testLinkedInProfileLinkInTheScanner() {
        checkProfileLink("https://www.linkedin.com/in/socialhub-example/?fromQR=1", name: "LinkedIn",
                         label: "socialhub-example", screenshot: "contact-form-linkedin")
    }

    func testMastodonProfileLinkInTheScanner() {
        checkProfileLink("https://social.example.org/@robin", name: "Mastodon",
                         label: "@robin@social.example.org", screenshot: "contact-form-mastodon")
    }

    private func checkProfileLink(_ url: String, name: String, label: String, screenshot: String) {
        let app = launch(section: "add_contact", extra: ["-SHNoLocation"])
        let search = app.textFields["contact-search"]
        waitFor(search)
        search.tap()
        typeText(into: search, url)
        let detected = app.buttons["detected-account"]
        waitForLabel(detected, containing: "Add \(name) \(label)")
        detected.tap()
        let linked = app.buttons.matching(NSPredicate(format: "label == %@", "Open \(name) \(label)")).firstMatch
        waitFor(linked)
        // A long press shows Remove (a tap edits the account).
        linked.press(forDuration: 1)
        waitFor(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Remove'")).firstMatch)
        snapshot(app, "\(device)-light-\(screenshot)")
    }

    /// Named screenshots for the web comparison; swipe up (light) and tap (dark) open the form.
    func testScannerAndFormScreenshots() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "add_contact", extra: ["-SHNoLocation"])
            waitFor(app.staticTexts["camera-note"])
            waitForLabel(app.staticTexts["camera-note"], containing: "No camera was found")
            Thread.sleep(forTimeInterval: 0.6)
            snapshot(app, "\(device)-\(appearance)-add_contact")

            let start = sheetPoint(app)
            if appearance == "light" {
                start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -320)))
            } else {
                start.tap()
            }
            waitFor(app.textFields["contact-name"])
            waitFor(app.buttons["private-add-signal"])
            waitFor(app.buttons["task-back"])
            Thread.sleep(forTimeInterval: 0.8)
            snapshot(app, "\(device)-\(appearance)-contact-form")

            // Back returns to the scanner, which now offers to continue the form.
            app.buttons["task-back"].tap()
            waitFor(app.buttons["manual-entry"])
            waitForLabel(app.buttons["manual-entry"], containing: "Back to editing contact")
            app.terminate()
        }
    }
}
