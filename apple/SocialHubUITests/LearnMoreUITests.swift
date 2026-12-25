// Learn more over the app (docs/specs/learn-more.md): the top bar's info button, Settings → About
// and the guest intro open it; every section shows its sample picture ("Invented example") and a
// Privacy button; the sheet has the four rows, "Technical details" with the code links and data
// cards, and "Open the setting" goes to Settings → Privacy; Close returns to the same screen.
// Screenshot names match the web reference states `learn-more` and `learn-more-privacy-chats`.
//
// Web counterparts: frontend/tests/flows/learn-more.spec.ts, frontend/tests/components/learn-more.spec.ts,
// frontend/scripts/apple-reference.mjs
import XCTest

final class LearnMoreUITests: SocialHubUITestCase {
    private let sections = ["connect", "remember", "chats", "posts", "events", "spaces", "projects"]

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func reveal(_ app: XCUIApplication, _ target: XCUIElement) {
        let scroll = element(app, "learn-more-scroll")
        for _ in 0..<14 where !(target.exists && target.isHittable) { scroll.swipeUp(velocity: .slow) }
    }

    private func open(_ app: XCUIApplication) {
        let info = app.buttons["more-info"]
        waitFor(info)
        XCTAssertEqual(info.label, "More information about SocialHub")
        info.tap()
        waitFor(element(app, "learn-more-title"))
    }

    func testInfoButtonOpensEverySectionAndCloseReturns() {
        let app = launch(section: "events")
        waitFor(app.buttons["tab-events"])
        open(app)
        XCTAssertEqual(app.buttons["learn-more-primary"].label, "Open the app")
        snapshot(app, "\(device)-light-learn-more")
        // Every section is in the page at once (no lazy stack), so its elements exist without
        // scrolling to each one: that took over three minutes on a hosted Mac.
        for id in sections {
            let screen = app.otherElements["learn-more-screen-\(id)"]
            XCTAssertTrue(screen.exists, "no picture for \(id)")
            XCTAssertEqual(screen.label, "Invented example", id)
            XCTAssertTrue(app.buttons["learn-more-privacy-\(id)"].exists, id)
        }
        // The page scrolls to its end.
        let last = app.buttons["learn-more-final-primary"]
        let scroll = element(app, "learn-more-scroll")
        for page in 1...10 where !last.isHittable {
            scroll.swipeUp()
            // The lower sections, for comparing with the web page by eye.
            let picture = XCTAttachment(screenshot: app.screenshot())
            picture.name = "learn-more-page-\(page)"
            picture.lifetime = .keepAlways
            add(picture)
        }
        XCTAssertTrue(last.isHittable, "the page scrolls to its end")

        app.buttons["learn-more-close"].tap()
        XCTAssertTrue(element(app, "learn-more").waitForNonExistence(timeout: 5))
        // The same screen as before.
        waitFor(app.buttons["tab-events"])
        XCTAssertTrue(app.buttons["tab-events"].isSelected)
    }

    func testPrivacySheetRowsTechnicalDetailsAndSetting() {
        let app = launch(section: "people")
        open(app)
        let privacy = app.buttons["learn-more-privacy-chats"]
        reveal(app, privacy)
        XCTAssertEqual(privacy.label, "Privacy: Chat and call")
        privacy.tap()
        let title = element(app, "learn-more-privacy-title")
        waitFor(title)
        XCTAssertEqual(title.label, "Privacy: Chat and call")
        for row in ["What we process", "Who can see it", "More privacy", "What we can’t protect against"] {
            XCTAssertTrue(app.staticTexts[row].exists, row)
        }
        snapshot(app, "\(device)-light-learn-more-privacy-chats")

        let technical = app.buttons["learn-more-technical"]
        waitFor(technical)
        technical.tap()
        let link = app.buttons["learn-more-source-0"]
        waitFor(link)
        XCTAssertEqual(link.label, "See the app code for chats")
        XCTAssertTrue(element(app, "learn-more-data-chats").exists)
        XCTAssertTrue(element(app, "learn-more-data-calls").exists)
        snapshot(app, "\(device)-light-learn-more-privacy-chats-technical")

        // "Open the setting": Settings → Privacy over the app, the explainer closed.
        let setting = app.buttons["learn-more-open-setting"]
        waitFor(setting)
        setting.tap()
        XCTAssertTrue(element(app, "learn-more").waitForNonExistence(timeout: 5))
        waitFor(element(app, "settings-page-privacy"))
    }

    func testPrivacySheetClosesBackToThePage() {
        let app = launch(section: "people")
        open(app)
        let privacy = app.buttons["learn-more-privacy-remember"]
        reveal(app, privacy)
        privacy.tap()
        waitFor(element(app, "learn-more-privacy-title"))
        // "Remember where you met" has no setting to open.
        XCTAssertFalse(app.buttons["learn-more-open-setting"].exists)
        app.buttons["bottom-sheet-close"].tap()
        XCTAssertTrue(element(app, "learn-more-privacy-title").waitForNonExistence(timeout: 5))
        XCTAssertTrue(element(app, "learn-more").exists)
    }

    func testSettingsAboutAndTheGuestIntroOpenTheExplainer() {
        let app = launch(section: "people")
        waitFor(app.buttons["open-menu"])
        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "about")
        let row = app.buttons["menu-learn-more"]
        waitFor(row)
        XCTAssertEqual(row.label, "Learn more: what you can do with SocialHub")
        row.tap()
        waitFor(element(app, "learn-more-title"))
        XCTAssertFalse(element(app, "demo-menu").exists)
        app.buttons["learn-more-close"].tap()
        XCTAssertTrue(element(app, "learn-more").waitForNonExistence(timeout: 5))
        app.terminate()

        // Guests: "Or learn more" opens it, and "Try it" opens the account sheet.
        let guest = launch(section: "people", extra: ["-SHGuestPreview"])
        let link = guest.buttons["guest-learn-more"]
        waitFor(link)
        link.tap()
        waitFor(element(guest, "learn-more-title"))
        let primary = guest.buttons["learn-more-primary"]
        XCTAssertEqual(primary.label, "Try it")
        snapshot(guest, "\(device)-light-learn-more-guest")
        primary.tap()
        XCTAssertTrue(element(guest, "learn-more").waitForNonExistence(timeout: 5))
        waitFor(guest.staticTexts["guest-signup-web-only"])
    }
}
