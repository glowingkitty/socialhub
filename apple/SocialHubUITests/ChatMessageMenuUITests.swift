// The same menu flow runs on iPhone, iPad and the native Mac app.
import XCTest
#if os(macOS)
import AppKit
#else
import UIKit
#endif

final class ChatMessageMenuUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    func testHeartTogglesAndTheMenuCanBeDismissedRepeatedly() {
        let app = launchChat()
        defer { app.terminate() }
        let menu = dialog(app)
        let message = row(app, "m3")
        openMenu(message, app)
        let heart = app.buttons["Heart"]
        activate(heart)
        XCTAssertTrue(menu.waitForNonExistence(timeout: 5))
        let chip = message.buttons["chat-reaction-❤️"]
        XCTAssertTrue(chip.waitForExistence(timeout: 5))
        XCTAssertTrue(chip.label.contains("Remove your"))
        snapshot(app, "chat-reaction-added")

        openMenu(message, app)
        XCTAssertTrue(heart.isSelected)
        activate(heart)
        XCTAssertTrue(menu.waitForNonExistence(timeout: 5))
        XCTAssertTrue(chip.waitForNonExistence(timeout: 5))

        for _ in 0..<3 {
            openMenu(message, app)
            dismissOutside(app)
            XCTAssertTrue(menu.waitForNonExistence(timeout: 5))
            XCTAssertEqual(app.state, .runningForeground)
        }

