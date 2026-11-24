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
            XCTAssertTrue(juniper.label.contains("Existing contact"))
            XCTAssertTrue(juniper.label.contains("Add Telegram link"))
            snapshot(app, "\(device)-\(theme)-telegram-import-existing")
            juniper.tap()
            app.buttons["signal-save"].tap()
            waitFor(app.staticTexts["1 contact imported."])
            waitFor(app.staticTexts["0 new contacts · Added Telegram to 1 existing contact."])
            snapshot(app, "\(device)-\(theme)-telegram-import-updated")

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
    func testSignalAddsLinkAfterTelegramAndShowsBothInProfile() {
        let app = launch(appearance: "light")
        app.buttons["add-fab"].tap()
        waitFor(app.buttons["signal-open"])
        app.buttons["signal-open"].tap()
        app.buttons["Telegram"].tap()
        app.buttons["signal-sample"].tap()
        waitFor(app.staticTexts["2 contacts found"])
        app.buttons["signal-select-all"].tap()
        app.buttons["signal-save"].tap()
        waitFor(app.staticTexts["2 contacts imported."])

        app.buttons["Change source"].tap()
        app.buttons["Signal"].tap()
        app.buttons["signal-sample"].tap()
        let juniper = app.buttons["signal-contact-+12025550101"]
        waitFor(juniper)
        XCTAssertTrue(juniper.label.contains("Add Signal link"))
        juniper.tap()
        app.buttons["signal-save"].tap()
        waitFor(app.staticTexts["0 new contacts · Added Signal to 1 existing contact."])

        app.buttons["Change source"].tap()
        app.buttons["Signal"].tap()
        app.buttons["signal-sample"].tap()
        waitFor(juniper)
        XCTAssertFalse(juniper.isEnabled)
        app.buttons["Close"].tap()
        app.buttons["Close add contact"].tap()
        let telegramOnly = app.buttons["View 👩🏽‍💻 Élodie's profile"].firstMatch
        for _ in 0..<8 where !telegramOnly.isHittable { app.swipeUp() }
        waitFor(telegramOnly)
        let profile = app.buttons["View Juniper Vale's profile"].firstMatch
        waitFor(profile)
        profile.tap()
        waitFor(app.buttons["Open Signal +12025550101"])
        waitFor(app.buttons["Open Telegram +12025550101"])
        snapshot(app, "\(device)-light-imported-messengers-profile")
    }

}
