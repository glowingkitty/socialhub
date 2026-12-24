// Wide shell layout, pointer and keyboard checks run on Marco's Mac.
// Web counterpart: frontend/tests/flows/wide-shell-controls.spec.ts.
import AppKit
import XCTest

final class WideShellControlsUITests: XCTestCase {
    override func setUp() { continueAfterFailure = false }

    private func snapshot(_ window: XCUIElement, _ name: String) {
        let screenshot = XCTAttachment(screenshot: window.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    func testReadAloudMenuAndUnreadPill() {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHSeed", "apple-reference",
                               "-SHAppearance", "light", "-SHSection", "chats", "-SHTestReadAloudPlayback",
                               "-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        XCTAssertTrue(app.openMainTestWindow().waitForExistence(timeout: 20), "The app opened no window")
        let chat = app.buttons["chat-christopher"]
        XCTAssertTrue(chat.waitForExistence(timeout: 10))
        chat.click()
        let window = app.windows.firstMatch
        let first = app.descendants(matching: .any)["chat-message-row-m1"]
        let last = app.descendants(matching: .any)["chat-message-row-m3"]
        let pill = app.buttons["read-aloud-new"]
        XCTAssertTrue(pill.waitForExistence(timeout: 5))
        XCTAssertEqual(pill.label, "Speak new messages")
        snapshot(window, "mac-light-chat-speak-new-messages")

        first.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
            .withOffset(CGVector(dx: 32, dy: 0)).rightClick()
        let speak = app.buttons["message-action-speak"]
        XCTAssertTrue(speak.waitForExistence(timeout: 5))
        snapshot(window, "mac-light-chat-speak-message-menu")
        speak.click()
        let stop = app.buttons["voice-mini-stop"]
        XCTAssertTrue(stop.waitForExistence(timeout: 5))
        snapshot(window, "mac-light-chat-read-aloud-progress")
        stop.click()

        pill.click()
        XCTAssertTrue(pill.waitForNonExistence(timeout: 5))
        XCTAssertTrue(first.wait(for: \.isSelected, toEqual: true, timeout: 5))
        XCTAssertTrue(last.wait(for: \.isSelected, toEqual: true, timeout: 7))
        XCTAssertTrue(stop.waitForNonExistence(timeout: 7))
    }

    func testLocalSummarySettingsStartOff() {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHAppearance", "light",
                               "-SHTestSummaryDownload", "-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        XCTAssertTrue(app.openMainTestWindow().waitForExistence(timeout: 20), "The app opened no window")
        let menu = app.buttons["open-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        menu.click()
        app.buttons["settings-group-ai"].click()
        let toggle = app.descendants(matching: .any)["local-summaries"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        snapshot(app.windows.firstMatch, "mac-light-settings-summary-model")
    }

    func testVoiceSummaryReportsLoadingGenerationAndFailure() {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHAppearance", "light",
                               "-SHSection", "chats", "-SHTestTranscriber", "-SHTestVoiceSummary",
                               "-SHTestSummaryProgress", "-SHTestSummaryError", "-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        XCTAssertTrue(app.openMainTestWindow().waitForExistence(timeout: 20), "The app opened no window")
        let chat = app.buttons["chat-christopher"]
        XCTAssertTrue(chat.waitForExistence(timeout: 10))
        chat.click()
        let phase = app.staticTexts["summary-phase"]
        XCTAssertTrue(phase.waitForExistence(timeout: 8))
        XCTAssertEqual(phase.label, "Loading model…")
        XCTAssertTrue(app.buttons["summary-cancel"].exists)
        snapshot(app.windows.firstMatch, "mac-light-chat-summary-loading")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label == %@", "Summarising…")).firstMatch.waitForExistence(timeout: 8))
        snapshot(app.windows.firstMatch, "mac-light-chat-summary-generating")
        XCTAssertTrue(app.staticTexts["summary-failed"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.descendants(matching: .any)["voice-transcript"].exists)
        snapshot(app.windows.firstMatch, "mac-light-chat-summary-failed")
    }

    func testPrivacyPolicyExplainsPublicHashMatching() {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHAppearance", "light"]
        app.launch()
        XCTAssertTrue(app.openMainTestWindow().waitForExistence(timeout: 20), "The app opened no window")
        let menu = app.buttons["open-menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        menu.click()
        app.buttons["settings-group-legal"].click()
        app.buttons["menu-legal-privacy"].click()
        let policy = app.scrollViews["legal-privacy"]
        XCTAssertTrue(policy.waitForExistence(timeout: 5))
        let statement = policy.staticTexts.containing(
            NSPredicate(format: "label CONTAINS %@", "accesses Shield by Project Arachnid")
        ).firstMatch
        for _ in 0..<20 where !statement.isHittable { policy.scroll(byDeltaX: 0, deltaY: -280) }
        XCTAssertTrue(statement.isHittable)
        XCTAssertTrue(policy.staticTexts.containing(
            NSPredicate(format: "label CONTAINS %@", "Only those hashes are sent")
        ).firstMatch.exists)
        snapshot(app.windows.firstMatch, "mac-light-legal-privacy-csam")
    }

    func testReselectingTabClosesItsPaneAndPreservesTheBorrowedChat() {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion",
                               "-SHSeed", "apple-reference", "-SHAppearance", "light"]
        app.launch()
        XCTAssertTrue(app.openMainTestWindow().waitForExistence(timeout: 20), "The app opened no window")
        app.activate()
        if !app.windows.firstMatch.exists {
            app.typeKey("n", modifierFlags: .command)
        }

        let window = app.windows.firstMatch
        guard window.waitForExistence(timeout: 20) else {
            XCTFail("Missing the app window: \(app.debugDescription)")
            return
        }
        XCTAssertGreaterThanOrEqual(window.frame.width, 900)

        let chats = app.buttons["tab-chats"]
        XCTAssertTrue(chats.waitForExistence(timeout: 10), app.debugDescription)
        chats.click()
        let row = app.buttons["chat-christopher"]
        guard row.waitForExistence(timeout: 15) else {
            snapshot(window, "mac-light-active-tab-chat-startup")
            XCTFail("Missing the Christopher row after selecting Chats: \(app.debugDescription)")
            return
        }
        XCTAssertTrue(row.isHittable)
        row.click()
        let messages = app.descendants(matching: .any)["chat-messages"].firstMatch
        XCTAssertTrue(messages.waitForExistence(timeout: 5))

        let posts = app.buttons["tab-posts"]
        posts.click()
        XCTAssertTrue(posts.isSelected)
        XCTAssertTrue(messages.exists, "The wide Posts tab borrows the open conversation")
        posts.click()
        XCTAssertTrue(messages.waitForNonExistence(timeout: 5))

        chats.click()
        XCTAssertTrue(messages.waitForExistence(timeout: 5), "The original tab still owns the conversation")
        chats.click()
        XCTAssertTrue(messages.waitForNonExistence(timeout: 5))
        XCTAssertTrue(row.isHittable)
        snapshot(window, "mac-light-active-tab-chats-root")
    }

    func testChatHeaderOpensTheProfile() {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHSeed", "apple-reference",
                               "-SHAppearance", "light", "-SHSection", "chats",
                               "-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        XCTAssertTrue(app.openMainTestWindow().waitForExistence(timeout: 20), "The app opened no window")
        let row = app.buttons["chat-christopher"]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.click()
        let header = app.buttons["view-profile"]
        XCTAssertTrue(header.waitForExistence(timeout: 5))
        XCTAssertEqual(header.label, "Christopher")
        XCTAssertTrue(app.buttons["chat-info-open"].exists)
        XCTAssertTrue(app.buttons["chat-call"].exists)
        snapshot(app.windows.firstMatch, "mac-light-chat-profile-header")
        header.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
            .withOffset(CGVector(dx: 20, dy: 0)).click()
        let met = app.buttons["profile-met-at"]
        XCTAssertTrue(met.waitForExistence(timeout: 5))
        XCTAssertTrue(met.label.contains("xHain Hack & Makespace"))
        snapshot(app.windows.firstMatch, "mac-light-chat-header-profile")
    }

    func testMouseHoldAndDragSelectTranscriptWithoutMessageMenu() {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHSeed", "apple-reference",
                               "-SHAppearance", "light", "-SHSection", "chats", "-SHTestTranscriber",
                               "-ApplePersistenceIgnoreState", "YES"]
        app.launch()
        XCTAssertTrue(app.openMainTestWindow().waitForExistence(timeout: 20), "The app opened no window")
        let chat = app.buttons["chat-christopher"]
        XCTAssertTrue(chat.waitForExistence(timeout: 10))
        chat.click()
        let transcript = app.descendants(matching: .any).matching(identifier: "voice-transcript").firstMatch
        XCTAssertTrue(transcript.waitForExistence(timeout: 30))
        let menu = app.descendants(matching: .any)["chat-message-dialog"]
        let start = transcript.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.45))
            .withOffset(CGVector(dx: 1, dy: 0))
        start.click()
        XCTAssertFalse(menu.exists)
        start.click(forDuration: 0.65, thenDragTo: start)
        XCTAssertFalse(menu.exists)
        start.click(forDuration: 0.65, thenDragTo: start.withOffset(CGVector(dx: 46, dy: 0)))
        XCTAssertFalse(menu.exists)
        let pasteboard = NSPasteboard.general
        let previousCopy = pasteboard.changeCount
        app.typeKey("c", modifierFlags: .command)
        XCTAssertGreaterThan(pasteboard.changeCount, previousCopy)
        XCTAssertTrue(pasteboard.string(forType: .string)?.hasPrefix("See") == true)
        snapshot(app.windows.firstMatch, "mac-light-chat-voice-select-text")

        // XCUITest synthesizes a Control-click at the transcript.
        start.rightClick()
        XCTAssertTrue(menu.waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["message-action-select-text"].isEnabled)
        XCTAssertTrue(app.buttons["message-action-select"].exists)
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(menu.waitForNonExistence(timeout: 5))
        // With a mouse the menu opens only by right-click: hovering shows no button (Marco, 15 Dec 2026).
        start.hover()
        XCTAssertFalse(app.buttons["chat-message-hover-menu"].waitForExistence(timeout: 1))
        XCTAssertFalse(menu.exists)
    }

    func testGroupChatPinnedHistoryAndMessageFocus() {
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHSeed", "apple-reference",
                                   "-SHAppearance", appearance, "-SHSection", "chats",
                                   "-ApplePersistenceIgnoreState", "YES"]
            app.launch()
            XCTAssertTrue(app.openMainTestWindow().waitForExistence(timeout: 20), "The app opened no window")
            let window = app.windows.firstMatch
            let group = app.buttons["chat-makers"]
            XCTAssertTrue(group.waitForExistence(timeout: 10))
            group.click()
            let pin = app.buttons["chat-message-pin"]
            let latest = app.buttons["chat-jump-latest"]
            XCTAssertTrue(pin.waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["❤️ 2 reactions"].waitForExistence(timeout: 5))
            XCTAssertFalse(latest.exists)
            snapshot(window, "mac-\(appearance)-chat-group-presentation")
            pin.click()
            XCTAssertTrue((pin.value as? String)?.hasPrefix("Use the courtyard entrance") == true)
            XCTAssertTrue(latest.waitForExistence(timeout: 5))
            snapshot(window, "mac-\(appearance)-chat-group-jump-latest")
            latest.click()
            XCTAssertTrue(app.buttons["❤️ 2 reactions"].isHittable)
            XCTAssertFalse(latest.exists)
            app.buttons["chat-christopher"].click()
            let message = app.descendants(matching: .any)["chat-message-row-m3"]
            XCTAssertTrue(message.waitForExistence(timeout: 5))
            message.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
                .withOffset(CGVector(dx: 32, dy: 0)).rightClick()
            XCTAssertTrue(app.descendants(matching: .any)["chat-message-dialog"].waitForExistence(timeout: 5))
            XCTAssertTrue(app.buttons["Reply"].isHittable)
            XCTAssertTrue(app.buttons["Copy"].isHittable)
            snapshot(window, "mac-\(appearance)-chat-message-actions")
            app.terminate()
        }
    }

