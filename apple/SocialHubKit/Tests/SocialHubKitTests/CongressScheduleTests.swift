import Foundation
import XCTest
@testable import SocialHubKit

final class CongressScheduleTests: XCTestCase {
    func testCalendarSessionsUseHamburgTimeAndKeepUnknownRoomsEmpty() throws {
        let data = Data("""
        {
          "scheduleUrl": "https://events.ccc.de/congress/2026/hub/en/schedule/",
          "sessions": [{
            "id": "test", "title": "Community session", "organizer": "Glowing Kitty",
            "startsAt": "2026-12-29T15:00:00Z", "endsAt": "2026-12-29T16:00:00Z",
            "url": "https://events.ccc.de/congress/2026/hub/en/event/test/"
          }]
        }
        """.utf8)
        let events = try CongressSchedule.events(from: data)
        XCTAssertEqual(events.map(\.id), ["40c3", "40c3-test"])
        XCTAssertNil(events[0].parentEventId)
        XCTAssertEqual(events[1].parentEventId, "40c3")
        XCTAssertEqual(events[1].time, "16:00–17:00")
        XCTAssertEqual(events[1].venue, "")
        XCTAssertEqual(events[1].host, "Glowing Kitty")
        XCTAssertEqual(CongressSchedule.day("2026-12-27T23:30:00Z"), "2026-12-28")
    }

    func testLegacyCommunityPlaceNormalizesAddressAndCityForSharedMembership() {
        let first = CommunityPlace(address: " 5 Workshop Street", city: "Berlin")
        let second = CommunityPlace(address: "5 workshop  street", city: "berlin")
        XCTAssertEqual(first.id, second.id)
        XCTAssertNotEqual(first.id, CommunityPlace(address: first.address, city: "Potsdam").id)
    }
}