        openMenu(message, app)
        #if os(macOS)
        app.typeKey(.escape, modifierFlags: [])
        #else
        let start = outsidePoint(app)
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 100)))
        #endif
        XCTAssertTrue(menu.waitForNonExistence(timeout: 5))
        openMenu(message, app)
        activate(app.buttons["Choose another emoji"])
        XCTAssertTrue(app.textFields["Search emoji"].waitForExistence(timeout: 5))
        dismissOutside(app)
        XCTAssertTrue(menu.waitForNonExistence(timeout: 5))
        XCTAssertEqual(app.state, .runningForeground)
    }

    func testMessageMenuActionsAndSelection() {
        let app = launchChat()
        defer { app.terminate() }
        let menu = dialog(app)
        let message = row(app, "m3")

        func action(_ id: String) {
            openMenu(message, app)
            activate(app.buttons["message-action-\(id)"])
        }

        action("reply")
        let reply = app.buttons["chat-reply-preview"]
        XCTAssertTrue(reply.waitForExistence(timeout: 5))
        activate(app.buttons["Dismiss reply"])
        #if os(macOS)
        action("copy")
        XCTAssertTrue(menu.waitForNonExistence(timeout: 5))
        XCTAssertTrue(NSPasteboard.general.string(forType: .string)?.contains("I’ll save you a seat") == true)
        #else
        // Reading another app's copy from the test runner shows iOS's "Allow Paste" prompt and
        // blocks the test, so check that Copy wrote to the pasteboard (writing and the change
        // count don't prompt).
        UIPasteboard.general.string = "before copy"
        let before = UIPasteboard.general.changeCount
        action("copy")
        XCTAssertTrue(menu.waitForNonExistence(timeout: 5))
        XCTAssertGreaterThan(UIPasteboard.general.changeCount, before)
        XCTAssertTrue(UIPasteboard.general.hasStrings)
        #endif

        action("pin")
        let pin = app.buttons["chat-message-pin"]
        XCTAssertTrue(pin.waitForExistence(timeout: 5))
        action("unpin")
        XCTAssertTrue(pin.waitForNonExistence(timeout: 5))

        action("select-text")
        let selected = app.descendants(matching: .any)["selected-message-text"].firstMatch
        XCTAssertTrue(selected.waitForExistence(timeout: 5))
        dismissOutside(app)
        XCTAssertTrue(selected.waitForNonExistence(timeout: 5))

        action("select")
        let incoming = message.buttons["chat-message-check"]
        let outgoing = row(app, "m2").buttons["chat-message-check"]
        XCTAssertTrue(incoming.waitForExistence(timeout: 5))
        XCTAssertTrue(incoming.isSelected)
        XCTAssertEqual(incoming.frame.minX, outgoing.frame.minX, accuracy: 1)
        activate(outgoing)
        XCTAssertTrue(outgoing.isSelected)
        activate(app.buttons["Cancel"])

        action("forward")
        XCTAssertTrue(app.textFields["Search chats"].waitForExistence(timeout: 5))
        activate(app.buttons["Lena"].firstMatch)
        activate(app.buttons["Forward"])
        XCTAssertTrue(menu.waitForNonExistence(timeout: 5))

        action("delete")
        activate(app.buttons["Delete for me"])
        XCTAssertTrue(menu.waitForNonExistence(timeout: 5))
        XCTAssertTrue(message.waitForNonExistence(timeout: 5))

        let field = app.descendants(matching: .any)["message-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        activate(field)
        field.typeText("Check the editable message")
        activate(app.buttons["send-message"])
        let text = app.descendants(matching: .any).matching(identifier: "message-text")
            .matching(NSPredicate(format: "label CONTAINS %@", "Check the editable message")).firstMatch
        XCTAssertTrue(text.waitForExistence(timeout: 5))
        openMenu(text, app, ownText: true)
        activate(app.buttons["message-action-edit"])
        let edit = app.descendants(matching: .any)["chat-message-edit"].firstMatch
        XCTAssertTrue(edit.waitForExistence(timeout: 5))
        activate(edit)
        edit.typeText(" updated")
        activate(app.buttons["Save edit"])
        XCTAssertTrue(menu.waitForNonExistence(timeout: 5))
        let updated = app.descendants(matching: .any).matching(identifier: "message-text")
            .matching(NSPredicate(format: "label CONTAINS %@", "updated")).firstMatch
        XCTAssertTrue(updated.waitForExistence(timeout: 5))
        openMenu(updated, app, ownText: true)
        activate(app.buttons["message-action-delete"])
        activate(app.buttons["Delete for everyone"])
        XCTAssertTrue(menu.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["deleted-message"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// Marco, 14 Dec 2026: a long message's menu was cut off below the message. Now the whole
    /// menu stays in the window above the tab bar (scrolling if needed) and every item works.
    func testLongMessageMenuFitsAndEveryItemIsReachable() {
        let app = launchChat()
        defer { app.terminate() }
        let line = "A long line about the repair café, the tools we bring and who sets up the tables. "
        let field = app.descendants(matching: .any)["message-field"].firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        activate(field)
        field.typeText(String(repeating: line, count: 12))
        activate(app.buttons["send-message"])
        let sent = app.descendants(matching: .any).matching(identifier: "message-text")
            .matching(NSPredicate(format: "label CONTAINS %@", "who sets up the tables. A long line")).firstMatch
        XCTAssertTrue(sent.waitForExistence(timeout: 5))
        openMenu(sent, app, ownText: true)
        let window = app.windows.firstMatch.frame
        let tabBar = app.buttons["tab-chats"].firstMatch
        let bottom = tabBar.exists && tabBar.frame.minY > window.midY ? tabBar.frame.minY : window.maxY
        for id in ["reply", "copy", "pin", "forward", "delete", "select-text", "select"] {
            let button = app.buttons["message-action-\(id)"]
            XCTAssertTrue(button.waitForExistence(timeout: 5), id)
            if !button.isHittable { app.descendants(matching: .any)["chat-message-dialog"].firstMatch.swipeUp() }
            XCTAssertTrue(button.isHittable, "\(id) is not reachable")
            XCTAssertGreaterThanOrEqual(button.frame.minY, window.minY, id)
            XCTAssertLessThanOrEqual(button.frame.maxY, bottom + 1, "\(id) is under the tab bar or off screen")
        }
        snapshot(app, "chat-long-message-menu")
        activate(app.buttons["message-action-select"])
        XCTAssertTrue(dialog(app).waitForNonExistence(timeout: 5))
    }

    private func launchChat() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHSeed", "apple-reference",
                               "-SHAppearance", "light", "-SHSection", "chats", "-ApplePersistenceIgnoreState", "YES"]
        app.launchWithWindow()
        let chat = app.buttons["chat-christopher"]
        XCTAssertTrue(chat.waitForExistence(timeout: 10))
        activate(chat)
        let prompt = app.buttons["notification-ask-not-now"]
        if prompt.exists { activate(prompt) }
        return app
    }

    private func row(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)["chat-message-row-\(id)"].firstMatch
    }

    private func dialog(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)["chat-message-dialog"].firstMatch
    }

    private func openMenu(_ row: XCUIElement, _ app: XCUIApplication, ownText: Bool = false) {
        XCTAssertTrue(row.waitForExistence(timeout: 5))
        // A just-sent message still scrolls into place above the keyboard; a hold on moving content
        // is cancelled (as for a finger), so press once it has settled.
        var frame = row.frame
        for _ in 0..<15 {
            Thread.sleep(forTimeInterval: 0.2)
            let now = row.frame
            if now == frame { break }
            frame = now
        }
        let point = ownText ? row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            : row.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5)).withOffset(CGVector(dx: 32, dy: 0))
        #if os(macOS)
        point.rightClick()
        #else
        point.press(forDuration: 0.62)
        #endif
        XCTAssertTrue(dialog(app).waitForExistence(timeout: 5))
        let first = app.buttons["message-action-reply"]
        if first.exists && !first.isHittable {
            // Diagnostics for CI, where no screenshot comes back: frames of the open menu.
            print("MESSAGE-MENU-DEBUG window \(app.windows.firstMatch.frame)\n\(dialog(app).debugDescription)")
        }
        assertNoSystemEditMenu(app)
    }

    /// Only our menu opens: no system Copy/Share callout (iOS) or context menu (macOS) beside it.
    /// Copying lives in our menu; partial selection only through "Select text".
    private func assertNoSystemEditMenu(_ app: XCUIApplication) {
        for title in ["Copy", "Share…", "Look Up", "Select All"] {
            XCTAssertFalse(app.menuItems[title].exists, "system menu item \(title) appeared beside the message menu")
        }
    }

    private func outsidePoint(_ app: XCUIApplication) -> XCUICoordinate {
        let screen = app.descendants(matching: .any)["chat-screen"].firstMatch
        return screen.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.12))
    }

    private func dismissOutside(_ app: XCUIApplication) {
        #if os(macOS)
        outsidePoint(app).click()
        #else
        outsidePoint(app).tap()
        #endif
    }

    private func activate(_ element: XCUIElement) {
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
}
