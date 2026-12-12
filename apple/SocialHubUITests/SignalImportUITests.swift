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
        app.buttons["Done"].tap()
        open.tap()
        app.buttons["Signal"].tap()
        app.buttons["signal-sample"].tap()
        waitFor(juniper)
        XCTAssertFalse(juniper.isEnabled)
        XCTAssertTrue(juniper.label.contains("Already added"))
        XCTAssertFalse(app.buttons["signal-save"].isEnabled)
    }

    func testPeopleEntryAndDeviceContactsReview() {
        let app = launch(extra: ["-SHDeviceContactsFixture"])
        app.buttons["add-fab"].tap()
        let entry = app.buttons["signal-open"]
        waitFor(entry)
        entry.tap()
        waitFor(app.staticTexts["Add your people"])
        snapshot(app, "\(device)-light-contact-import-people")
        app.buttons["Contacts"].tap()
        app.buttons["Read contacts"].tap()
        waitFor(app.staticTexts["2 contacts found"])
        snapshot(app, "\(device)-light-device-contacts-review")
        app.buttons["signal-contact-fixture-juniper"].tap()
        app.buttons["signal-save"].tap()
        waitFor(app.staticTexts["1 contact imported."])
        app.buttons["Done"].tap()
        waitFor(entry)
        entry.tap()
        app.buttons["Contacts"].tap()
        app.buttons["Read contacts"].tap()
        let juniper = app.buttons["signal-contact-fixture-juniper"]
        waitFor(juniper)
        XCTAssertFalse(juniper.isEnabled)
    }

    func testScreenshotSourceOpensFromTheSamePicker() {
        let app = launch()
        app.buttons["add-fab"].tap()
        waitFor(app.buttons["signal-open"])
        app.buttons["signal-open"].tap()
        app.buttons["Profile screenshot"].tap()
        waitFor(app.buttons["Choose screenshot"])
        snapshot(app, "\(device)-light-profile-screenshot-import")
        app.buttons["Change source"].tap()
        waitFor(app.staticTexts["Add your people"])
    }

    func testSettingsEntryAndSignalImportScreenshots() {
        for theme in ["light", "dark"] {
            let app = launch(appearance: theme)
            app.buttons["open-menu"].tap()
            tapMenuItem(app, "menu-add-contact")
            waitFor(app.buttons["signal-open"])
            app.buttons["signal-open"].tap()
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
            app.buttons["Done"].tap()
            app.buttons["task-back"].tap()
            app.buttons["open-menu"].tap()
            tapMenuItem(app, "Contact data recovery")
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
