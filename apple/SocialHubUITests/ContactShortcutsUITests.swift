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

    func testPrivacySettingExplainsIndexedContactDetails() {
        let app = launch(section: "people")
        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "privacy")
        XCTAssertEqual(app.buttons["spotlight-search-setting"].value as? String, "On")
        // What the index holds is one tap away: This device → "Learn more".
        openSettingsSheet(app, "privacy-device-more")
        let summary = any(app, "spotlight-search-summary")
        waitFor(summary)
        XCTAssertTrue(summary.label.contains("contacts"))
        XCTAssertTrue(summary.label.contains("where you met"))
        XCTAssertTrue(summary.label.contains("phone numbers"))
        snapshot(app, "\(device)-light-spotlight-contacts")
        closeSettingsSheet(app)
    }
}
