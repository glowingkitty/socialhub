// Mirrors frontend/tests/components/contact-discovery.spec.ts and apple-reference.mjs.
import XCTest

final class ContactDiscoveryUITests: SocialHubUITestCase {
    func testConsentStartsOffAndCanBeChanged() {
        let app = launch(extra: ["-SHContactDiscoveryPreview"])
        let consent = app.buttons["contact-discovery-consent"]
        waitFor(consent)
        XCTAssertEqual(consent.value as? String, "Off")
        snapshot(app, "\(device)-light-contact-discovery-consent-off")
        consent.tap()
        XCTAssertEqual(consent.value as? String, "On")
        snapshot(app, "\(device)-light-contact-discovery-consent-on")
        consent.tap()
        XCTAssertEqual(consent.value as? String, "Off")
    }

    func testMatchOffersConnectAndAllowsRetry() {
        let app = launch(extra: ["-SHContactDiscoveryPreview", "-SHContactDiscoveryMatch"])
        let notice = app.staticTexts["contact-discovery-joined"]
        waitFor(notice)
        XCTAssertEqual(notice.label, "Anna is now on SocialHub")
        let connect = app.buttons["contact-discovery-connect"]
        snapshot(app, "\(device)-light-contact-discovery-match")
        connect.tap()
        waitFor(app.staticTexts["contact-discovery-connect-error"])
        XCTAssertTrue(connect.isEnabled)
    }
}
