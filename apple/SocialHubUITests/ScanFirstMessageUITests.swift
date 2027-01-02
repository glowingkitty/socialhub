import XCTest

/// Someone without a guest profile just scanned a code (owner, 1 Jan 2027; web
/// tests/real/scan-first-message.spec.ts, scan-not-now.spec.ts): the profile opens at once, and only
/// the first message asks who they are. Closing keeps the text.
final class ScanFirstMessageUITests: SocialHubUITestCase {
    func testWriteCloseComeBackAndSend() {
        continueAfterFailure = false
        let app = launch(section: "people", extra: ["-SHGuestPreview", "-SHNoLocation", "-SHLook", "refined", "-SHJustScanned", "Lena Example"])
        let message = app.buttons["profile-message"]
        waitFor(message)
        XCTAssertTrue(app.buttons["profile-call"].isEnabled, "calling works without a phone number")
        XCTAssertFalse(app.buttons["contact-edit"].exists, "a scanned profile is nothing to edit")
        XCTAssertFalse(app.buttons["contact-invite"].exists)
        snapshot(app, "\(device)-light-scan-profile")
        message.tap()

        let header = app.buttons["view-profile"]
        waitFor(header)
        XCTAssertEqual(header.value as? String, "You just met")
        let field = app.descendants(matching: .any)["message-field"].firstMatch
        waitFor(field)
        field.tap()
        typeText(into: field, "Nice to meet you")
        app.buttons["send-message"].tap()
        let submit = app.buttons["introduce-submit"]
        waitFor(submit)
        XCTAssertEqual(submit.label, "Send to Lena")
        XCTAssertFalse(submit.isEnabled)
        snapshot(app, "\(device)-light-scan-introduce")
        app.buttons["introduce-close"].tap()
        XCTAssertTrue(submit.waitForNonExistence(timeout: 5))
        XCTAssertTrue(field.value as? String == "Nice to meet you", "closing keeps the text")

        app.buttons["breadcrumb"].firstMatch.tap()
        waitFor(message)
        if app.frame.width < 700 {
            app.buttons["breadcrumb"].firstMatch.tap()
            waitFor(app.staticTexts["You recently met"])
            let card = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'View Lena Example'")).firstMatch
            waitFor(card)
            XCTAssertEqual(card.value as? String, "Message not sent yet")
            snapshot(app, "\(device)-light-scan-recently-met")
            card.tap()
            waitFor(message)
        }

        message.tap()
        waitFor(field)
        app.buttons["send-message"].tap()
        waitFor(submit)
        app.buttons["introduce-choose-picture"].tap()
        waitFor(app.images["introduce-picture"])
        let name = app.textFields["introduce-name"]
        name.tap()
        typeText(into: name, "Robin\n")
        app.buttons["introduce-consent"].tap()
        XCTAssertTrue(submit.isEnabled)
        snapshot(app, "\(device)-light-scan-introduce-ready")
        submit.tap()
        XCTAssertTrue(submit.waitForNonExistence(timeout: 5))
        waitFor(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Nice to meet you'")).firstMatch)
        XCTAssertNotEqual(header.value as? String, "You just met", "an ordinary chat now")
        snapshot(app, "\(device)-light-scan-sent")
    }

    func testCallBeforeTheFirstMessageAsksTheSame() {
        let app = launch(section: "people", extra: ["-SHGuestPreview", "-SHNoLocation", "-SHLook", "refined", "-SHJustScanned", "Lena Example"])
        waitFor(app.buttons["profile-call"])
        app.buttons["profile-call"].tap()
        waitFor(app.buttons["introduce-submit"])
        XCTAssertEqual(app.buttons["introduce-submit"].label, "Call Lena")
    }
}
