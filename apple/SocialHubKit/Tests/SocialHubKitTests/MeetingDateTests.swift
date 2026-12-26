import Foundation
import SocialHubKit
import XCTest

final class MeetingDateTests: XCTestCase {
    func testPartialDateKeepsItsPrecision() {
        XCTAssertEqual(MeetingDate.partialValue(year: "2024", month: nil), "2024")
        XCTAssertEqual(MeetingDate.partialValue(year: "2024", month: "06"), "2024-06")
        XCTAssertNil(MeetingDate.partialValue(year: "2024", month: "13"))
        XCTAssertNil(MeetingDate.partialValue(year: "0000", month: nil))
        XCTAssertEqual(MeetingDate.detail("2024"), "2024")
        XCTAssertEqual(MeetingDate.precision("2024-06"), .month)
        XCTAssertEqual(MeetingDate.precision("2024-06-15"), .exact)
        XCTAssertEqual(MeetingDate.summary(MeetingPlace(name: "Workshop", source: "search", date: "2024")),
                       "You met at Workshop · 2024")
    }

    func testWhenSaysWhetherItIsRelative() throws {
        let now = Date()
        let calendar = Calendar.current
        let recent = try XCTUnwrap(calendar.date(byAdding: .day, value: -3, to: now))
        let old = try XCTUnwrap(calendar.date(byAdding: .day, value: -200, to: now))
        let format = ISO8601DateFormatter()
        XCTAssertEqual(MeetingDate.when(format.string(from: recent), now: now)?.relative, true)
        XCTAssertEqual(MeetingDate.when(format.string(from: old), now: now)?.relative, false)
        XCTAssertEqual(MeetingDate.when("2024", now: now)?.text, "2024")
        XCTAssertNil(MeetingDate.when(nil, now: now))
    }
}
