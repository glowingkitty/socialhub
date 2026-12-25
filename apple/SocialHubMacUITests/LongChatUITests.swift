import XCTest

final class LongChatUITests: XCTestCase {
    func testOpeningAtAnOlderUnreadMessageShowsTheDivider() {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHSection", "chats", "-SHLongChatBenchmark", "-SHLongChatUnread"]
        app.launchWithWindow()
        let row = app.buttons["chat-benchmark-10k"]
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        row.click()

        let log = app.descendants(matching: .any)["chat-messages"].firstMatch
        let divider = log.descendants(matching: .any)["chat-unread-divider"].firstMatch
        let first = log.staticTexts["Workshop note 226: meet at the front entrance."].firstMatch
        XCTAssertTrue(divider.waitForExistence(timeout: 10))
        XCTAssertTrue(first.waitForExistence(timeout: 10))
        XCTAssertTrue(log.frame.contains(divider.frame))
        XCTAssertTrue(log.frame.contains(first.frame))
        XCTAssertLessThan(divider.frame.maxY, first.frame.minY)
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "mac-light-long-chat-unread"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testOpeningTenThousandMixedMessages() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHSection", "chats", "-SHLongChatBenchmark"]
        app.launchWithWindow()
        let row = app.buttons["chat-benchmark-10k"]
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        row.click()
        let sample = app.descendants(matching: .any)["benchmark-sample"].firstMatch
        guard sample.waitForExistence(timeout: 30) else {
            XCTFail("The visible-message probe did not publish a sample")
            return
        }
        let fields = sample.label.split(separator: " ").compactMap { Double($0) }
        XCTAssertEqual(fields.count, 2)
        guard fields.count == 2 else { return }
        print("LONG_CHAT rows=10000 open_ms=\(fields[0]) physical_footprint_bytes=\(fields[1])")
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "mac-light-long-chat-bottom"
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertLessThan(fields[0], 200)
        XCTAssertGreaterThan(fields[1], 0)
    }
}
