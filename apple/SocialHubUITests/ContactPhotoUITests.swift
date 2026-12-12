// Contact photo UI test: a contact saved with a photo shows that photo (not its initials) on
// its People grid card and on its People map pin. The photo picker is OS UI and address search
// needs the network, so the form starts with test fixtures through the normal save path:
// -SHTestContactPhoto (bundled photo-lena as the picked photo) and -SHTestHomeAddress (a
// Berlin home address with coordinates, so the contact gets a map pin).
// Cards and pins report accessibilityValue "photo" or "initials".
// Screenshot "<device>-light-people-contact-photo" matches the web reference state
// people-contact-photo (frontend/scripts/apple-reference.mjs).
//
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
//
// Web counterpart: frontend/tests/flows/contact-photo.spec.ts
import XCTest

final class ContactPhotoUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func contactCard(_ app: XCUIApplication, named name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'person-contact:' AND label CONTAINS %@", name)).firstMatch
    }

    private func waitForValue(_ element: XCUIElement, _ value: String, timeout: TimeInterval = 10,
                              file: StaticString = #filePath, line: UInt = #line) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [expectation], timeout: timeout), .completed,
                       "\(element) never had value “\(value)” (was \(String(describing: element.value)))", file: file, line: line)
    }

    func testSavedPortraitOpensFullscreenAndReturnsToContact() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "add_contact", extra: ["-SHNoLocation", "-SHTestContactPhoto"])
            waitFor(app.buttons["manual-entry"])
            app.buttons["manual-entry"].tap()
            let name = app.textFields["contact-name"]
            waitFor(name)
            name.tap()
            typeText(into: name, "Robin Example\n")
            waitFor(app.buttons["Remove photo"])
            app.buttons["contact-save"].tap()
            let portrait = app.buttons["profile-change-pictures"]
            waitFor(portrait)
            portrait.tap()
            let viewer = app.descendants(matching: .any)["profile-media-viewer"]
            let close = app.buttons["Close"]
            waitFor(close)
            XCTAssertGreaterThanOrEqual(viewer.frame.width, app.frame.width * 0.95)
            XCTAssertGreaterThanOrEqual(viewer.frame.height, app.frame.height * 0.85)
            waitFor(app.buttons["Replace"])
            snapshot(app, "\(device)-\(appearance)-fullscreen-profile-picture")
            close.tap()
            XCTAssertTrue(viewer.waitForNonExistence(timeout: 4))
            XCTAssertTrue(portrait.isHittable)
            app.terminate()
        }
    }

    func testSavedContactPhotoShowsOnTheGridCardAndTheMapPin() {
        let app = launch(section: "add_contact", extra: ["-SHNoLocation", "-SHTestContactPhoto", "-SHTestHomeAddress"])
        waitFor(app.buttons["manual-entry"])
        app.buttons["manual-entry"].tap()

        let name = app.textFields["contact-name"]
        waitFor(name)
        name.tap()
        typeText(into: name, "Robin Example\n")
        // The fixture photo replaced the "Capture a photo" prompt.
        waitFor(app.buttons["Remove photo"])

        app.buttons["contact-save"].tap()
        waitFor(app.buttons["breadcrumb"])
        app.buttons["breadcrumb"].tap()

        // The card sits in the Berlin "met nearby" grid, below the close friends.
        let card = contactCard(app, named: "Robin Example")
        for _ in 0..<8 where !(card.exists && card.isHittable) {
            app.swipeUp(velocity: .slow)
        }
        waitFor(card)
        waitForValue(card, "photo")
        Thread.sleep(forTimeInterval: 0.8)
        snapshot(app, "\(device)-light-people-contact-photo")

        // The People map pin of the contact's home address uses the same photo.
        revealControlsIfNeeded(app)
        app.buttons["toggle-map"].tap()
        let map = app.descendants(matching: .any).matching(identifier: "people-map").firstMatch
        waitFor(map)
        let pin = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'map-pin-contact:'")).firstMatch
        waitFor(pin)
        XCTAssertEqual(pin.label, "Robin Example")
        waitForValue(pin, "photo")

        // MapKit mounts the saved portrait again when reopening the map.
        app.buttons["toggle-map"].tap()
        XCTAssertTrue(map.waitForNonExistence(timeout: 5))
        app.buttons["toggle-map"].tap()
        waitFor(pin)
        waitForValue(pin, "photo")
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testContactPhotoCanBeCroppedBeforeSaving() {
        let app = launch(section: "add_contact", extra: ["-SHNoLocation", "-SHTestContactCrop"])
        waitFor(app.buttons["manual-entry"])
        app.buttons["manual-entry"].tap()
        let crop = app.descendants(matching: .any)["profile-crop-editor-picture"].firstMatch
        waitFor(crop)
        snapshot(app, "\(device)-light-contact-crop")
        app.buttons["contact-crop-save"].tap()
        waitFor(app.buttons["Remove photo"])
    }
}
