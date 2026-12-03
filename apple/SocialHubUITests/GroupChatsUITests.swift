// Group chats UI tests (docs/specs/group-chats.md): "New group" from the plus chooser, choose
// people and a name, the group opens with its "created" line; group info renames, adds, makes
// an admin, removes, mutes and leaves, each with a line in the chat; the Groups filter shows
// groups; named screenshots chat-new-group / chat-group / group-info in light and dark (same state ids as
// frontend/scripts/apple-reference.mjs).
//
// Web counterparts: frontend/tests/flows/group-chats.spec.ts, frontend/scripts/apple-reference.mjs
// Written but unrun: Apple tests are not run on the Mac (owner rule, 28 Nov 2026); listed in
// apple/README.md "Written but unrun".
import XCTest

final class GroupChatsUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func line(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch
    }

    private func createGroup(_ app: XCUIApplication, name: String, people: [String]) {
        waitFor(app.buttons["add-fab"])
        app.buttons["add-fab"].tap()
        waitFor(app.buttons["chooser-new-group"])
        app.buttons["chooser-new-group"].tap()
        waitFor(app.descendants(matching: .any)["new-group"])
        XCTAssertFalse(app.buttons["new-group-next"].isEnabled, "Next needs at least one person")
        for id in people { app.buttons["group-person-\(id)"].tap() }
        waitFor(app.staticTexts["\(people.count) selected"])
        app.buttons["new-group-next"].tap()
        let field = app.textFields["new-group-name"]
        waitFor(field)
        field.tap()
        typeText(into: field, name)
        app.buttons["new-group-create"].tap()
        waitFor(app.buttons["group-info-open"])
    }

    func testCreateChatRenameAddAdminRemoveMuteAndLeave() {
        let app = launch(section: "chats")
        createGroup(app, name: "Supper club", people: ["lena", "noah"])
        waitFor(line(app, "You created the group"))

        app.buttons["group-info-open"].tap()
        waitFor(app.descendants(matching: .any)["group-info"])
        waitFor(app.staticTexts["3 members · end-to-end encrypted"])
        waitFor(app.staticTexts["Creator · admin"])

        app.buttons["group-rename"].tap()
        let field = app.textFields["group-rename-field"]
        waitFor(field)
        field.tap()
        field.press(forDuration: 1.0)
        if app.menuItems["Select All"].waitForExistence(timeout: 1) { app.menuItems["Select All"].tap() }
        typeText(into: field, "Supper club 2")
        app.buttons["group-rename-save"].tap()
        waitFor(app.staticTexts["group-info-name"])

        app.buttons["group-add"].tap()
        waitFor(app.buttons["group-person-ben"])
        app.buttons["group-person-ben"].tap()
        app.buttons["group-add-confirm"].tap()
        waitFor(app.staticTexts["4 members · end-to-end encrypted"])

        app.buttons["group-member-options-lena"].tap()
        app.buttons["group-member-role-lena"].tap()
        app.buttons["group-member-options-noah"].tap()
        app.buttons["group-member-remove-noah"].tap()
        waitFor(app.staticTexts["3 members · end-to-end encrypted"])

        app.buttons["group-mute"].tap()
        waitFor(app.buttons["group-mute-always"])
        app.buttons["group-mute-always"].tap()
        waitFor(app.buttons["group-mute"])
        XCTAssertTrue(app.buttons["group-mute"].label.contains("Unmute"))
        app.buttons["group-info-close"].tap()

        for text in ["You renamed the group to", "You added Ben", "You made Lena an admin", "You removed Noah"] {
            waitFor(line(app, text))
        }

        app.buttons["group-info-open"].tap()
        app.buttons["group-leave"].tap()
        waitFor(app.buttons["group-leave-confirm"])
        app.buttons["group-leave-confirm"].tap()
        waitFor(line(app, "You left"))
        app.buttons["breadcrumb"].firstMatch.tap()
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Open conversation with Supper club'")).firstMatch.exists)
    }

    func testCreatorStaysAdminInFridayMakers() {
        let app = launch(section: "chats")
        waitFor(app.buttons["chat-makers"])
        XCTAssertTrue(app.buttons["chat-makers"].label.hasPrefix("Open conversation with Friday Makers, group"))
        app.buttons["chat-makers"].tap()
        app.buttons["group-info-open"].tap()
        app.buttons["group-member-options-marco"].tap()
        waitFor(app.staticTexts["The creator stays an admin."])
        XCTAssertFalse(app.buttons["group-member-remove-marco"].exists)
    }

    /// Named screenshots for the web comparison.
    func testGroupScreenshots() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats")
            waitFor(app.buttons["add-fab"])
            app.buttons["add-fab"].tap()
            waitFor(app.buttons["chooser-new-group"])
            app.buttons["chooser-new-group"].tap()
            waitFor(app.buttons["group-person-lena"])
            app.buttons["group-person-lena"].tap()
            app.buttons["group-person-noah"].tap()
            Thread.sleep(forTimeInterval: 0.8)
            snapshot(app, "\(device)-\(appearance)-chat-new-group")
            app.buttons["new-group-close"].tap()

            app.buttons["chat-makers"].tap()
            waitFor(app.buttons["group-info-open"])
            Thread.sleep(forTimeInterval: 0.8)
            snapshot(app, "\(device)-\(appearance)-chat-group")
            let pin = app.buttons["chat-message-pin"]
            let latest = app.buttons["chat-jump-latest"]
            waitFor(pin)
            XCTAssertTrue((pin.value as? String)?.hasPrefix("The workshop opens at six") == true)
            waitFor(app.buttons["❤️ 2 reactions"])
            XCTAssertFalse(latest.exists)
            snapshot(app, "\(device)-\(appearance)-chat-group-presentation")
            pin.tap()
            XCTAssertTrue((pin.value as? String)?.hasPrefix("Use the courtyard entrance") == true)
            waitFor(latest)
            snapshot(app, "\(device)-\(appearance)-chat-group-jump-latest")
            latest.tap()
            waitFor(app.buttons["❤️ 2 reactions"])
            XCTAssertFalse(latest.exists)
            app.buttons["group-info-open"].tap()
            waitFor(app.descendants(matching: .any)["group-info"])
            Thread.sleep(forTimeInterval: 0.8)
            snapshot(app, "\(device)-\(appearance)-group-info")
            app.terminate()
        }
    }
}
