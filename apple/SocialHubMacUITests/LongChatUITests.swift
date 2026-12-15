import XCTest

final class LongChatUITests: XCTestCase {
    func testOpeningTenThousandMixedMessages() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-SHUITest", "-SHFixtures", "-SHReduceMotion", "-SHSection", "chats", "-SHLongChatBenchmark"]
        app.launch()
        let row = app.buttons["chat-benchmark-10k"]
        XCTAssertTrue(row.waitForExistence(timeout: 20))
        row.click()
        let sample = app.descendants(matching: .any)["benchmark-sample"].firstMatch
        XCTAssertTrue(sample.waitForExistence(timeout: 120))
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
