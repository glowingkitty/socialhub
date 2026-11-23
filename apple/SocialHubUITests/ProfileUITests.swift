// Profile UI tests: your own profile from the top-bar avatar, another person's profile
// (Follow, the Met / Close dropdown, Message opens the chat), the share page with its QR
// code, and the named screenshots compared with the web reference
// (frontend/scripts/apple-reference.mjs states "profile", "person", "share-profile").
//
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
import XCTest

final class ProfileUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    /// The web reference opens the second person card of People (Lena with the fixed seed).
    private func openSecondPerson(_ app: XCUIApplication) {
        let cards = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'person-'"))
        waitFor(cards.element(boundBy: 1))
        cards.element(boundBy: 1).tap()
        waitFor(app.buttons["profile-message"])
    }

    func testOwnProfileOpensFromTopBarAvatar() {
        let app = launch()
        waitFor(app.buttons["my-profile"])
        app.buttons["my-profile"].tap()
        waitFor(app.buttons["edit-profile"])
        waitFor(app.staticTexts["Alex"])
        XCTAssertTrue(app.staticTexts["Lives in Berlin, Germany"].exists)
        waitFor(app.buttons["profile-tab-Posts"])
        // No top bar on your own profile; "‹ People" goes back.
        XCTAssertFalse(app.buttons["open-menu"].exists)
        app.buttons["edit-profile"].tap()
        waitFor(element(app, "edit-name"))
        app.buttons["edit-close"].tap()
        waitFor(app.buttons["edit-profile"])
        app.buttons["profile-back"].tap()
        waitFor(app.staticTexts["Close friends nearby"])
    }

    func testPersonFollowRelationAndMessage() {
        let app = launch()
        openSecondPerson(app)
        waitFor(app.buttons["breadcrumb"])

        // Follow ↔ Following.
        let follow = app.buttons["profile-follow"]
        waitFor(follow)
        let before = follow.label
        follow.tap()
        XCTAssertNotEqual(app.buttons["profile-follow"].label, before)
        app.buttons["profile-follow"].tap()
        XCTAssertEqual(app.buttons["profile-follow"].label, before)

        // Met / Close friend menu.
        let relation = app.buttons["profile-relation"]
        waitFor(relation)
        relation.tap()
        waitFor(app.buttons["relation-met"])
        XCTAssertTrue(app.buttons["relation-remove"].exists)
        app.buttons["relation-met"].tap()
        XCTAssertTrue(app.buttons["profile-relation"].label.contains("Met"))
        app.buttons["profile-relation"].tap()
        waitFor(app.buttons["relation-close-friend"])
        app.buttons["relation-close-friend"].tap()
        XCTAssertTrue(app.buttons["profile-relation"].label.contains("Close friend"))

        // Message opens the conversation page.
        app.buttons["profile-message"].tap()
        let gone = NSPredicate(format: "exists == false")
        expectation(for: gone, evaluatedWith: app.buttons["profile-message"])
        waitForExpectations(timeout: 5)
    }

    func testPersonTabsShowAboutMe() {
        let app = launch()
        openSecondPerson(app)
        app.buttons["profile-tab-About me"].tap()
        waitFor(app.buttons["profile-contact-Chat"])
        if app.buttons["profile-met-at"].exists {
            app.buttons["profile-met-at"].tap()
            waitFor(element(app, "profile-met-here"))
        }
    }

    func testShareProfileShowsQRCode() {
        let app = launch()
        waitFor(app.buttons["share-profile"])
        app.buttons["share-profile"].tap()
        waitFor(element(app, "share-qr"))
        waitFor(app.staticTexts["Tap via NFC or scan QR code"])
        waitFor(app.buttons["share-copy-link"])
        app.buttons["share-select"].tap()
        waitFor(element(app, "share-url"))
        app.buttons["share-done"].tap()
        waitFor(app.buttons["share-meeting-request"])
    }

    /// Named screenshots for the web comparison: profile, person, share-profile.
    func testProfileScreenshots() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance)
            waitFor(app.buttons["my-profile"])
            app.buttons["my-profile"].tap()
            waitFor(app.buttons["edit-profile"])
            Thread.sleep(forTimeInterval: 0.8)
            snapshot(app, "\(device)-\(appearance)-profile")

            app.buttons["profile-back"].tap()
            openSecondPerson(app)
            Thread.sleep(forTimeInterval: 0.8)
            snapshot(app, "\(device)-\(appearance)-person")

            app.buttons["breadcrumb"].tap()
            waitFor(app.buttons["share-profile"])
            app.buttons["share-profile"].tap()
            waitFor(element(app, "share-qr"))
            Thread.sleep(forTimeInterval: 0.8)
            snapshot(app, "\(device)-\(appearance)-share-profile")
            app.terminate()
        }
    }
}
