import XCTest
@testable import SocialHubKit

final class L10nTests: XCTestCase {
    override func setUp() {
        L10n.use(defaults: UserDefaults(suiteName: "L10nTests-\(UUID().uuidString)")!)
    }

    func testEnglishFallbackWithoutBundle() {
        XCTAssertEqual(L10n.Common.cancel, "Cancel")
        XCTAssertEqual(L10n.Language.systemWithCurrent(language: "Deutsch"), "System default (Deutsch)")
    }

    func testPreferenceIsValidatedAndSaved() {
        L10n.setPreference("de")
        XCTAssertEqual(L10n.language, "de")
        XCTAssertEqual(L10n.preference, "de")
        L10n.setPreference("xx")
        XCTAssertNil(L10n.preference)
    }

    func testSystemLanguagePicksFirstSupported() {
        // The app's languages are the catalog's (English and German today).
        XCTAssertEqual(L10n.systemLanguage(preferred: ["it-IT", "de-AT", "en"]), "de")
        XCTAssertEqual(L10n.systemLanguage(preferred: ["it-IT", "fr-CA"]), "en", "no supported language: English")
        XCTAssertEqual(L10n.systemLanguage(preferred: ["ja"]), "en")
    }

    func testLanguagesComeFromTheCatalog() {
        XCTAssertEqual(L10n.languages.map(\.code), ["en", "de"])
        XCTAssertEqual(L10n.languages[1].name, "Deutsch")
    }

    func testSegments() {
        let parts = L10n.segments("Read the <link>terms</link> now.")
        XCTAssertEqual(parts.map(\.text), ["Read the ", "terms", " now."])
        XCTAssertEqual(parts.map(\.tag), [nil, "link", nil])
        XCTAssertEqual(L10n.plain("<b>Hi</b> there"), "Hi there")
    }

    func testClockAndList() {
        XCTAssertEqual(L10nFormat.clock(65), "1:05")
        XCTAssertEqual(L10nFormat.clock(3723), "1:02:03")
        L10n.setPreference("en")
        XCTAssertEqual(L10nFormat.list(["a", "b", "c"]), "a, b, and c")
    }
}
