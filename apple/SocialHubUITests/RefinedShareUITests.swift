import XCTest

/// "Share my profile" in the refined design (web tests/flows/share-look.spec.ts).
final class RefinedShareUITests: SocialHubUITestCase {
    private func open(appearance: String = "light") -> XCUIApplication {
        let app = launch(appearance: appearance, section: "people", extra: ["-SHLook", "refined"])
        waitFor(app.buttons["share-profile"])
        app.buttons["share-profile"].tap()
        waitFor(app.descendants(matching: .any)["share-qr"].firstMatch)
        return app
    }

    func testTheCodeFitsAndLeadsBack() {
        for appearance in ["light", "dark"] {
            let app = open(appearance: appearance)
            let code = app.descendants(matching: .any)["share-qr"].firstMatch
            XCTAssertEqual(code.frame.width, code.frame.height, accuracy: 1)
            XCTAssertTrue(app.windows.firstMatch.frame.contains(app.buttons["share-add-someone"].frame))
            snapshot(app, "\(device)-\(appearance)-refined-share")
            app.buttons["share-back"].tap()
            waitFor(app.buttons["share-profile"])
            app.terminate()
        }
    }

    func testTheCardChangesWhereYouAreMeetingAndTakesItAway() {
        let app = open()
        let card = app.buttons["share-meeting"]
        waitFor(card)
        snapshot(app, "\(device)-light-refined-share-meeting-add")
        card.tap()
        let tile = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'met-tile-'")).firstMatch
        waitFor(tile)
        XCTAssertFalse(app.buttons["met-remove"].exists)
        // Always thirds of the row, also with fewer than three suggestions (18 at the sides, 10 between).
        let sheet = app.descendants(matching: .any)["met-sheet"].firstMatch.frame
        XCTAssertEqual(tile.frame.width, (sheet.width - 56) / 3, accuracy: 2)
        let name = tile.label
        tile.tap()
        app.buttons["met-save"].tap()
        waitFor(app.buttons.matching(NSPredicate(format: "identifier == 'share-meeting' AND label CONTAINS %@", name)).firstMatch)
        snapshot(app, "\(device)-light-refined-share-meeting")
        card.tap()
        waitFor(app.buttons["met-remove"])
        snapshot(app, "\(device)-light-refined-share-meeting-sheet")
        app.buttons["met-remove"].tap()
        waitFor(app.buttons.matching(NSPredicate(format: "identifier == 'share-meeting' AND NOT label CONTAINS %@", name)).firstMatch)
    }

    func testScanTakesThePlaceOfTheCode() {
        let app = open()
        app.buttons["share-scan"].tap()
        waitFor(app.staticTexts["camera-note"])
        waitFor(app.buttons["share-scan-photo"])
        XCTAssertFalse(app.descendants(matching: .any)["share-qr"].firstMatch.exists)
        snapshot(app, "\(device)-light-refined-share-scan")
        app.buttons["share-my-code"].tap()
        waitFor(app.descendants(matching: .any)["share-qr"].firstMatch)
    }

    func testAddSomeoneByHandOpensTheForm() {
        let app = open()
        app.buttons["share-add-someone"].tap()
        waitFor(app.textFields["add-someone-username"])
        snapshot(app, "\(device)-light-refined-add-someone")
        app.buttons["add-by-hand"].tap()
        waitFor(app.descendants(matching: .any)["add-contact"].firstMatch)
        XCTAssertFalse(app.buttons["manual-entry"].exists)
    }

    func testAUsernameNobodyHasSaysSo() {
        let app = open()
        app.buttons["share-add-someone"].tap()
        let field = app.textFields["add-someone-username"]
        waitFor(field)
        field.tap()
        field.typeText("no one is called this")
        app.buttons["add-someone-submit"].tap()
        waitFor(app.staticTexts["entry-error"])
    }
}
