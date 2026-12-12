// GDPR in the native app (fixture guest mode, -SHGuestPreview, and the fixture account): the four
// legal documents from the ••• menu (Imprint first), "Export my data" with its progress and the
// saved archive, and "Delete account" with its explanation, the "export first" offer, the DELETE
// confirmation and the wipe (the local username and consent are gone afterwards).
// Named screenshots match frontend/scripts/apple-reference.mjs: legal-imprint, privacy-menu,
// privacy-export, privacy-delete.
//
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never
// in the cloud or on the dev server. Account deletion against a live server (re-authentication by
// email code) is covered by frontend/tests/real/privacy.spec.ts and the Rust server tests.
//
// Web counterparts: frontend/tests/flows/privacy.spec.ts, frontend/tests/real/privacy.spec.ts
import XCTest

final class PrivacyUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }
    private func text(_ app: XCUIApplication, _ value: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", value)).firstMatch
    }

    func testImprintTermsPrivacyAndGuidelinesAreInTheMenuForGuestsAndAccounts() {
        for guest in [true, false] {
            let app = launch(extra: guest ? ["-SHGuestPreview"] : [])
            for (doc, title) in [("imprint", "Imprint"), ("terms", "Terms of Use"), ("privacy", "Privacy Policy"), ("guidelines", "Community Guidelines")] {
                app.buttons["open-menu"].tap()
                if doc == "imprint" && guest { snapshot(app, "\(device)-light-privacy-menu") }
                tapMenuItem(app, "menu-legal-\(doc)")
                waitFor(any(app, "legal-\(doc)"))
                if doc == "imprint" {
                    for line in ["Marco Bartsch", "Sorauer Str. 19", "10997 Berlin", "contact@openmates.org"] { waitFor(text(app, line)) }
                    if guest { snapshot(app, "\(device)-light-legal-imprint") }
                }
                app.buttons["Close \(title)"].tap()
                XCTAssertTrue(any(app, "legal-\(doc)").waitForNonExistence(timeout: 3))
            }
            app.terminate()
        }
    }

    func testConsentSheetLinksTheGuidelinesAndTheImprint() {
        let app = launch(extra: ["-SHGuestPreview"])
        app.buttons["my-profile"].tap()
        waitFor(any(app, "local-profile-more-legal"))
        app.links["Imprint"].firstMatch.tap()
        waitFor(any(app, "legal-imprint"))
    }

    func testGuestExportsTheDeviceDataAsAZip() {
        let app = launch(extra: ["-SHGuestPreview", "-SHLocalProfile", "Mika"])
        app.buttons["open-menu"].tap()
        tapMenuItem(app, "menu-export-data")
        waitFor(any(app, "export-sheet"))
        snapshot(app, "\(device)-light-privacy-export")
        app.buttons["export-start"].tap()
        let status = any(app, "export-status")
        waitFor(status, timeout: 20)
        let saved = NSPredicate(format: "label BEGINSWITH 'Saved socialhub-export-'")
        expectation(for: saved, evaluatedWith: status)
        waitForExpectations(timeout: 20)
        app.buttons["export-close"].tap()
        XCTAssertTrue(any(app, "export-sheet").waitForNonExistence(timeout: 3))
    }

    func testGuestDeletesEverythingOnTheDeviceAfterConfirming() {
        let app = launch(extra: ["-SHGuestPreview", "-SHKeepLocalProfile", "-SHLocalProfile", "Mika"])
        app.buttons["open-menu"].tap()
        tapMenuItem(app, "menu-delete-account")
        waitFor(any(app, "delete-account-sheet"))
        waitFor(text(app, "Messages you already sent stay on the devices of the people who received them."))
        waitFor(app.buttons["delete-export-first"])
        snapshot(app, "\(device)-light-privacy-delete")
        // Nothing happens without typing DELETE.
        app.buttons["delete-continue"].tap()
        waitFor(any(app, "delete-error"))
        let field = app.textFields["delete-confirm-field"]
        field.tap()
        field.typeText("delete")
        app.buttons["delete-continue"].tap()
        waitFor(any(app, "delete-done-title"), timeout: 10)
        XCTAssertEqual(any(app, "delete-done-title").label, "Your data was deleted")
        snapshot(app, "\(device)-light-privacy-delete-done")
        app.buttons["delete-start-over"].tap()
        // The local profile is gone: the person glyph asks for a name and consent again.
        app.buttons["my-profile"].tap()
        waitFor(any(app, "local-profile-sheet"))
        XCTAssertEqual(app.textFields["local-profile-name"].value as? String ?? "", "")
    }

    func testExportFirstStartsTheExportFromTheDeleteSheet() {
        let app = launch(extra: ["-SHGuestPreview"])
        app.buttons["open-menu"].tap()
        tapMenuItem(app, "menu-delete-account")
        app.buttons["delete-export-first"].tap()
        waitFor(any(app, "export-sheet"))
        waitFor(any(app, "export-progress"))
    }
}
