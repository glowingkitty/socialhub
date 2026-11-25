// Chat list swipe actions; mirrors frontend/tests/flows/chat-swipe.spec.ts.
import XCTest

final class ChatSwipeUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// A controlled horizontal drag across a chat row: a short press (well under the 0.5 s
    /// long press), a slow drag, a hold so the release has no flick velocity, then release.
    private func swipe(_ app: XCUIApplication, _ id: String, by dx: CGFloat) {
        let row = app.buttons["chat-\(id)"]
        waitFor(row)
        let start = row.coordinate(withNormalizedOffset: CGVector(dx: dx > 0 ? 0.12 : 0.88, dy: 0.5))
        start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: dx, dy: 0)),
                    withVelocity: .slow, thenHoldForDuration: 0.2)
    }

    /// Past the lock-in point (max(276pt, 60% of the row)) on phones and iPads.
    private func fullSwipe(_ app: XCUIApplication, _ id: String, left: Bool) {
        let width = app.buttons["chat-\(id)"].frame.width
        swipe(app, id, by: (left ? -1 : 1) * max(300, width * 0.78))
    }

    func testFullSwipeRightTogglesUnread() {
        let app = launch(section: "chats")
        let row = app.buttons["chat-christopher"]
        waitFor(row)
        XCTAssertTrue(row.label.contains("unread messages"))
        fullSwipe(app, "christopher", left: false)
        XCTAssertTrue(row.waitFor(\.label, toNotContain: "unread"))
        Thread.sleep(forTimeInterval: 0.8) // let the release spring settle before the next swipe
        fullSwipe(app, "christopher", left: false)
        XCTAssertTrue(row.waitFor(\.label, toContain: "1 unread"))
    }

    func testFullSwipeLeftArchivesUndoAndArchivedChats() {
        let app = launch(section: "chats")
        fullSwipe(app, "lena", left: true)
        XCTAssertTrue(app.buttons["chat-lena"].waitForNonExistence(timeout: 3))
        waitFor(app.staticTexts["Chat archived"])
        app.buttons["toast-action"].tap()
        waitFor(app.buttons["chat-lena"])

        fullSwipe(app, "lena", left: true)
        XCTAssertTrue(app.buttons["chat-lena"].waitForNonExistence(timeout: 3))
        waitFor(app.buttons["archived-chats"])
        app.buttons["archived-chats"].tap()
        waitFor(app.buttons["chat-lena"])
        XCTAssertFalse(app.buttons["chat-christopher"].exists)

        swipe(app, "lena", by: -120)
        waitFor(app.buttons["swipe-archive-lena"])
        XCTAssertEqual(app.buttons["swipe-archive-lena"].label, "Unarchive")
        app.buttons["swipe-archive-lena"].tap()
        XCTAssertTrue(app.buttons["chat-lena"].waitForNonExistence(timeout: 3))
        app.buttons["archived-back"].tap()
        waitFor(app.buttons["chat-lena"])
        XCTAssertTrue(app.buttons["archived-chats"].waitForNonExistence(timeout: 3))
    }

    func testPartialLeftShowsArchiveDeleteMuteAndDeleteConfirms() {
        let app = launch(section: "chats")
        swipe(app, "lena", by: -120)
        for action in ["archive", "delete", "mute"] {
            waitFor(app.buttons["swipe-\(action)-lena"])
            XCTAssertTrue(app.buttons["swipe-\(action)-lena"].isHittable, action)
        }
        XCTAssertFalse(app.buttons["swipe-unread-lena"].exists)

        app.buttons["swipe-delete-lena"].tap()
        waitFor(app.staticTexts["Delete chat with Lena?"])
        app.buttons["dialog-cancel"].tap()
        waitFor(app.buttons["chat-lena"])
        XCTAssertFalse(app.staticTexts["Delete chat with Lena?"].exists)

        swipe(app, "lena", by: -120)
        waitFor(app.buttons["swipe-delete-lena"])
        app.buttons["swipe-delete-lena"].tap()
        app.buttons["dialog-confirm-delete"].tap()
        XCTAssertTrue(app.buttons["chat-lena"].waitForNonExistence(timeout: 3))
    }

    func testMuteChoiceMarksTheRow() {
        let app = launch(section: "chats")
        swipe(app, "christopher", by: -120)
        waitFor(app.buttons["swipe-mute-christopher"])
        app.buttons["swipe-mute-christopher"].tap()
        waitFor(app.staticTexts["Mute Christopher"])
        for choice in ["1h", "8h", "1w", "always"] { waitFor(app.buttons["mute-\(choice)"]) }
        app.buttons["mute-8h"].tap()
        XCTAssertTrue(app.buttons["chat-christopher"].waitFor(\.label, toContain: "muted"))
        waitFor(app.staticTexts["Chat muted for 8 hours"])
    }

    func testPartialRightPinsAndRemindShowsChip() {
        let app = launch(section: "chats")
        swipe(app, "lena", by: 120)
        for action in ["unread", "pin", "remind"] { waitFor(app.buttons["swipe-\(action)-lena"]) }
        app.buttons["swipe-pin-lena"].tap()
        XCTAssertTrue(app.buttons["chat-lena"].waitFor(\.label, toContain: "pinned"))
        XCTAssertLessThan(app.buttons["chat-lena"].frame.minY, app.buttons["chat-christopher"].frame.minY,
                          "Pinned chats come first")

        swipe(app, "lena", by: 120)
        waitFor(app.buttons["swipe-remind-lena"])
        app.buttons["swipe-remind-lena"].tap()
        waitFor(app.staticTexts["Remind me about Lena"])
        app.buttons["remind-1h"].tap()
        let chip = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Reminder '")).firstMatch
        waitFor(chip)
        chip.tap()
        app.buttons["dialog-cancel-reminder"].tap()
        XCTAssertTrue(chip.waitForNonExistence(timeout: 3))
    }

    func testOpeningAnotherRowClosesTheFirst() {
        let app = launch(section: "chats")
        swipe(app, "lena", by: 120)
        waitFor(app.buttons["swipe-pin-lena"])
        swipe(app, "christopher", by: -120)
        waitFor(app.buttons["swipe-archive-christopher"])
        XCTAssertTrue(app.buttons["swipe-pin-lena"].waitForNonExistence(timeout: 3))
    }

    func testChatSwipeScreenshots() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats")
            swipe(app, "lena", by: -120)
            waitFor(app.buttons["swipe-mute-lena"])
            Thread.sleep(forTimeInterval: 0.6)
            snapshot(app, "\(device)-\(appearance)-chat-swipe-left")

            // A tap on the open row closes it (the row is shifted left: tap its visible part).
            app.buttons["chat-lena"].coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.5)).tap()
            XCTAssertTrue(app.buttons["swipe-mute-lena"].waitForNonExistence(timeout: 3))
            swipe(app, "lena", by: 120)
            waitFor(app.buttons["swipe-remind-lena"])
            Thread.sleep(forTimeInterval: 0.6)
            snapshot(app, "\(device)-\(appearance)-chat-swipe-right")
            app.terminate()
        }
    }
}

private extension XCUIElement {
    /// Polls a string property until it contains (or no longer contains) a fragment.
    func waitFor(_ keyPath: KeyPath<XCUIElement, String>, toContain fragment: String, timeout: TimeInterval = 3) -> Bool {
        poll(timeout) { self[keyPath: keyPath].contains(fragment) }
    }
    func waitFor(_ keyPath: KeyPath<XCUIElement, String>, toNotContain fragment: String, timeout: TimeInterval = 3) -> Bool {
        poll(timeout) { !self[keyPath: keyPath].contains(fragment) }
    }
    private func poll(_ timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if exists, condition() { return true }
            Thread.sleep(forTimeInterval: 0.1)
        } while Date() < deadline
        return false
    }
}
