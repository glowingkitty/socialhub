import XCTest

final class SignalImportUITests: SocialHubUITestCase {
    override func setUp() { continueAfterFailure = false }

    func testSampleImportAndDuplicateDetection() {
        let app = launch()
        app.buttons["add-fab"].tap()
        let open = app.buttons["signal-open"]
        waitFor(open)
        open.tap()
        app.buttons["Signal"].tap()
        waitFor(app.staticTexts["Import from Signal"])
        app.buttons["signal-sample"].tap()
        waitFor(app.staticTexts["3 contacts found"])
        let juniper = app.buttons["signal-contact-+12025550101"]
        waitFor(juniper)
        XCTAssertTrue(juniper.label.contains("+12025550104"))
        XCTAssertTrue(juniper.label.contains("2024-12-06"))
        juniper.tap()
        app.buttons["signal-save"].tap()
        waitFor(app.staticTexts["1 contact added."])
        app.buttons["Close"].tap()
        open.tap()
        app.buttons["Signal"].tap()
        app.buttons["signal-sample"].tap()
        waitFor(juniper)
        XCTAssertFalse(juniper.isEnabled)
        XCTAssertTrue(juniper.label.contains("Already added"))
        XCTAssertFalse(app.buttons["signal-save"].isEnabled)
    }

    func testSettingsEntryAndSignalImportScreenshots() {
        for theme in ["light", "dark"] {
            let app = launch(appearance: theme)
            app.buttons["open-menu"].tap()
            app.buttons["Import contacts"].tap()
            waitFor(app.buttons["Signal"])
            snapshot(app, "\(device)-\(theme)-contact-import-source")
            app.buttons["Signal"].tap()
            waitFor(app.buttons["signal-sample"])
            snapshot(app, "\(device)-\(theme)-signal-import")
            app.buttons["signal-sample"].tap()
            waitFor(app.staticTexts["3 contacts found"])
            snapshot(app, "\(device)-\(theme)-signal-import-review")
            app.buttons["signal-select-all"].tap()
            app.buttons["signal-save"].tap()
            waitFor(app.staticTexts["3 contacts added."])
            snapshot(app, "\(device)-\(theme)-signal-import-complete")
            app.terminate()
        }
    }
    func testContactRecoveryAndScreenshots() {
        for theme in ["light", "dark"] {
            let app = launch(appearance: theme)
            app.buttons["add-fab"].tap()
            let open = app.buttons["signal-open"]
            waitFor(open)
            open.tap()
            app.buttons["Signal"].tap()
            app.buttons["signal-sample"].tap()
            waitFor(app.staticTexts["3 contacts found"])
            app.buttons["signal-select-all"].tap()
            app.buttons["signal-save"].tap()
            waitFor(app.staticTexts["3 contacts added."])
            app.buttons["Close"].tap()
            app.buttons["Close add contact"].tap()
            app.buttons["open-menu"].tap()
            app.buttons["Contact data recovery"].tap()
            let repair = app.buttons["Repair data"]
            waitFor(repair)
            snapshot(app, "\(device)-\(theme)-contact-data-recovery")
            repair.tap()
            waitFor(app.staticTexts["Local contacts checked and repaired."])
            app.buttons["Reset imported contacts"].tap()
            snapshot(app, "\(device)-\(theme)-contact-data-recovery-confirm")
            app.buttons["Remove imported contacts"].tap()
            waitFor(app.staticTexts["Imported contacts reset."])
            snapshot(app, "\(device)-\(theme)-contact-data-recovery-complete")
            app.terminate()
        }
    }
}
