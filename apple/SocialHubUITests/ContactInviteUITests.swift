// Imported-contact invite through messenger icons and recipient consent on iPhone, iPad and Mac.
// Web counterparts: frontend/tests/real/contact-invites.spec.ts and frontend/scripts/apple-reference.mjs.
import XCTest
#if os(iOS)
import UIKit
#endif

final class ContactInviteUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private var device: String {
        #if os(macOS)
        "mac"
        #else
        UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
        #endif
    }

    private func launch(extra: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHAppearance", "light",
                               "-SHSection", "people", "-SHSeed", "apple-reference", "-SHNoLocation"] + extra
        app.launch()
        return app
    }

    private func waitFor(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "Missing \(element)", file: file, line: line)
    }

    private func press(_ element: XCUIElement) {
        waitFor(element)
        #if os(macOS)
        element.click()
        #else
        element.tap()
        #endif
    }

    private func snapshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testImportedContactCopiesInviteFromMessenger() {
        let app = launch(extra: ["-SHDeviceContactsFixture", "-SHContactInviteMessenger"])
        press(app.buttons["add-fab"])
        let entry = app.buttons["signal-open"]
        press(entry)
        press(app.buttons["Contacts"])
        press(app.buttons["Read contacts"])
        let contact = app.buttons["signal-contact-fixture-juniper"]
        press(contact)
        press(app.buttons["signal-save"])
        waitFor(app.staticTexts["1 contact imported."])
        press(app.buttons["Done"])
        press(app.buttons["task-back"])
        let cards = app.buttons.matching(NSPredicate(format: "label == %@", "View Juniper Vale's profile"))
        // Below check-ins, requests and fresh faces; the list loads lazily.
        #if !os(macOS)
        let list = app.scrollViews["people-list"].firstMatch
        waitFor(list)
        for _ in 0..<24 where !(cards.firstMatch.exists && cards.firstMatch.isHittable) { list.swipeUp(velocity: .slow) }
        #endif
        waitFor(cards.firstMatch)
        XCTAssertEqual(cards.count, 1)
        press(cards.firstMatch)
        XCTAssertFalse(app.buttons["profile-invite"].exists)
        // Invite is an icon button left of Message; the not-yet-added ways are greyed tiles with a "+".
        waitFor(app.buttons["contact-invite"])
        for channel in ["whatsapp", "signal"] {
            waitFor(app.buttons["private-add-" + channel])
        }
        waitFor(app.buttons["messenger-phone"])
        press(app.buttons["contact-invite"])
        snapshot(app, "\(device)-light-contact-invite-messengers")
    }

    func testContactInviteConsentAndConnectedStates() {
        let app = launch(extra: ["-SHContactInvitePreview", "consent"])
        let connect = app.buttons["invite-connect"]
        waitFor(connect)
        waitFor(app.staticTexts["Marco invited you to SocialHub"])
        waitFor(app.staticTexts["Let Marco know you joined and connect with them?"])
        XCTAssertEqual(app.buttons["invite-cancel"].label, "Not now")
        snapshot(app, "\(device)-light-contact-invite-consent")
        press(connect)
        waitFor(app.staticTexts["You’re connected"])
        snapshot(app, "\(device)-light-contact-invite-connected")
        press(app.buttons["invite-done"])
        XCTAssertTrue(app.descendants(matching: .any)["invite-sheet"].firstMatch.waitForNonExistence(timeout: 3))
    }
}
