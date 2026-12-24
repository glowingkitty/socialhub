// Chats UI tests: open a conversation, send text, open the emoji panel and insert an emoji,
// send a sticker, go back; one list of all chats with the chat filter (All, Close friends,
// People you've met, Groups, Unread only), its count badge and "Filtered: … · Clear"; named
// screenshots chats / chats-filtered / chat-open / chat-emoji in light and dark (same state ids
// as frontend/scripts/apple-reference.mjs).
//
// Web counterparts: frontend/tests (chat flows), frontend/tests/flows/chats-filter.spec.ts,
// frontend/scripts/apple-reference.mjs
// These run on simulators only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
import XCTest

final class ChatsUITests: SocialHubUITestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    func testNotificationTapOpensExactChatOnColdLaunch() {
        let app = launch(section: "people", extra: ["-SHNotificationTapFixture", "-SHColdNotificationTap"])
        checkNotificationDestination(app)
    }

    func testNotificationTapOpensExactChatWhenAppIsAlreadyRunning() {
        let app = launch(section: "people", extra: ["-SHNotificationTapFixture", "-SHWarmNotificationTap"])
        waitFor(app.buttons["tab-people"])
        let tap = app.buttons["test-notification-tap"]
        waitFor(tap)
        tap.tap()
        checkNotificationDestination(app)
    }

    func testNotificationTapClosesAnOpenSheet() {
        let app = launch(section: "people", extra: ["-SHNotificationTapFixture", "-SHWarmNotificationTap"])
        waitFor(app.buttons["open-menu"])
        app.buttons["open-menu"].tap()
        let menu = app.descendants(matching: .any)["demo-menu"].firstMatch
        waitFor(menu)
        app.buttons["test-notification-tap"].tap()
        checkNotificationDestination(app)
        XCTAssertFalse(menu.exists)
    }

    func testNotificationTapLeavesAnotherChatAndRepeatsOnTheSameChat() {
        let app = launch(section: "chats", extra: ["-SHNotificationTapFixture", "-SHWarmNotificationTap"])
        waitFor(app.buttons["chat-christopher"])
        app.buttons["chat-christopher"].tap()
        waitFor(app.buttons["view-profile"])
        app.buttons["test-notification-tap"].tap()
        checkNotificationDestination(app)
        app.buttons["test-notification-tap"].tap()
        checkNotificationDestination(app)
    }

    private func checkNotificationDestination(_ app: XCUIApplication) {
        waitFor(app.descendants(matching: .any)["chat-screen"].firstMatch)
        waitFor(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Notification test channel")).firstMatch)
        // At the first unread message, under its divider (not at the newest or the pushed one).
        let message = app.staticTexts["The first unread message"].firstMatch
        waitFor(message)
        let visible = NSPredicate(format: "hittable == true")
        expectation(for: visible, evaluatedWith: message)
        waitForExpectations(timeout: 10)
        XCTAssertTrue(app.descendants(matching: .any)["chat-unread-divider"].firstMatch.exists)
    }

    // EXPERIMENT, never lands. Each variant runs until the first freeze or four sends.
    func testTrialBase() { trial("base") }
    func testTrialNoAnimation() { trial("noanimation") }
    func testTrialNoAnchor() { trial("noanchor") }
    func testTrialNoButton() { trial("nobutton") }
    func testTrialVStack() { trial("vstack") }

    private func trial(_ mode: String) {
        let app = launch(section: "chats", extra: ["-SHLogTrial", mode])
        for round in 1...4 {
            let row = app.buttons["chat-christopher"]
            waitFor(row)
            row.tap()
            let field = app.descendants(matching: .any).matching(identifier: "message-field").firstMatch
            waitFor(field)
            field.tap()
            typeText(into: field, "Round \(round)")
            app.buttons["send-message"].tap()
            waitFor(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Round \(round)")).firstMatch)
            NSLog("%@", "LOGTRIAL \(mode) round \(round) answered")
            app.buttons["breadcrumb"].tap()
        }
    }

    func testOpenSendEmojiStickerAndBack() {
        let app = launch(section: "chats")
        let row = app.buttons["chat-christopher"]
        waitFor(row)
        row.tap()

        // Header, note and composer.
        waitFor(app.buttons["breadcrumb"])
        waitFor(app.buttons["view-profile"])
        waitFor(app.staticTexts["Demo conversation · saved on this device"])
        let field = app.descendants(matching: .any).matching(identifier: "message-field").firstMatch
        waitFor(field)
        XCTAssertFalse(app.buttons["send-message"].exists, "Send only appears with something to send")

        // Send text.
        field.tap()
        typeText(into: field, "See you at six")
        waitFor(app.buttons["send-message"])
        app.buttons["send-message"].tap()
        waitFor(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'See you at six'")).firstMatch)
        XCTAssertTrue(app.buttons["send-message"].waitForNonExistence(timeout: 1))

        // Emoji panel replaces the keyboard; picking an emoji puts it in the field.
        app.buttons["emoji-toggle"].tap()
        waitFor(app.descendants(matching: .any).matching(identifier: "emoji-panel").firstMatch)
        waitFor(app.textFields["emoji-search"])
        let emoji = app.buttons.matching(identifier: "emoji-cell").firstMatch
        waitFor(emoji)
        emoji.tap()
        waitFor(app.buttons["send-message"])
        app.buttons["send-message"].tap()

        // Stickers tab: tapping a sticker sends it as its own message.
        app.buttons["panel-tab-stickers"].tap()
        let sticker = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'sticker-hello-'")).firstMatch
        waitFor(sticker)
        sticker.tap()
        waitFor(app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Sticker:'")).firstMatch)

        // Keyboard toggle closes the panel; back returns to the list, now read.
        app.buttons["emoji-toggle"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "emoji-panel").firstMatch.waitForNonExistence(timeout: 1))
        app.buttons["breadcrumb"].tap()
        waitFor(app.buttons["chat-christopher"])
        XCTAssertFalse(app.buttons["chat-christopher"].label.contains("unread"))
    }

    #if os(iOS)
    func testComposerDocksToTheSoftwareKeyboard() {
        let app = launch(section: "chats")
        let row = app.buttons["chat-christopher"]
        waitFor(row)
        row.tap()

        let field = app.descendants(matching: .any)["message-field"].firstMatch
        let composer = app.descendants(matching: .any)["message-composer"].firstMatch
        let keyboard = app.keyboards.firstMatch
        waitFor(field)
        field.tap()
        waitFor(keyboard)
        waitFor(composer)

        // `keyboards` covers only the keys. The suggestion bar (iPhone) and the shortcuts bar (iPad)
        // sit above them and are part of the keyboard the composer docks to.
        let bars = ["SystemInputAssistantView", "TypingPredictionView"].map {
            app.descendants(matching: .any).matching(identifier: $0).firstMatch
        }
        let keyboardTop = {
            bars.filter { $0.exists && !$0.frame.isEmpty }.map(\.frame.minY).reduce(keyboard.frame.minY, min)
        }
        let docked = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            (-2...10).contains(keyboardTop() - composer.frame.maxY)
        }, object: nil)
        let result = XCTWaiter.wait(for: [docked], timeout: 3)
        snapshot(app, "\(device)-light-chat-keyboard-docked")
        // CI keeps only the log: list what is on screen (demo data) to show what fills a gap.
        if result != .completed { print(app.debugDescription) }
        XCTAssertEqual(result, .completed,
                       "Keyboard gap: \(keyboardTop() - composer.frame.maxY) pt. Composer \(composer.frame), keys \(keyboard.frame), top \(keyboardTop()).")
    }
    #endif

    func testTabSwitchRestoresOpenChatScrollAndDraft() {
        let app = launch(section: "chats")
        let row = app.buttons["chat-makers"]
        waitFor(row)
        row.tap()
        let log = app.descendants(matching: .any)["chat-messages"].firstMatch
        let latest = app.buttons["chat-jump-latest"]
        let field = app.descendants(matching: .any)["message-field"].firstMatch
        waitFor(field)
        let draft = "I can bring the spare lamp."
        typeText(into: field, draft)
        #if os(iOS)
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists {
            // The chat hides the tab bar while the system keyboard is docked.
            app.buttons["emoji-toggle"].tap()
            XCTAssertTrue(keyboard.waitForNonExistence(timeout: 5))
        }
        #endif
        waitFor(log)
        #if os(iOS)
        log.swipeDown(velocity: .slow)
        #else
        log.scroll(byDeltaX: 0, deltaY: 300)
        #endif
        waitFor(latest)

        let wide = app.windows.firstMatch.frame.width >= 900
        let posts = app.buttons["tab-posts"]
        let hittable = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: posts)
        XCTAssertEqual(XCTWaiter.wait(for: [hittable], timeout: 5), .completed)
        posts.tap()
        XCTAssertTrue(posts.isSelected)
        if wide { waitFor(log) }
        else { XCTAssertTrue(log.waitForNonExistence(timeout: 3)) }
        app.buttons["my-profile"].tap()
        XCTAssertTrue(log.waitForNonExistence(timeout: 3))
        app.buttons["tab-chats"].tap()
        XCTAssertTrue(app.buttons["tab-chats"].isSelected)
        waitFor(field)
        XCTAssertEqual(field.value as? String, draft)
        waitFor(latest)
        snapshot(app, "\(device)-light-chat-tab-returned")

    }

    func testReselectingChatsReturnsToTheConversationList() {
        let app = launch(section: "chats")
        let row = app.buttons["chat-makers"]
        waitFor(row)
        row.tap()
        let log = app.descendants(matching: .any)["chat-messages"].firstMatch
        waitFor(log)

        app.buttons["tab-chats"].tap()
        XCTAssertTrue(log.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["tab-chats"].isSelected)
        XCTAssertTrue(row.isHittable)
        snapshot(app, "\(device)-light-active-tab-chats-root")

        app.buttons["tab-posts"].tap()
        app.buttons["tab-chats"].tap()
        XCTAssertFalse(log.exists, "The reset chat stays closed when returning to its tab")
    }

    func testViewProfileOpensThePerson() {
        let app = launch(section: "chats")
        waitFor(app.buttons["chat-lena"])
        app.buttons["chat-lena"].tap()
        waitFor(app.buttons["view-profile"])
        app.buttons["view-profile"].tap()
        XCTAssertTrue(app.buttons["view-profile"].waitForNonExistence(timeout: 2))
    }

    func testNewChatChooserOpensFromAddButton() {
        let app = launch(section: "chats")
        waitFor(app.buttons["add-fab"])
        app.buttons["add-fab"].tap()
        waitFor(app.staticTexts["Say hello to someone"])
        app.buttons["chooser-lena"].tap()
        waitFor(app.buttons["breadcrumb"])
    }

    // MARK: Chat filter (web chats-filter.spec.ts)

    /// Fixture chats: Christopher (met, unread), Lena (close friend), Friday Makers (group with
    /// someone not met, unread), Sofia (not met).
    private let allChats = ["christopher", "lena", "makers", "sofia"]

    private func shownChats(_ app: XCUIApplication) -> [String] {
        allChats.filter { app.buttons["chat-\($0)"].exists }
    }

    private func openFilter(_ app: XCUIApplication) {
        revealControlsIfNeeded(app)
        waitFor(app.buttons["open-filter"])
        app.buttons["open-filter"].tap()
        waitFor(app.buttons["chats-who-all"])
    }

    private func choose(_ app: XCUIApplication, _ who: String) {
        openFilter(app)
        app.buttons["chats-who-\(who)"].tap()
        app.buttons["filter-apply"].tap()
        XCTAssertTrue(app.buttons["chats-who-all"].waitForNonExistence(timeout: 3))
    }

    private func hintLabel(_ app: XCUIApplication) -> String {
        app.staticTexts["chats-filtered-label"].label
    }

    func testNoProfileTabsAndAllChatsByDefault() {
        let app = launch(section: "chats")
        waitFor(app.buttons["chat-christopher"])
        for scope in ["default", "community", "public"] {
            XCTAssertFalse(app.buttons["chat-scope-\(scope)"].exists, "No profile tab \(scope)")
        }
        for text in ["Sub Community X", "Public profile", "private profile"] {
            XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch.exists, text)
        }
        XCTAssertEqual(shownChats(app), allChats)
        XCTAssertFalse(app.descendants(matching: .any)["chats-filtered-hint"].exists)
        XCTAssertEqual(app.buttons["open-filter"].value as? String ?? "", "")

        // The panel offers All (chosen), Close friends, People you've met, Groups and Unread only.
        openFilter(app)
        XCTAssertTrue(app.buttons["chats-who-all"].isSelected)
        for who in ["close", "met", "groups"] { XCTAssertFalse(app.buttons["chats-who-\(who)"].isSelected) }
        XCTAssertEqual(app.buttons["chats-who-close"].label, "Close friends")
        XCTAssertEqual(app.buttons["chats-who-met"].label, "People you’ve met")
        XCTAssertEqual(app.buttons["chats-who-groups"].label, "Groups")
        XCTAssertEqual(app.buttons["chats-unread-toggle"].label, "Unread only")
    }

    func testEachFilterShowsTheRightChatsWithBadgeHintAndClear() {
        let app = launch(section: "chats")
        waitFor(app.buttons["chat-christopher"])
        let filter = app.buttons["open-filter"]

        choose(app, "close")
        XCTAssertEqual(shownChats(app), ["lena"])
        waitFor(app.descendants(matching: .any)["chats-filtered-hint"])
        XCTAssertEqual(hintLabel(app), "Filtered: Close friends")
        XCTAssertEqual(filter.value as? String, "1 active filter")

        choose(app, "met")
        XCTAssertEqual(shownChats(app), ["christopher", "lena"])
        XCTAssertEqual(hintLabel(app), "Filtered: People you’ve met")
        choose(app, "groups")
        XCTAssertEqual(shownChats(app), ["makers"])
        XCTAssertEqual(hintLabel(app), "Filtered: Groups")

        // Two filters: the badge counts both.
        openFilter(app)
        app.buttons["chats-who-met"].tap()
        app.buttons["chats-unread-toggle"].tap()
        XCTAssertEqual(app.buttons["chats-unread-toggle"].value as? String, "On")
        app.buttons["filter-apply"].tap()
        XCTAssertTrue(app.buttons["chats-who-all"].waitForNonExistence(timeout: 3))
        XCTAssertEqual(shownChats(app), ["christopher"])
        XCTAssertEqual(filter.value as? String, "2 active filters")
        XCTAssertEqual(hintLabel(app), "Filtered: People you’ve met · Unread")

        // Clear returns to All.
        app.buttons["chats-filter-clear"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["chats-filtered-hint"].waitForNonExistence(timeout: 3))
        XCTAssertEqual(shownChats(app), allChats)
        XCTAssertEqual(filter.value as? String ?? "", "")

        // Reset filters in the panel also returns to All.
        choose(app, "groups")
        openFilter(app)
        app.buttons["filter-reset"].tap()
        XCTAssertTrue(app.buttons["chats-who-all"].isSelected)
        app.buttons["filter-apply"].tap()
        XCTAssertEqual(shownChats(app), allChats)
    }

    func testFilterStaysWhileTheAppRunsAndResetsOnLaunch() {
        var app = launch(section: "chats")
        waitFor(app.buttons["chat-christopher"])
        choose(app, "close")
        app.buttons["tab-people"].tap()
        waitFor(app.buttons["tab-chats"])
        app.buttons["tab-chats"].tap()
        waitFor(app.descendants(matching: .any)["chats-filtered-hint"])
        XCTAssertEqual(hintLabel(app), "Filtered: Close friends")
        XCTAssertEqual(shownChats(app), ["lena"])
        app.terminate()

        app = launch(section: "chats")
        waitFor(app.buttons["chat-christopher"])
        XCTAssertFalse(app.descendants(matching: .any)["chats-filtered-hint"].exists)
        XCTAssertEqual(shownChats(app), allChats)
    }

    /// Named screenshots for the web comparison.
    func testChatsScreenshots() {
        for appearance in ["light", "dark"] {
            let app = launch(appearance: appearance, section: "chats")
            waitFor(app.buttons["chat-christopher"])
            Thread.sleep(forTimeInterval: 0.8)
            snapshot(app, "\(device)-\(appearance)-chats")

            // Web state `chats-filtered`: the filter opened, Close friends picked, results shown.
            choose(app, "close")
            waitFor(app.descendants(matching: .any)["chats-filtered-hint"])
            Thread.sleep(forTimeInterval: 0.8)
            snapshot(app, "\(device)-\(appearance)-chats-filtered")
            app.buttons["chats-filter-clear"].tap()
            waitFor(app.buttons["chat-christopher"])

            app.buttons["chat-christopher"].tap()
            waitFor(app.buttons["emoji-toggle"])
            Thread.sleep(forTimeInterval: 0.8)
            snapshot(app, "\(device)-\(appearance)-chat-open")

            app.buttons["emoji-toggle"].tap()
            waitFor(app.descendants(matching: .any).matching(identifier: "emoji-panel").firstMatch)
            Thread.sleep(forTimeInterval: 0.8)
            snapshot(app, "\(device)-\(appearance)-chat-emoji")
            app.terminate()
        }
    }

    /// "‹ Chats", the avatar and name (left-aligned next to the back link) and the call button on
    /// one line, vertically centred (Marco, 30 Nov 2026; web tests/flows/chat-header.spec.ts).
    func testChatHeaderIsOneLeftAlignedLine() {
        let app = launch(section: "chats")
        app.buttons["chat-christopher"].tap()
        let back = app.buttons["breadcrumb"], person = app.buttons["view-profile"], call = app.buttons["chat-call"]
        waitFor(person)
        XCTAssertEqual(person.label, "Christopher")
        XCTAssertTrue(app.buttons["chat-info-open"].exists)
        XCTAssertEqual(back.frame.midY, person.frame.midY, accuracy: 2)
        XCTAssertEqual(call.frame.midY, person.frame.midY, accuracy: 2)
        XCTAssertGreaterThan(person.frame.minX, back.frame.maxX)
        XCTAssertLessThanOrEqual(person.frame.minX - back.frame.maxX, 24)
        snapshot(app, "\(device)-light-chat-profile-header")
        person.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.5))
            .withOffset(CGVector(dx: 20, dy: 0)).tap()
        let met = app.buttons["profile-met-at"]
        waitFor(met)
        XCTAssertTrue(met.label.contains("xHain Hack & Makespace"))
        snapshot(app, "\(device)-light-chat-header-profile")
    }
}
