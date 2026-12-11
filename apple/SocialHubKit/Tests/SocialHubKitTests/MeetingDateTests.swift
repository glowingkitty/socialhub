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
}
