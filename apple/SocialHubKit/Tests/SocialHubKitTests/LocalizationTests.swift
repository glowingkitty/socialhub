import XCTest
@testable import SocialHubKit

final class LocalizationTests: XCTestCase {
    func testChoosesFirstSupportedLanguageAndFallsBackToEnglish() {
        XCTAssertEqual(L10n.languages.map(\.code), ["en", "de"])
        XCTAssertEqual(L10n.systemLanguage(preferred: ["fr-CA", "de-AT", "en-US"]), "de")
        XCTAssertEqual(L10n.systemLanguage(preferred: ["es-MX"]), "en")
    }
}
