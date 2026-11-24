import XCTest

final class TelegramImportUITests: SocialHubUITestCase {
    override func setUp() { continueAfterFailure = false }

    func testTelegramSampleAndScreenshots() {
        for theme in ["light", "dark"] {
            let app = launch(appearance: theme)
            app.buttons["add-fab"].tap()
            let open = app.buttons["signal-open"]
            waitFor(open)
            open.tap()
            app.buttons["Telegram"].tap()
            waitFor(app.buttons["signal-sample"])
            snapshot(app, "\(device)-\(theme)-telegram-import")
            app.buttons["signal-sample"].tap()
            waitFor(app.staticTexts["2 contacts found"])
            waitFor(app.staticTexts["2 people with a number · 1 ignored without a number · 1 invalid number"])
            XCTAssertTrue(app.buttons["signal-contact-+12025550106"].label.contains("👩🏽‍💻 Élodie"))
            snapshot(app, "\(device)-\(theme)-telegram-import-review")
            app.buttons["signal-select-all"].tap()
            app.buttons["signal-save"].tap()
            waitFor(app.staticTexts["2 contacts imported."])
            snapshot(app, "\(device)-\(theme)-telegram-import-complete")
            app.terminate()
        }
    }

    func testTelegramAddsLinksToExistingSignalContact() {
        for theme in ["light", "dark"] {
            let app = launch(appearance: theme)
            app.buttons["add-fab"].tap()
            let open = app.buttons["signal-open"]
            waitFor(open)
            open.tap()
            app.buttons["Signal"].tap()
            app.buttons["signal-sample"].tap()
            let juniper = app.buttons["signal-contact-+12025550101"]
            waitFor(juniper)
            juniper.tap()
            app.buttons["signal-save"].tap()
            waitFor(app.staticTexts["1 contact added."])

            app.buttons["Change source"].tap()
            app.buttons["Telegram"].tap()
            app.buttons["signal-sample"].tap()
            waitFor(juniper)
            XCTAssertTrue(juniper.isEnabled)
            XCTAssertTrue(juniper.label.contains("Already added"))
            XCTAssertTrue(juniper.label.contains("Add Telegram link"))
            snapshot(app, "\(device)-\(theme)-telegram-import-existing")
            juniper.tap()
            app.buttons["signal-save"].tap()
            waitFor(app.staticTexts["1 contact imported."])

            app.buttons["Change source"].tap()
            app.buttons["Telegram"].tap()
            app.buttons["signal-sample"].tap()
            waitFor(juniper)
            XCTAssertFalse(juniper.isEnabled)
            XCTAssertFalse(juniper.label.contains("Add Telegram link"))
            XCTAssertEqual(app.buttons.matching(identifier: "signal-contact-+12025550101").count, 1)
            app.terminate()
        }
    }
}
