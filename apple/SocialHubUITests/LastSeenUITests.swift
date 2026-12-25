// Rough last seen (docs/specs/last-seen.md), fixture demo: "Active today" under Christopher's name
// in the one-to-one chat header and on his profile, nothing in a group, and the Privacy switch
// "Show when I was last active" (right after Read receipts) hides it. The demo switch is not kept
// between UI test launches (AppModel.demoLastSeenEnabled).
// Named screenshot matches frontend/scripts/apple-reference.mjs: chat-last-seen.
//
// Web counterparts: frontend/tests/flows/last-seen.spec.ts
import XCTest

final class LastSeenUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func openChat(_ app: XCUIApplication, _ id: String) {
        let row = app.buttons["chat-\(id)"]
        waitFor(row)
        row.tap()
    }

    func testChatHeaderAndProfileShowLastSeenForSomeoneMet() {
        let app = launch(section: "chats")
        openChat(app, "christopher")
        let partner = app.buttons["view-profile"]
        waitFor(partner)
        // The name stays the accessible name; the line is its value (web `aria-describedby`).
        XCTAssertEqual(partner.label, "Christopher")
        XCTAssertEqual(partner.value as? String, "Active today")
        snapshot(app, "\(device)-light-chat-last-seen")

        partner.tap()
        let line = app.staticTexts["profile-last-seen"]
        waitFor(line)
        XCTAssertEqual(line.label, "Active today")
    }

    func testGroupsShowNoLastSeen() {
        let app = launch(section: "chats")
        openChat(app, "makers")
        let info = app.buttons["group-info-open"]
        waitFor(info)
        XCTAssertTrue((info.value as? String ?? "").isEmpty)
    }

    func testThePrivacySwitchHidesIt() {
        let app = launch(section: "chats")
        waitFor(app.buttons["open-menu"])
        app.buttons["open-menu"].tap()
        openSettingsGroup(app, "privacy")
        let toggle = any(app, "last-seen-setting")  // a switch, not a button
        waitFor(toggle)
        let menu = any(app, "demo-menu")
        for _ in 0..<10 where !toggle.isHittable { menu.swipeUp(velocity: .slow) }
        XCTAssertEqual(toggle.value as? String, "On")
        snapshot(app, "\(device)-light-settings-last-seen")
        toggle.tap()
        XCTAssertEqual(toggle.value as? String, "Off")
        waitFor(any(app, "last-seen-status"))
        // The blurred backdrop beside the menu closes it.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        XCTAssertTrue(menu.waitForNonExistence(timeout: 3))

        openChat(app, "christopher")
        let partner = app.buttons["view-profile"]
        waitFor(partner)
        XCTAssertTrue((partner.value as? String ?? "").isEmpty)
        partner.tap()
        waitFor(any(app, "person-profile"))
        XCTAssertFalse(app.staticTexts["profile-last-seen"].exists)
    }
}
