// Web reference states: congress-schedule and congress-session in frontend/scripts/apple-reference.mjs.
import XCTest

final class CongressScheduleUITests: SocialHubUITestCase {
    func testFindsAndOpensACongressSession() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "events", extra: ["-SHOpenEvent", "40c3"])
            let field = app.textFields["congress-search"]
            waitFor(field)
            typeText(into: field, "onesie")
            let session = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Onesie Makers Meetup")).firstMatch
            waitFor(session)
            snapshot(app, "\(device)-\(appearance)-congress-schedule")
            session.tap()
            waitFor(app.staticTexts["Room to be announced"])
            waitFor(app.staticTexts["Organised by Glowing Kitty"])
            snapshot(app, "\(device)-\(appearance)-congress-session")
            app.buttons["conference-back"].tap()
            waitFor(field)
            app.terminate()
        }
    }

    /// Web reference states: conference-star-hint, conference-starred and imported-footer in
    /// frontend/scripts/apple-reference.mjs (written, not run on the Mac).
    func testSessionsAreStarredOnlyOnceTheConferenceIsMarked() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "events", extra: ["-SHOpenEvent", "40c3"])
            let field = app.textFields["congress-search"]
            waitFor(field)
            waitFor(app.staticTexts["conference-star-hint"])
            typeText(into: field, "onesie")
            let session = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Onesie Makers Meetup")).firstMatch
            waitFor(session)
            let stars = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "congress-star-"))
            XCTAssertEqual(stars.count, 0, "no stars before the conference is marked")
            snapshot(app, "\(device)-\(appearance)-conference-star-hint")
            app.buttons["event-interested"].tap()
            waitFor(app.staticTexts["Marked as interested."])
            waitFor(stars.firstMatch)
            XCTAssertFalse(app.staticTexts["conference-star-hint"].exists)
            stars.firstMatch.tap()
            snapshot(app, "\(device)-\(appearance)-conference-starred")
            app.terminate()
        }
    }

    func testImportedSessionPageHasTheFooterAndTicketBadge() {
        let app = launch(appearance: "light", section: "events", extra: ["-SHOpenEvent", "40c3"])
        let field = app.textFields["congress-search"]
        waitFor(field)
        typeText(into: field, "onesie")
        let session = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Onesie Makers Meetup")).firstMatch
        waitFor(session)
        session.tap()
        waitFor(app.staticTexts["Room to be announced"])
        waitFor(app.otherElements["conference-badges"])
        XCTAssertTrue(app.staticTexts["Ticket required"].exists)
        waitFor(app.staticTexts["imported-footer"])
        XCTAssertEqual(app.staticTexts["imported-footer"].label,
                       "Imported automatically. Organising this? Change it at the source, and updates appear here within about 15 minutes.")
        waitFor(app.descendants(matching: .any)["imported-source-link"])
        snapshot(app, "\(device)-light-imported-footer")
    }
}
