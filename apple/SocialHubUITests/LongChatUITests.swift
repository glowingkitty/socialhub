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

    /// Marco, 18 Dec 2026: after sending in a long (paged) chat the log went blank until he scrolled.
    /// Right after the send the previous message and the new one must both be on screen.
    private func openLongChat(_ extra: [String] = []) -> XCUIApplication {
        let app = launch(section: "chats", extra: ["-SHLongChatBenchmark"] + extra)
        app.buttons["chat-benchmark-10k"].tap()
        waitFor(app.staticTexts["Workshop note 10000: meet at the front entrance."].firstMatch)
        return app
    }

    private func assertNewestRowsShown(_ app: XCUIApplication, sent: XCUIElement, previous: String? = nil, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(sent.waitForExistence(timeout: 20), "the sent message is shown", file: file, line: line)
        let log = app.descendants(matching: .any)["chat-messages"].firstMatch
        let composer = app.descendants(matching: .any)["message-composer"].firstMatch
        snapshot(app, "chat-after-send")
        let all = app.descendants(matching: .any).allElementsBoundByIndex
        let around = all.compactMap { e -> (CGFloat, String)? in
            let f = e.frame
            guard f.width > 0, f.height > 0, f.minY >= sent.frame.minY - 60, f.minY <= log.frame.maxY + 80,
                  e.elementType != .other || !e.identifier.isEmpty else { return nil }
            return (f.minY, "\(e.elementType.rawValue):\(e.identifier.prefix(24)):\(e.label.prefix(18)):y\(Int(f.minY))-\(Int(f.maxY))")
        }.sorted { $0.0 < $1.0 }.prefix(24).map(\.1).joined(separator: " | ")
        let detail = "sent \(sent.frame) log \(log.frame) composer \(composer.frame) keyboard \(app.keyboards.firstMatch.exists) around [\(around)]"
        // The newest message sits at the bottom of the log: no blank gap below it.
        XCTAssertTrue(log.frame.contains(sent.frame), "the sent message is inside the log: \(detail)", file: file, line: line)
        XCTAssertLessThan(log.frame.maxY - sent.frame.maxY, 150, "no blank space below the sent message: \(detail)", file: file, line: line)
        let rows = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'chat-message-row-'"))
        let shown = (0..<rows.count).filter { log.frame.intersects(rows.element(boundBy: $0).frame) }
        XCTAssertGreaterThanOrEqual(shown.count, 3, "earlier messages are shown above it, not a blank viewport", file: file, line: line)
        if let previous { XCTAssertTrue(inLog(app, previous).exists, file: file, line: line) }
    }

    /// The chat list keeps a preview of the newest message behind the chat; look only inside the log.
    private func inLog(_ app: XCUIApplication, _ text: String) -> XCUIElement {
        app.descendants(matching: .any)["chat-messages"].firstMatch.staticTexts[text].firstMatch
    }

    private func typeAndSend(_ app: XCUIApplication, _ text: String) {
        let field = app.descendants(matching: .any)["message-field"].firstMatch
        waitFor(field)
        field.tap()
        field.typeText(text)
        app.buttons["send-message"].tap()
    }

    /// Marco, 19 Dec 2026: with his own voice message last, opening the chat showed a blank log.
    private func assertOpensAtTheVoiceMessage(_ extra: [String], lateGrowth: Bool = false) {
        let app = launch(section: "chats", extra: ["-SHLongChatBenchmark", "-SHLongChatLastVoice"] + extra)
        app.buttons["chat-benchmark-10k"].tap()
        let log = app.descendants(matching: .any)["chat-messages"].firstMatch
        waitFor(log)
        let voice = log.buttons.matching(identifier: "voice-play").allElementsBoundByIndex.max { $0.frame.minY < $1.frame.minY }
        XCTAssertNotNil(voice)
        if lateGrowth { sleep(4) }
        let newest = log.buttons.matching(identifier: "voice-play").allElementsBoundByIndex.max { $0.frame.minY < $1.frame.minY }
        XCTAssertTrue(newest?.waitForExistence(timeout: 20) == true, "the last voice message is shown")
        if lateGrowth {
            // The transcript made the bubble taller than the play button's row: its end must sit at the log's bottom.
            let words = log.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Transcript words arriving'")).firstMatch
            XCTAssertTrue(words.waitForExistence(timeout: 10), "the transcript arrived")
            XCTAssertTrue(log.frame.intersects(words.frame), "the transcript is in view: \(words.frame) in \(log.frame)")
            XCTAssertLessThan(log.frame.maxY - words.frame.maxY, 200, "no blank space below the transcript: \(words.frame) in \(log.frame)")
            return
        }
        let frame = newest?.frame ?? .zero
        XCTAssertTrue(log.frame.contains(frame), "the voice message is inside the log: \(frame) in \(log.frame)")
        XCTAssertLessThan(log.frame.maxY - frame.maxY, 200, "no blank space below the voice message: \(frame) in \(log.frame)")
    }

    func testOpeningAChatWhoseLastMessageIsYourVoiceMessageShowsIt() {
        assertOpensAtTheVoiceMessage([])
    }

    func testOpeningAGroupWhoseLastMessageIsYourVoiceMessageShowsIt() {
        assertOpensAtTheVoiceMessage(["-SHLongChatGroup"])
    }

    func testATranscriptArrivingAfterOpeningKeepsTheVoiceMessageInView() {
        assertOpensAtTheVoiceMessage(["-SHLongChatLateTranscript"], lateGrowth: true)
    }

    /// Marco, 20 Dec 2026: tapping the message field blanked the whole history above the composer.
    func testTheKeyboardOpeningTypingAndClosingKeepsTheNewestMessagesVisible() {
        let app = openLongChat()
        let newest = "Workshop note 10000: meet at the front entrance."
        let field = app.descendants(matching: .any)["message-field"].firstMatch
        waitFor(field)
        field.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "the keyboard opened")
        sleep(2)
        assertNewestRowsShown(app, sent: inLog(app, newest))
        field.typeText("A long line that wraps over several lines in the composer so it grows taller than one line, and keeps growing while the keyboard is open")
        sleep(1)
        assertNewestRowsShown(app, sent: inLog(app, newest))
        // Close the keyboard: a tap on the log dismisses it, a drag on the keyboard edge is the fallback.
        app.descendants(matching: .any)["chat-messages"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        if app.keyboards.firstMatch.exists {
            let top = app.keyboards.firstMatch.frame.minY
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: (top + 20) / app.frame.height))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.99)))
        }
        sleep(2)
        assertNewestRowsShown(app, sent: inLog(app, newest))
    }

    /// Marco, 20 Dec 2026: a long-press with the keyboard open squashed the menu into a strip and
    /// left a blurred empty screen. The menu opens in full, Reply works and the typed text stays.
    func testLongPressingAMessageWithTheKeyboardOpenShowsReplyAndKeepsTheDraft() {
        let app = openLongChat()
        let field = app.descendants(matching: .any)["message-field"].firstMatch
        waitFor(field)
        field.tap()
        field.typeText("Was meinst du?") // i18n-ignore: UI test fixture
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 10), "the keyboard is open")
        let message = inLog(app, "Workshop note 10000: meet at the front entrance.")
        XCTAssertTrue(message.waitForExistence(timeout: 10))
        message.press(forDuration: 1.0)
        let reply = app.buttons["message-action-reply"]
        XCTAssertTrue(reply.waitForExistence(timeout: 10), "Reply is shown")
        XCTAssertTrue(reply.isHittable, "Reply can be tapped: \(reply.frame)")
        XCTAssertGreaterThan(reply.frame.height, 20, "the menu is not squashed: \(reply.frame)")
        reply.tap()
        XCTAssertTrue(app.buttons["chat-reply-preview"].waitForExistence(timeout: 5), "the quote is attached")
        XCTAssertEqual(app.descendants(matching: .any)["message-field"].firstMatch.value as? String, "Was meinst du?",
                       "the draft is still there") // i18n-ignore: UI test fixture
    }

    func testSendingInALongChatKeepsTheNewestMessagesVisible() {
        let app = openLongChat()
        typeAndSend(app, "Sent from a long chat")
        assertNewestRowsShown(app, sent: inLog(app, "Sent from a long chat"),
                              previous: "Workshop note 10000: meet at the front entrance.")
        // Again: the optimistic row is replaced by its stored copy.
        typeAndSend(app, "A second one")
        assertNewestRowsShown(app, sent: inLog(app, "A second one"),
                              previous: "Sent from a long chat")
    }

    func testSendingWhileScrolledUpBringsTheNewestMessagesBack() {
        let app = openLongChat()
        let log = app.descendants(matching: .any)["chat-messages"].firstMatch
        for _ in 0..<6 { log.swipeDown() }
        typeAndSend(app, "Sent while scrolled up")
        assertNewestRowsShown(app, sent: inLog(app, "Sent while scrolled up"))
    }

    func testSendingAVoiceMessageInALongChatKeepsTheNewestMessagesVisible() {
        let app = openLongChat(["-SHTestVoice"])
        let before = app.buttons.matching(identifier: "voice-play").count
        let mic = app.buttons["voice-record"].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        mic.press(forDuration: 3, thenDragTo: mic)
        let voice = app.buttons.matching(identifier: "voice-play").element(boundBy: before)
        assertNewestRowsShown(app, sent: voice)
    }

    func testSendingAnImageInALongChatKeepsTheNewestMessagesVisible() {
        let app = openLongChat(["-SHTestChatCamera"])
        app.buttons["chat-camera-button"].tap()
        waitFor(app.descendants(matching: .any)["chat-media-composer"])
        waitFor(app.buttons["Preview attachment 1"])
        app.buttons["Send"].tap()
        let grids = app.descendants(matching: .any).matching(identifier: "chat-media-grid")
        waitFor(grids.firstMatch, timeout: 60)
        let newest = grids.allElementsBoundByIndex.max { $0.frame.minY < $1.frame.minY } ?? grids.firstMatch
        assertNewestRowsShown(app, sent: newest)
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