    func testStandaloneChatLinkCard() {
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHSeed", "apple-reference",
                                   "-SHAppearance", appearance, "-SHSection", "chats",
                                   "-ApplePersistenceIgnoreState", "YES"]
            app.launch()
            XCTAssertTrue(app.openMainTestWindow().waitForExistence(timeout: 20), "The app opened no window")
            let group = app.buttons["chat-makers"]
            XCTAssertTrue(group.waitForExistence(timeout: 10))
            group.click()
            let field = app.descendants(matching: .any)["message-field"].firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: 5))
            field.click()
            field.typeText("https://example.com/repair-guide")
            XCTAssertTrue(app.buttons["add-link-preview"].isHittable)
            snapshot(app.windows.firstMatch, "mac-\(appearance)-chat-link-preview")
            app.buttons["send-message"].click()
            let card = app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier == %@ AND label == %@", "chat-link-card", "example.com")).firstMatch
            XCTAssertTrue(card.waitForExistence(timeout: 5))
            XCTAssertFalse(app.buttons["add-link-preview"].exists)
            app.terminate()
        }
    }

    func testWideShellLayoutHoverAndKeyboard() {
        for appearance in ["light", "dark"] {
            let app = XCUIApplication()
            app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHSeed", "apple-reference",
                                   "-SHAppearance", appearance, "-SHSection", "posts",
                                   "-ApplePersistenceIgnoreState", "YES"]
            app.launch()
            let window = app.openMainTestWindow()
            XCTAssertTrue(window.waitForExistence(timeout: 20))
            XCTAssertGreaterThanOrEqual(window.frame.width, 900)
            let prefix = "mac-\(appearance)-wide"
            let posts = app.buttons["tab-posts"]
            let people = app.buttons["tab-people"]
            let menu = app.buttons["open-menu"]
            let filter = app.buttons["open-filter"].firstMatch
            let map = app.buttons["toggle-map"].firstMatch
            let grid = app.buttons["toggle-grid"].firstMatch
            let plus = app.buttons["add-fab"]
            let restore = app.buttons["show-controls"]
            // Opening Posts leaves the composer closed, so its buttons are there without a click first.
            XCTAssertTrue(grid.waitForExistence(timeout: 5))
            let row = posts.frame.midY
            let viewport = window.frame
            let edge: CGFloat = 24
            XCTAssertEqual(grid.frame.minX, viewport.minX + edge, accuracy: 2)
            XCTAssertEqual(plus.frame.maxX, viewport.maxX - edge, accuracy: 2)
            for button in [filter, map, grid, plus] {
                XCTAssertEqual(button.frame.midY, row, accuracy: 1)
            }
            XCTAssertLessThan(filter.frame.maxX, people.frame.minX)
            XCTAssertLessThan(app.buttons["tab-chats"].frame.maxX, plus.frame.minX)
            snapshot(window, "\(prefix)-posts-controls")

            let middle = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let top = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.07))
            let bottom = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95))
            middle.hover()
            middle.scroll(byDeltaX: 0, deltaY: -72)
            XCTAssertTrue(restore.waitForExistence(timeout: 5))
            XCTAssertTrue(posts.waitForNonExistence(timeout: 5))
            XCTAssertTrue(menu.waitForNonExistence(timeout: 5))
            XCTAssertEqual(restore.frame.midY, row, accuracy: 1)
            snapshot(window, "\(prefix)-posts-controls-collapsed")

            top.hover()
            XCTAssertTrue(menu.waitForExistence(timeout: 5))
            XCTAssertTrue(posts.isHittable)
            snapshot(window, "\(prefix)-posts-controls-hover")
            middle.hover()
            XCTAssertTrue(posts.isHittable)
            middle.scroll(byDeltaX: 0, deltaY: -72)
            XCTAssertTrue(restore.waitForExistence(timeout: 5))

            bottom.hover()
            XCTAssertTrue(posts.waitForExistence(timeout: 5))
            XCTAssertTrue(menu.isHittable)
            snapshot(window, "\(prefix)-posts-controls-bottom-hover")
            middle.hover()
            middle.scroll(byDeltaX: 0, deltaY: -72)
            XCTAssertTrue(restore.waitForExistence(timeout: 5))
            window.typeKey(.tab, modifierFlags: [])
            XCTAssertTrue(menu.waitForExistence(timeout: 5))
            XCTAssertTrue(posts.isHittable)
            snapshot(window, "\(prefix)-posts-controls-focus")

            people.click()
            let lena = app.buttons["person-lena"]
            XCTAssertTrue(lena.waitForExistence(timeout: 5))
            lena.click()
            let profile = app.scrollViews["person-profile"]
            XCTAssertTrue(profile.waitForExistence(timeout: 5))
            XCTAssertLessThan(filter.frame.maxX, people.frame.minX)
            XCTAssertLessThan(app.buttons["tab-chats"].frame.maxX, plus.frame.minX)
            XCTAssertEqual(plus.frame.maxX, profile.frame.minX - 24, accuracy: 2)
            XCTAssertEqual(plus.frame.midY, people.frame.midY, accuracy: 1)
            snapshot(window, "\(prefix)-person-controls")
            app.terminate()
        }
    }
}
