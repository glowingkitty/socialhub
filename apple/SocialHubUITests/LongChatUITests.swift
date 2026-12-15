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

    func testOpeningTenThousandMixedMessages() throws {
        let app = launch(section: "chats", extra: ["-SHLongChatBenchmark"], reduceMotion: false)
        let chat = app.buttons["chat-benchmark-10k"]
        waitFor(chat)
        chat.tap()
        let sample = app.descendants(matching: .any)["benchmark-sample"].firstMatch
        waitFor(sample, timeout: 120)
        let fields = sample.label.split(separator: " ").compactMap { Double($0) }
        XCTAssertEqual(fields.count, 2)
        guard fields.count == 2 else { return }
        print("LONG_CHAT rows=10000 open_ms=\(fields[0]) physical_footprint_bytes=\(fields[1])")
        XCTAssertGreaterThan(fields[1], 0)
        snapshot(app, "\(device)-light-long-chat-bottom")
        XCTAssertLessThan(fields[0], 200, "From opening the cached fixture chat to visibility of its newest message")
    }
}
