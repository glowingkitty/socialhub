// Disappearing messages for whole chats (owner, 6 Dec 2026; docs/specs/disappearing-messages.md):
// chat info has "Disappearing messages" (Off … 4 weeks), the top of the chat says the current
// setting with a tap to change it, every change adds a system line, and new messages vanish
// when their time is up. The demo. Named screenshots chat-disappearing-picker and
// chat-disappearing-on (frontend/scripts/apple-reference.mjs).
//
// Web counterparts: frontend/tests/flows/disappearing.spec.ts
// Written but unrun: Apple tests are not run on the Mac (owner rule, 28 Nov 2026); listed in
// apple/README.md "Written but unrun".
import XCTest

final class DisappearingMessagesUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func openChat(_ app: XCUIApplication, _ id: String) {
        let row = app.buttons["chat-\(id)"]
        waitFor(row)
        row.tap()
        waitFor(any(app, "chat-messages"))
    }

    private func sendText(_ app: XCUIApplication, _ text: String) {
        let field = any(app, "message-field")
        waitFor(field)
        field.tap()
        typeText(into: field, text)
        waitFor(app.buttons["send-message"])
        app.buttons["send-message"].tap()
        waitFor(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", text)).firstMatch)
    }

    private func choose(_ app: XCUIApplication, _ seconds: Int) {
        let picker = any(app, "disappearing-picker")
        waitFor(picker)
        app.buttons["disappearing-option-\(seconds)"].tap()
        XCTAssertTrue(picker.waitForNonExistence(timeout: 5))
    }

    private func systemLine(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier == 'system-line' AND label BEGINSWITH %@", text)).firstMatch
    }

    func testTopLineAndChatInfoSetTheTimerEachChangeAddsASystemLine() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats")
            openChat(app, "christopher")
            let top = app.buttons["disappearing-top"]
            waitFor(top)
            XCTAssertEqual(top.value as? String, "Off")

            // From the top of the chat: every option in order, Off checked.
            top.tap()
            waitFor(app.buttons["chat-disappearing"])
            app.buttons["chat-disappearing"].tap()
            waitFor(any(app, "disappearing-picker"))
            let labels = [0, 30, 300, 3600, 28800, 86400, 604800, 2419200].map { app.buttons["disappearing-option-\($0)"].label }
            XCTAssertEqual(labels, ["Off", "30 seconds", "5 minutes", "1 hour", "8 hours", "1 day", "1 week", "4 weeks"])
            XCTAssertTrue(app.buttons["disappearing-option-0"].isSelected)
            XCTAssertFalse(app.buttons["disappearing-option-3600"].isSelected)
            XCTAssertTrue(any(app, "disappearing-note").label.hasPrefix("New messages in this chat disappear for everyone"))
            snapshot(app, "\(device)-\(appearance)-chat-disappearing-picker")
            choose(app, 3600)
            app.buttons["chat-info-back"].tap()
            waitFor(systemLine(app, "You set disappearing messages to 1 hour"))
            XCTAssertEqual(top.value as? String, "1 hour")
            snapshot(app, "\(device)-\(appearance)-chat-disappearing-on")

            // From chat info ("…"), under Clear chat and before Block.
            app.buttons["chat-info-open"].tap()
            let row = app.buttons["chat-disappearing"]
            waitFor(row)
            XCTAssertEqual(row.label, "Disappearing messages: 1 hour")
            XCTAssertLessThan(app.buttons["chat-info-clear"].frame.minY, row.frame.minY)
            XCTAssertLessThan(row.frame.minY, app.buttons["chat-info-block"].frame.minY)
            row.tap()
            XCTAssertTrue(app.buttons["disappearing-option-3600"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["disappearing-option-3600"].isSelected)
            choose(app, 0)
            XCTAssertEqual(row.label, "Disappearing messages: Off")
            app.buttons["chat-info-back"].tap()
            waitFor(systemLine(app, "You turned off disappearing messages"))
            XCTAssertEqual(app.buttons["disappearing-top"].value as? String, "Off")
            app.terminate()
        }
    }

    func testAMessageSentWithA30SecondTimerShowsTheTimerAndVanishes() {
        // A repository that survives the relaunch below.
        let storage = ["-SHPostPersistence", UUID().uuidString]
        let app = launch(section: "chats", extra: storage)
        openChat(app, "christopher")
        sendText(app, "Before the timer")
        app.buttons["disappearing-top"].tap()
        app.buttons["chat-disappearing"].tap()
        choose(app, 30)
        app.buttons["chat-info-back"].tap()
        sendText(app, "Gone soon")
        // The timer glyph's label ("Disappears in 29 s") is part of the bubble's combined label
        // (the glyph itself is `message-timer` where the bubble keeps its children apart).
        let gone = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Gone soon'")).firstMatch
        waitFor(gone)
        let timed = NSPredicate(format: "label MATCHES %@", #"(?s).*Disappears in \d+ s.*"#)
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Gone soon'"))
            .matching(timed).firstMatch.waitForExistence(timeout: 5), gone.label)
        // Only the message sent after the change is timed.
        let before = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Before the timer'")).firstMatch
        XCTAssertFalse(before.label.contains("Disappears in"), before.label)

        XCTAssertTrue(gone.waitForNonExistence(timeout: 40))
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Before the timer'")).firstMatch.exists)
        XCTAssertTrue(systemLine(app, "You set disappearing messages to 30 seconds").exists)

        // Gone after a relaunch too (removed from this device's copy; saving waits 300 ms).
        Thread.sleep(forTimeInterval: 1)
        app.terminate()
        let again = launch(section: "chats", extra: storage)
        openChat(again, "christopher")
        waitFor(again.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Before the timer'")).firstMatch)
        XCTAssertFalse(again.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Gone soon'")).firstMatch.exists)
    }

    func testGroupsAnAdminChangesItForEveryone() {
        let app = launch(section: "chats")
        openChat(app, "makers")
        let top = app.buttons["disappearing-top"]
        waitFor(top)
        top.tap()
        choose(app, 604800)
        waitFor(systemLine(app, "You set disappearing messages to 1 week"))
        app.buttons["chat-info-open"].tap()
        waitFor(app.buttons["chat-disappearing"])
        XCTAssertEqual(app.buttons["chat-disappearing"].label, "Disappearing messages: 1 week")
    }
}
