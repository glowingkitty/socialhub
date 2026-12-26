import XCTest

// The Chats tab in the refined design. Web counterpart: frontend/tests/flows/refined-chats.spec.ts
final class RefinedChatsUITests: SocialHubUITestCase {
    private func chats(appearance: String = "light") -> XCUIApplication {
        let app = launch(appearance: appearance, section: "chats", extra: ["-SHLook", "refined"])
        waitFor(app.staticTexts["Your turn"])
        return app
    }

    private func firstReply(_ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chat-reply-'")).firstMatch
    }

    func testYourTurnOpensTheChatWithTheMessageFieldReady() {
        let app = chats()
        snapshot(app, "\(device)-light-refined-chats")
        let reply = firstReply(app)
        waitFor(reply)
        reply.tap()
        waitFor(app.descendants(matching: .any)["chat-screen"].firstMatch)
        #if targetEnvironment(simulator)
        if device == "iphone" { waitFor(app.keyboards.firstMatch) }
        #endif
    }

    func testTheFilterNarrowsTheList() {
        let app = chats()
        app.buttons["open-filter"].firstMatch.tap()
        let groups = app.buttons["chats-who-groups"]
        waitFor(groups)
        groups.tap()
        XCTAssertTrue(groups.isSelected)
        snapshot(app, "\(device)-light-refined-chats-filter")
        app.buttons["show-results"].tap()
        waitFor(app.staticTexts["chats-filtered-label"])
        XCTAssertFalse(firstReply(app).exists)
        app.buttons["chats-filter-clear"].tap()
        waitFor(firstReply(app))
    }

    private func open(_ app: XCUIApplication, _ id: String) {
        let row = app.buttons["chat-\(id)"]
        waitFor(row)
        row.tap()
        waitFor(app.descendants(matching: .any)["chat-messages"].firstMatch)
    }

    func testAnOpenedChatKeepsItsControls() {
        let app = chats()
        open(app, "christopher")
        XCTAssertEqual(app.buttons["view-profile"].label, "Christopher")
        XCTAssertTrue(app.buttons["chat-call"].exists)
        snapshot(app, "\(device)-light-refined-chat")
        app.buttons["chat-info-open"].tap()
        waitFor(app.buttons["chat-info-back"])
        app.buttons["chat-info-back"].firstMatch.tap()
        waitFor(app.buttons["view-profile"])
        app.buttons["breadcrumb"].firstMatch.tap()
        waitFor(app.staticTexts["Your turn"])
    }

    /// Christopher's example messages have only a time of day, Lena's say "Yesterday" (web: refined-chats.spec.ts).
    func testMessagesStandUnderTheirDay() {
        let app = chats()
        open(app, "lena")
        let day = app.descendants(matching: .any)["chat-day"].firstMatch
        waitFor(day)
        XCTAssertEqual(day.label, "Yesterday")
    }

    func testWritingAndSending() {
        let app = chats()
        open(app, "christopher")
        app.buttons["chat-add"].tap()
        waitFor(app.buttons["chat-share-place"])
        snapshot(app, "\(device)-light-refined-chat-add")
        app.buttons["chat-add"].tap()
        let field = app.descendants(matching: .any)["message-field"].firstMatch
        waitFor(field)
        XCTAssertTrue(app.buttons["voice-record"].exists)
        field.tap()
        typeText(into: field, "See you at the garden")
        let send = app.buttons["send-message"]
        waitFor(send)
        XCTAssertFalse(app.buttons["voice-record"].exists)
        send.tap()
        waitFor(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "See you at the garden")).firstMatch)
        snapshot(app, "\(device)-light-refined-chat-sent")
    }

    func testTheEmojiPanelHasItsTabsAndSearch() {
        let app = chats()
        open(app, "christopher")
        app.buttons["emoji-toggle"].tap()
        waitFor(app.buttons["panel-tab-stickers"])
        snapshot(app, "\(device)-light-refined-chat-emoji")
        app.buttons["emoji-search-open"].tap()
        waitFor(app.textFields["emoji-search"])
        app.buttons["emoji-search-close"].tap()
        waitFor(app.buttons["emoji-category-smileys"])
        app.buttons["panel-tab-stickers"].tap()
        waitFor(app.buttons["sticker-packs-manage"])
        snapshot(app, "\(device)-light-refined-chat-stickers")
    }

    func testInvitingToAGroupStartsWithPeople() {
        let app = chats()
        let group = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Friday Makers")).firstMatch
        waitFor(group)
        group.tap()
        let entry = app.buttons["group-chat-invite"]
        // At the top of the history, which is built when it comes near the screen.
        waitFor(app.descendants(matching: .any)["chat-messages"].firstMatch)
        for _ in 0..<8 where !(entry.exists && entry.isHittable) { app.swipeDown(velocity: .slow) }
        waitFor(entry)
        entry.tap()
        waitFor(app.textFields["group-search"])
        XCTAssertFalse(app.buttons["group-add-confirm"].isEnabled)
        let person = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'group-person-'")).firstMatch
        waitFor(person)
        person.tap()
        XCTAssertTrue(person.isSelected)
        XCTAssertTrue(app.buttons["group-add-confirm"].isEnabled)
        snapshot(app, "\(device)-light-refined-group-invite")
        app.buttons["group-invite-link"].tap()
        XCTAssertTrue(app.textFields["group-search"].waitForNonExistence(timeout: 5))
    }

    func testDarkChat() {
        let app = chats(appearance: "dark")
        open(app, "christopher")
        snapshot(app, "\(device)-dark-refined-chat")
    }

    func testDark() {
        let app = chats(appearance: "dark")
        snapshot(app, "\(device)-dark-refined-chats")
    }
}
