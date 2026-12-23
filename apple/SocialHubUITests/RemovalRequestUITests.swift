// Priority report reasons, the removal request form and the Sensitive Content Warning note
// (owner decision 6 Dec 2026, fix 7; docs/specs/removal-requests.md). Fixture demo: the form
// answers like the server, nothing is sent. Screenshots: <device>-light-settings-removal and
// <device>-light-settings-removal-received (web: the RemovalRequestForm preview and /removal-request).
//
// Web counterparts: frontend/tests/flows/removal-request.spec.ts, frontend/src/lib/components/RemovalRequestForm.tsx
// These run on simulators only on Marco's Mac (apple/README.md), never in the cloud or on the dev server.
import XCTest

final class RemovalRequestUITests: SocialHubUITestCase {
    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func testSettingsHasTheRemovalRequestFormAndItConfirmsReceipt() {
        let app = launch()
        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "removal")
        XCTAssertTrue(app.staticTexts["Anyone can also use this form without an account at socialhub-ui-demo.vercel.app/removal-request."].exists)
        let send = app.buttons["removal-request-send"]
        waitFor(send)
        XCTAssertFalse(send.isEnabled)
        for reason in ["intimate_image", "sextortion", "fake_image", "impersonation", "child_safety", "illegal_content"] {
            XCTAssertTrue(app.buttons["removal-reason-\(reason)"].exists, reason)
        }
        snapshot(app, "\(device)-light-settings-removal")
        let about = element(app, "removal-about")
        about.tap()
        about.typeText("https://socialhub.example/p/abc123")
        app.buttons["removal-reason-intimate_image"].tap()
        let why = element(app, "removal-why")
        why.tap()
        why.typeText("It is a private photo of me, shared without my consent.")
        let email = app.textFields["removal-email"]
        email.tap()
        email.typeText("someone@example.org")
        XCTAssertFalse(send.isEnabled, "the statement of good faith is required")
        app.buttons["removal-good-faith"].tap()
        XCTAssertTrue(send.isEnabled)
        send.tap()
        waitFor(element(app, "removal-receipt"))
        XCTAssertTrue(element(app, "removal-receipt").label.contains("We received your request"))
        XCTAssertTrue(element(app, "removal-reference").label.hasPrefix("Reference: "))
        snapshot(app, "\(device)-light-settings-removal-received")
        app.buttons["removal-request-another"].tap()
        waitFor(app.buttons["removal-request-send"])
    }

    func testPrivacyShowsHowToTurnOnSensitiveContentWarning() {
        let app = launch()
        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "privacy")
        // Under Calls and photos → "Learn more".
        openSettingsSheet(app, "privacy-calls-more")
        let note = element(app, "sensitive-content-note")
        waitFor(note)
        XCTAssertEqual(note.label, "To blur nude images you receive, turn on Sensitive Content Warning in iPhone Settings > Privacy & Security.")
    }
}
