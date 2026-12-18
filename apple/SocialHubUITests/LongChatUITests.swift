import XCTest

final class LongChatUITests: SocialHubUITestCase {
    func testPrependingKeepsTheVisibleMessageInPlace() throws {
        let app = launch(section: "chats", extra: ["-SHLongChatBenchmark", "-SHLongChatPrepend"])
        app.buttons["chat-benchmark-10k"].tap()
        let newest = app.staticTexts["Workshop note 10000: meet at the front entrance."].firstMatch
        waitFor(newest)
        let before = newest.frame.minY
        let prepend = app.buttons["benchmark-prepend"]
        XCTAssertEqual(prepend.value as? String, "benchmark-row-9960")
        prepend.tap()
        let prepended = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "benchmark-row-9920"), object: prepend)
        XCTAssertEqual(XCTWaiter.wait(for: [prepended], timeout: 10), .completed)
        XCTAssertEqual(newest.frame.minY, before, accuracy: 1)
        XCTAssertTrue(newest.isHittable)
    }

    func testSendingInALongChatKeepsTheNewestMessagesVisible() {
        let app = launch(section: "chats", extra: ["-SHLongChatBenchmark"])
        app.buttons["chat-benchmark-10k"].tap()
        let newest = app.staticTexts["Workshop note 10000: meet at the front entrance."].firstMatch
        waitFor(newest)
        // Read older history first so the window is not the newest page, then send.
        let log = app.descendants(matching: .any)["chat-messages"].firstMatch
        for _ in 0..<4 { log.swipeDown() }
        let field = app.descendants(matching: .any)["message-field"].firstMatch
        waitFor(field)
        field.tap()
        field.typeText("Sent from a long chat")
        app.buttons["send-message"].tap()
        let sent = app.staticTexts["Sent from a long chat"].firstMatch
        waitFor(sent)
        XCTAssertTrue(sent.isHittable)
        XCTAssertTrue(newest.waitForExistence(timeout: 3) && newest.isHittable, "The messages before the sent one are on screen, not a blank viewport")
    }

    func testReadAloudContinuesAcrossAnEntirePageOfSkippedMessages() {
        let app = launch(section: "chats", extra: ["-SHLongChatBenchmark", "-SHLongChatReadAloud", "-SHTestReadAloudPlayback"])
        app.buttons["chat-benchmark-10k"].tap()
        let pin = app.buttons["chat-message-pin"]
        waitFor(pin)
        pin.tap()
        let first = app.descendants(matching: .any)["chat-message-row-benchmark-row-9957"]
        waitFor(first)
        let point = first.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        #if os(macOS)
        point.rightClick()
        #else
        point.press(forDuration: 0.62)
        #endif
        let speak = app.buttons["message-action-speak"]
        waitFor(speak)
        speak.tap()
        XCTAssertTrue(first.wait(for: \.isSelected, toEqual: true, timeout: 4))
        let last = app.descendants(matching: .any)["chat-message-row-benchmark-row-9999"]
        XCTAssertTrue(last.wait(for: \.isSelected, toEqual: true, timeout: 12))
        XCTAssertTrue(last.isHittable)
    }

    func testOpeningAtAnOlderUnreadMessageShowsTheDivider() {
        let app = launch(section: "chats", extra: ["-SHLongChatBenchmark", "-SHLongChatUnread"])
        let chat = app.buttons["chat-benchmark-10k"]
        waitFor(chat)
        chat.tap()

        let log = app.descendants(matching: .any)["chat-messages"].firstMatch
        let divider = log.descendants(matching: .any)["chat-unread-divider"].firstMatch
        let first = log.staticTexts["Workshop note 226: meet at the front entrance."].firstMatch
        waitFor(divider)
        waitFor(first)
        XCTAssertTrue(log.frame.contains(divider.frame))
        XCTAssertTrue(log.frame.contains(first.frame))
        XCTAssertLessThan(divider.frame.maxY, first.frame.minY)
        snapshot(app, "\(device)-light-long-chat-unread")
    }

    func testScrollingUpReachesTheFirstMessageAndTheChatStart() {
        let app = launch(section: "chats", extra: ["-SHLongChatBenchmark", "-SHLongChatShort"])
        let chat = app.buttons["chat-benchmark-10k"]
        waitFor(chat)
        chat.tap()
        let log = app.descendants(matching: .any)["chat-messages"].firstMatch
        waitFor(log)
        let start = app.descendants(matching: .any)["chat-start"].firstMatch
        XCTAssertFalse(start.exists)
        for _ in 0..<60 where !start.exists {
            #if os(macOS)
            log.scroll(byDeltaX: 0, deltaY: 2_000)
            #else
            log.swipeDown(velocity: .fast)
            #endif
        }
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["chat-start-person"].exists)
        XCTAssertTrue(app.buttons["disappearing-top"].exists)
        XCTAssertFalse(app.buttons["older-messages"].exists)
        snapshot(app, "\(device)-light-chat-start")
    }

    func testOpeningTenThousandMixedMessages() throws {
        let app = launch(section: "chats", extra: ["-SHLongChatBenchmark"], reduceMotion: false)
        let chat = app.buttons["chat-benchmark-10k"]
        waitFor(chat)
        chat.tap()
        let sample = app.descendants(matching: .any)["benchmark-sample"].firstMatch
        guard sample.waitForExistence(timeout: 30) else {
            XCTFail("The visible-message probe did not publish a sample")
            return
        }
        let fields = sample.label.split(separator: " ").compactMap { Double($0) }
        XCTAssertEqual(fields.count, 2)
        guard fields.count == 2 else { return }
        print("LONG_CHAT rows=10000 open_ms=\(fields[0]) physical_footprint_bytes=\(fields[1])")
        XCTAssertGreaterThan(fields[1], 0)
        snapshot(app, "\(device)-light-long-chat-bottom")
        XCTAssertLessThan(fields[0], 200, "From opening the cached fixture chat to visibility of its newest message")
    }
}
