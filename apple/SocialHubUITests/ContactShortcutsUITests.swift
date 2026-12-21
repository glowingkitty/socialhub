// Contacts from outside the app (Features/People/AppModel+ContactActions.swift): the
// `socialhub://contact/<id>` deep link opens the contact's profile, `/message` opens their chat,
// and a call link does nothing (calls start only from the system's own Call action). The
// Privacy setting explains what system search and Siri get.
// Named states: <device>-light-contact-link-profile, -contact-link-chat, -spotlight-contacts.
// Web counterpart: none (system search, Siri and app deep links are native-only).
import XCTest

final class ContactShortcutsUITests: SocialHubUITestCase {
    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    func testContactLinkOpensTheProfile() throws {
        let app = launch(section: "chats")
        waitFor(app.buttons["open-menu"])
        app.open(try XCTUnwrap(URL(string: "socialhub://contact/lena")))
        waitFor(any(app, "person-profile"))
        snapshot(app, "\(device)-light-contact-link-profile")
    }

    func testMessageLinkOpensTheChat() throws {
        let app = launch(section: "people")
        waitFor(app.buttons["open-menu"])
        app.open(try XCTUnwrap(URL(string: "socialhub://contact/lena/message")))
        waitFor(any(app, "chat-screen"))
        snapshot(app, "\(device)-light-contact-link-chat")
    }

    func testCallLinksAndUnknownContactsDoNothing() throws {
        let app = launch(section: "people")
        waitFor(app.buttons["open-menu"])
        app.open(try XCTUnwrap(URL(string: "socialhub://contact/lena/call")))
        app.open(try XCTUnwrap(URL(string: "socialhub://contact/nobody-here")))
        XCTAssertFalse(any(app, "chat-screen").waitForExistence(timeout: 2))
        XCTAssertFalse(any(app, "person-profile").exists)
    }

    func testSpotlightActivationOpensTheExactSocialHubProfile() {
        let app = launch(section: "chats", extra: ["-SHSpotlightActivation", "Contact:lena"])
        assertSpotlightProfile(app, identifier: "person-profile", name: "Lena")
        snapshot(app, "\(device)-light-spotlight-socialhub-profile")
    }

    func testSpotlightActivationOpensTheExactImportedProfile() {
        let app = launch(section: "chats", extra: ["-SHSpotlightActivation", "Imported:spotlight-imported-test"])
        assertSpotlightProfile(app, identifier: "contact-profile", name: "Synthetic Spotlight Contact")
        snapshot(app, "\(device)-light-spotlight-imported-profile")
    }

    private func assertSpotlightProfile(_ app: XCUIApplication, identifier: String, name: String) {
        waitFor(any(app, identifier))
        let title = app.staticTexts["profile-name"].firstMatch
        waitFor(title)
        XCTAssertEqual(title.label, name)
        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertFalse(any(app, "chat-screen").exists)
        XCTAssertFalse(app.staticTexts["SocialHub contact"].exists)
    }

    func testPrivacySettingExplainsIndexedContactDetails() {
        let app = launch(section: "people")
        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "privacy")
        let summary = any(app, "spotlight-search-summary")
        waitFor(summary)
        XCTAssertTrue(summary.label.contains("contacts"))
        XCTAssertTrue(summary.label.contains("where you met"))
        XCTAssertTrue(summary.label.contains("phone numbers"))
        XCTAssertEqual(app.buttons["spotlight-search-setting"].value as? String, "On")
        snapshot(app, "\(device)-light-spotlight-contacts")
    }
}
