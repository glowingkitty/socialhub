// The private name (how you introduce yourself, end-to-end encrypted): signup step 1 with the
// private photo (`-SHProfilePhotosStepPreview privateNamed|privateNameMissing|privateSaving`) and
// Edit profile with the username next to it (`-SHProfileNamesPreview default|noPrivateName|guest|failing`).
// Named screenshots match the web reference states in frontend/scripts/apple-reference.mjs
// (profile-photos-step-<variant>, profile-names-form-<variant>).
//
// Web counterparts: frontend/src/lib/components/PrivateNameField.tsx, ProfileNamesForm.tsx,
// ProfilePhotosStep.tsx, frontend/tests/flows/private-name.spec.ts
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
import XCTest

final class PrivateNameUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func text(_ app: XCUIApplication, containing value: String) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", value)).firstMatch
    }

    private func screens(_ flag: String, _ variant: String, ready: String, name: String,
                         check: (XCUIApplication) -> Void = { _ in }) {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, extra: [flag, variant])
            waitFor(element(app, ready))
            if appearance == "light" { check(app) }
            snapshot(app, "\(device)-\(appearance)-\(name)-\(variant)")
            app.terminate()
        }
    }

    func testSignupStepAsksForThePrivateNameWithThePhoto() {
        screens("-SHProfilePhotosStepPreview", "default", ready: "profile-image-preview", name: "profile-photos-step") { app in
            let field = app.textFields["signup-private-name"]
            XCTAssertTrue(field.exists)
            XCTAssertEqual(field.placeholderValue, "e.g. Christopher")
            XCTAssertTrue(text(app, containing: "How you introduce yourself. People you meet see it instead of your username. End-to-end encrypted.").exists)
            XCTAssertTrue(app.buttons["Choose a private photo"].exists || element(app, "profile-image-choose-private").exists)
            field.tap()
            field.typeText("C")
            XCTAssertEqual(element(app, "preview-action").label, "name:C")
        }
        screens("-SHProfilePhotosStepPreview", "privateNamed", ready: "profile-image-preview", name: "profile-photos-step") { app in
            XCTAssertEqual(app.textFields["signup-private-name"].value as? String, "Christopher")
            app.buttons["profile-photos-continue"].tap()
            XCTAssertEqual(element(app, "preview-action").label, "continue")
        }
        // Signing up after the guest phase: the name entered then is kept (30 Nov 2026).
        screens("-SHProfilePhotosStepPreview", "privateFromGuest", ready: "profile-image-preview", name: "profile-photos-step") { app in
            XCTAssertEqual(app.textFields["signup-private-name"].value as? String, "Marco")
            XCTAssertTrue(text(app, containing: "Step 1 of 3 · photo optional").exists)
        }
        screens("-SHProfilePhotosStepPreview", "privateNameMissing", ready: "profile-image-preview", name: "profile-photos-step") { app in
            XCTAssertEqual(element(app, "signup-private-name-help").label, "Add the name you introduce yourself with.")
        }
        screens("-SHProfilePhotosStepPreview", "privateSaving", ready: "profile-image-preview", name: "profile-photos-step") { app in
            let next = app.buttons["profile-photos-continue"]
            XCTAssertEqual(next.label, "Saving…")
            XCTAssertFalse(next.isEnabled)
        }
    }

    func testEditProfileShowsTheUsernameNextToThePrivateName() {
        screens("-SHProfileNamesPreview", "default", ready: "profile-names-preview", name: "profile-names-form") { app in
            XCTAssertEqual(element(app, "profile-names-username").value as? String, "chris_k")
            XCTAssertTrue(text(app, containing: "Public: everyone can find you by it.").exists)
            let field = app.textFields["profile-names-private"]
            XCTAssertEqual(field.value as? String, "Christopher")
            field.tap()
            field.typeText(XCUIKeyboardKey.delete.rawValue.repeated(6))
            app.buttons["profile-names-save"].tap()
            XCTAssertEqual(element(app, "preview-action").label, "save:Chris")
            XCTAssertTrue(element(app, "profile-names-saved").waitForExistence(timeout: 5))
        }
        screens("-SHProfileNamesPreview", "noPrivateName", ready: "profile-names-preview", name: "profile-names-form") { app in
            XCTAssertEqual(app.textFields["profile-names-private"].placeholderValue, "e.g. Christopher")
        }
        screens("-SHProfileNamesPreview", "guest", ready: "profile-names-preview", name: "profile-names-form") { app in
            // Guests have no username (30 Nov 2026): the name only, required.
            XCTAssertFalse(element(app, "profile-names-username").exists, "a guest has no username")
            XCTAssertTrue(element(app, "profile-names-guest-note").exists)
            let field = app.textFields["profile-names-private"]
            XCTAssertEqual(field.value as? String, "Mika")
            field.tap()
            field.typeText(XCUIKeyboardKey.delete.rawValue.repeated(4))
            app.buttons["profile-names-save"].tap()
            XCTAssertEqual(element(app, "profile-names-private-help").label, "Add the name you introduce yourself with.")
            XCTAssertTrue(app.buttons["profile-names-cancel"].exists)
            app.buttons["profile-names-cancel"].tap()
            XCTAssertEqual(element(app, "preview-action").label, "cancel")
        }
        screens("-SHProfileNamesPreview", "failing", ready: "profile-names-preview", name: "profile-names-form") { app in
            app.buttons["profile-names-save"].tap()
            XCTAssertTrue(app.buttons["profile-names-save"].exists)
            let field = app.textFields["profile-names-private"]
            field.tap()
            field.typeText("!")
            app.buttons["profile-names-save"].tap()
            XCTAssertTrue(element(app, "profile-names-error").waitForExistence(timeout: 5))
            XCTAssertTrue(element(app, "profile-names-error").label.contains("The server can’t be reached."))
        }
    }
}

private extension String {
    func repeated(_ count: Int) -> String { String(repeating: self, count: count) }
}
