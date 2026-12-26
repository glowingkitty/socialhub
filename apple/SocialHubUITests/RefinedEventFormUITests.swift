// Creating and editing an event in the refined design (`-SHLook refined`).
// Web counterpart: frontend/tests/components/refined-forms.spec.ts
import XCTest

final class RefinedEventFormUITests: SocialHubUITestCase {
    private func form(appearance: String = "light") -> XCUIApplication {
        let app = launch(appearance: appearance, section: "events", extra: ["-SHLook", "refined"])
        waitFor(app.buttons["add-fab"])
        app.buttons["add-fab"].tap()
        waitFor(app.textFields["event-title"])
        return app
    }

    private func write(_ title: String, in app: XCUIApplication) {
        app.textFields["event-title"].tap()
        app.textFields["event-title"].typeText(title + "\n")
        // The keyboard and the suggestions move the form: the next tap waits until it stands still.
        let save = app.buttons["event-save"]
        var last = CGRect.null
        var still = 0
        for _ in 0..<40 where still < 3 {
            let now = save.frame
            still = now == last ? still + 1 : 0
            last = now
            Thread.sleep(forTimeInterval: 0.15)
        }
    }

    private func chooseASpace(in app: XCUIApplication) {
        app.buttons["event-place"].tap()
        let space = app.buttons["event-space-xhain"]
        let search = app.textFields["event-space-search"]
        waitFor(search)
        search.tap()
        search.typeText("xhain\n")
        waitFor(space)
        space.tap()
        XCTAssertTrue(space.isSelected)
        app.buttons["event-page-save"].tap()
        waitFor(app.textFields["event-title"])
    }

    func testAnEventIsCreatedStraightFromEvents() {
        let app = form()
        chooseASpace(in: app)
        write("Picnic in the park", in: app)
        app.buttons["event-save"].tap()
        XCTAssertTrue(app.textFields["event-title"].waitForNonExistence(timeout: 5))
        waitFor(app.staticTexts["Picnic in the park"])
    }

    /// "Save" on a page only goes back, and a missing place is asked for on its page.
    func testNothingIsCreatedBeforeCreate() {
        let app = form()
        app.buttons["event-date"].tap()
        waitFor(app.buttons["month-next"])
        app.buttons["month-next"].tap()
        app.buttons["month-day-15"].tap()
        XCTAssertTrue(app.buttons["month-day-15"].isSelected)
        app.buttons["event-page-save"].tap()
        waitFor(app.buttons["event-save"])
        write("Picnic in the park", in: app)
        app.buttons["event-save"].tap()
        waitFor(app.textFields["event-space-search"])
        XCTAssertTrue(app.staticTexts["item-error"].exists)
        app.buttons["event-page-back"].tap()
        waitFor(app.textFields["event-title"])
        XCTAssertEqual(app.textFields["event-title"].value as? String, "Picnic in the park")
    }

    /// Taking out the last invited person must not open the event to everyone.
    func testWithoutInvitedPeopleItStaysForInvitedPeople() {
        let app = form()
        app.buttons["event-invite"].tap()
        let person = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'invite-'")).firstMatch
        waitFor(person)
        person.tap()
        XCTAssertTrue(person.isSelected)
        person.tap()
        XCTAssertFalse(person.isSelected)
        app.buttons["event-page-save"].tap()
        waitFor(app.buttons["audience-public"])
        XCTAssertFalse(app.buttons["audience-public"].isSelected)
        XCTAssertTrue(app.buttons["event-invite"].isSelected)
    }

    func testScreenshots() {
        for appearance in ["light", "dark"] {
            let app = form(appearance: appearance)
            snapshot(app, "\(device)-\(appearance)-refined-event-form")
            for (button, page) in [("event-date", "when"), ("event-place", "where"), ("event-signup-settings", "signup"),
                                   ("event-ticket", "ticket"), ("event-tags", "tags"), ("event-invite", "invite")] {
                app.buttons[button].tap()
                waitFor(app.buttons["event-page-save"])
                Thread.sleep(forTimeInterval: 0.6)
                snapshot(app, "\(device)-\(appearance)-refined-event-form-\(page)")
                app.buttons["event-page-save"].tap()
                waitFor(app.textFields["event-title"])
            }
            app.terminate()
        }
    }
}
