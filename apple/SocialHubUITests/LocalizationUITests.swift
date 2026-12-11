// Web counterparts: frontend/tests/flows/i18n.spec.ts and apple-reference.mjs.
import XCTest

final class LocalizationUITests: SocialHubUITestCase {
    func testGermanSelectionPersists() {
        let locale = ["-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        let app = launch(extra: locale)
        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "appearance")
        let german = app.buttons["language-2"]
        waitFor(german)
        XCTAssertEqual(german.label, "Deutsch")
        german.tap()
        waitFor(app.staticTexts["Sprache"])
        XCTAssertTrue(german.isSelected)
        snapshot(app, "\(device)-light-settings-language-german")

        app.terminate()
        let reopened = launch(extra: locale + ["-SHKeepLanguage"])
        reopened.buttons["open-menu"].tap()
        openSettingsGroup(reopened, "appearance")
        waitFor(reopened.staticTexts["Sprache"])
        XCTAssertTrue(reopened.buttons["language-2"].isSelected)
    }
}
