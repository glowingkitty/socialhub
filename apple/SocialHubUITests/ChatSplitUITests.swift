// Chats side by side on iPad portrait (owner request from iPad testing, 22 Dec 2026): from a
// 700pt screen width up to the wide layout (900pt) an open chat sits in the rounded context pane
// beside a 320pt list column, and the top bar and tab bar stay in that column (SocialHubKit
// LandscapeLayout.isChatSplit, Shell/AppShell.swift). Phones keep the full-screen chat; the
// iPad `chat-open` screenshot (ChatsUITests) shows the split.
//
// Web counterparts: frontend/tests/flows/chat-split.spec.ts, frontend/src/lib/chat-split.ts,
// frontend/src/lib/components/AppShell.css (`.chat-split`).
// Written but unrun: Apple tests are not run on the Mac (owner rule, 28 Nov 2026).
import XCTest

final class ChatSplitUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    private func any(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    func testIPadPortraitOpensTheChatBesideTheList() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad only: phones keep the full-screen chat.")
        XCUIDevice.shared.orientation = .portrait
        let app = launch(section: "chats")
        let window = app.windows.firstMatch
        waitFor(window)
        let width = window.frame.width
        try XCTSkipUnless(width >= 700 && width < 900, "Needs a 700–899pt wide portrait window, got \(width)pt.")

        let row = app.buttons["chat-christopher"]
        waitFor(row)
        row.tap()
        let pane = any(app, "context-pane")
        waitFor(pane)
        waitFor(any(app, "chat-messages"))
        let list = any(app, "chats-list")
        waitFor(list)

        // Side by side: a 320pt list, the pane to its right with the usual 14pt gap to the edge.
        XCTAssertEqual(list.frame.width, 320, accuracy: 1)
        XCTAssertGreaterThanOrEqual(pane.frame.minX, list.frame.maxX - 1, "no overlap")
        XCTAssertEqual(window.frame.maxX - pane.frame.maxX, 14, accuracy: 1)
        // The list, its top bar and the tab bar stay visible and usable in the column.
        XCTAssertTrue(row.isHittable, "the chat list stays usable beside the chat")
        let chatsTab = app.buttons["tab-chats"]
        waitFor(chatsTab)
        XCTAssertLessThanOrEqual(chatsTab.frame.maxX, list.frame.maxX + 1)
        XCTAssertTrue(app.buttons["open-menu"].isHittable)

        // Another chat from the list swaps the pane; the list stays beside it.
        app.buttons["chat-makers"].tap()
        waitFor(pane)
        XCTAssertEqual(list.frame.width, 320, accuracy: 1)
        XCTAssertGreaterThanOrEqual(pane.frame.minX, list.frame.maxX - 1)

        // Back steps through the opened chats like the wide layout, then leaves the list alone.
        let back = app.buttons["breadcrumb"].firstMatch
        for _ in 0..<3 where pane.exists {
            back.tap()
            _ = pane.waitForNonExistence(timeout: 2)
        }
        XCTAssertFalse(pane.exists)
        XCTAssertGreaterThan(list.frame.width, 320 + 100)
    }
}
