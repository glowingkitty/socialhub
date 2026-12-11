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
}
