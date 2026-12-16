// Group chats UI tests (docs/specs/group-chats.md): "New group" from the plus chooser, the name
// first (required), then "Invite people" (the 4 most recent chats, a search, Skip), the group opens
// with its "created" line and "Invite people" at the top; the dialog is dark on the dark palettes and
// nothing overlaps it (no floating + or tab bar on top); group info renames, adds, makes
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

    private func clear(_ field: XCUIElement) {
        let count = (field.value as? String)?.count ?? 0
        guard count > 0 else { return }
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: count))
    }

    private func createGroup(_ app: XCUIApplication, name: String, people: [String]) {
        waitFor(app.buttons["add-fab"])
        app.buttons["add-fab"].tap()
        waitFor(app.buttons["chooser-new-group"])
        app.buttons["chooser-new-group"].tap()
        waitFor(app.descendants(matching: .any)["new-group"])
        let field = app.textFields["new-group-name"]
        waitFor(field)
        field.tap()
        typeText(into: field, name)
        app.buttons["new-group-next"].tap()
        let search = app.textFields["group-search"]
        waitFor(search)
        for id in people {
            search.tap()
            typeText(into: search, id)
            app.buttons["group-person-\(id)"].tap()
            clear(search)
        }
        if !people.isEmpty { waitFor(app.staticTexts["\(people.count) selected"]) }
        app.buttons[people.isEmpty ? "new-group-skip" : "new-group-create"].tap()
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

    func testCommunityChannels() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats", extra: ["-SHTestCommunityChannels"])
            let community = app.buttons["community-chat-workshop-collective"]
            let woodworking = app.buttons["chat-workshop-0"]
            let sewing = app.buttons["chat-workshop-1"]
            waitFor(community)
            XCTAssertEqual(app.buttons.matching(identifier: "community-chat-workshop-collective").count, 1)
            XCTAssertFalse(woodworking.exists)
            snapshot(app, "\(device)-\(appearance)-community-channels-collapsed")
            community.tap()
            waitFor(woodworking)
            waitFor(sewing)
            snapshot(app, "\(device)-\(appearance)-community-channels-expanded")
            woodworking.tap()
            waitFor(app.buttons["group-info-open"])
            app.terminate()
        }
    }

    /// Named screenshots for the web comparison.
    func testGroupScreenshots() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats")
            waitFor(app.buttons["add-fab"])
            app.buttons["add-fab"].tap()
            waitFor(app.buttons["chooser-new-group"])
            app.buttons["chooser-new-group"].tap()
            let field = app.textFields["new-group-name"]
            waitFor(field)
            Thread.sleep(forTimeInterval: 0.8)
            snapshot(app, "\(device)-\(appearance)-chat-new-group")
            field.tap()
            typeText(into: field, "Supper club")
            app.buttons["new-group-next"].tap()
            waitFor(app.textFields["group-search"])
            let recent = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "group-person-"))
            recent.element(boundBy: 0).tap()
            recent.element(boundBy: 1).tap()
            Thread.sleep(forTimeInterval: 0.8)
            snapshot(app, "\(device)-\(appearance)-chat-new-group-invite")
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

    // Marco's corrections, 5 Dec 2026 (web frontend/tests/flows/group-chats.spec.ts).

    private func openNewGroup(_ app: XCUIApplication) {
        waitFor(app.buttons["add-fab"])
        app.buttons["add-fab"].tap()
        waitFor(app.buttons["chooser-new-group"])
        app.buttons["chooser-new-group"].tap()
        waitFor(app.descendants(matching: .any)["new-group"])
    }

    func testNewGroupIsDarkAndNothingOverlapsIt() {
        let app = launch(appearance: "dark", section: "chats")
        openNewGroup(app)
        // The floating + and the tab bar sit under the dialog's backdrop: not hittable.
        XCTAssertFalse(app.buttons["add-fab"].isHittable, "the floating + is hidden by the dialog")
        let dialog = app.descendants(matching: .any)["new-group"]
        for id in ["new-group-name", "new-group-next", "new-group-photo", "new-group-close"] {
            let element = app.descendants(matching: .any)[id]
            waitFor(element)
            XCTAssertTrue(element.isHittable, "\(id) is not covered")
            XCTAssertTrue(dialog.frame.contains(element.frame), "\(id) stays inside the dialog")
        }
        snapshot(app, "\(device)-dark-chat-new-group-dark")
    }

    /// Bug 16 Dec 2026: the tab bar and floating buttons covered the sheet's actions.
    func testNewGroupActionsStayHittable() {
        let app = launch(section: "chats")
        openNewGroup(app)
        XCTAssertTrue(app.buttons["new-group-next"].isHittable)
        let field = app.textFields["new-group-name"]
        field.tap()
        typeText(into: field, "Picnic")
        XCTAssertTrue(app.buttons["new-group-next"].isHittable, "Next stays above the keyboard")
        app.buttons["new-group-next"].tap()
        waitFor(app.buttons["new-group-create"])
        // The chooser has finished closing: the sheet must still be above the bars.
        Thread.sleep(forTimeInterval: 0.8)
        XCTAssertFalse(app.buttons["add-fab"].isHittable)
        for id in ["new-group-create", "new-group-skip", "new-group-back", "new-group-close"] {
            XCTAssertTrue(app.buttons[id].isHittable, "\(id) is not covered")
        }
        app.textFields["group-search"].tap()
        XCTAssertTrue(app.buttons["new-group-create"].isHittable, "Create stays above the keyboard")
        snapshot(app, "\(device)-new-group-invite-keyboard")
        app.buttons["new-group-back"].tap()
        waitFor(app.buttons["new-group-next"])
    }

    func testTheNameIsRequired() {
        let app = launch(section: "chats")
        openNewGroup(app)
        app.buttons["new-group-next"].tap()
        waitFor(app.staticTexts["new-group-name-missing"])
        XCTAssertEqual(app.staticTexts["new-group-name-missing"].label, "Give the group a name.")
        XCTAssertFalse(app.textFields["group-search"].exists, "still on the name step")
    }

    func testInvitePeopleShowsTheFourMostRecentWithoutLabels() {
        let app = launch(section: "chats")
        openNewGroup(app)
        let field = app.textFields["new-group-name"]
        field.tap()
        typeText(into: field, "Picnic")
        app.buttons["new-group-next"].tap()
        waitFor(app.staticTexts["Recent chats"])
        let people = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "group-person-"))
        XCTAssertEqual(people.count, 4)
        XCTAssertFalse(app.staticTexts["Close friend"].exists)
        XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Met")).firstMatch.exists)
        let search = app.textFields["group-search"]
        search.tap()
        typeText(into: search, "noah")
        XCTAssertEqual(people.count, 1)
    }

    func testSkipMakesAGroupOfOneWithInvitePeopleAtTheTop() {
        let app = launch(section: "chats")
        createGroup(app, name: "Just me", people: [])
        waitFor(line(app, "You created the group"))
        let entry = app.buttons["group-chat-invite"]
        waitFor(entry)
        XCTAssertEqual(entry.value as? String, "Share a link or QR code \u{00B7} 1/20 members")
        XCTAssertLessThan(entry.frame.minY, line(app, "You created the group").frame.minY, "the entry sits above the history")
        entry.tap()
        waitFor(app.descendants(matching: .any)["group-invite"])
        waitFor(app.descendants(matching: .any)["group-link-qr"])
        let approval = app.descendants(matching: .any)["group-link-approval"]
        XCTAssertEqual(approval.value as? String, "Approve each person who joins", "the default")
        XCTAssertTrue(app.buttons["group-link-copy"].isHittable)
        XCTAssertFalse(app.buttons["add-fab"].isHittable, "the sheet covers the floating button")
        snapshot(app, "\(device)-light-group-chat-invite")
    }
}
