import XCTest
@testable import SocialHubKit

/// Launch regression (TestFlight 202612191215 and 202612191509 crashed on every start): the app
/// decodes the bundled demo fixtures and the stored local data at launch and stops if that fails.
/// Data written by an earlier build has no key for a field added later, so new fields must decode
/// when their key is missing.
final class LaunchDecodeTests: XCTestCase {
    /// An event as the previous build (202612182100) and the demo fixtures store it: no `interested`.
    private let storedEvent = """
    {"id":"e1","title":"Repair café","venue":"Hall","spaceId":"s1","date":"Sat","time":"18:00",
     "image":"","description":"","category":"meetup","attendees":[],"going":true,"address":"Street 1",
     "x":0.5,"y":0.5,"rsvp":{"going":3,"connectionsGoing":[]}}
    """

    func testAnEventStoredWithoutInterestedDecodes() throws {
        let event = try JSONDecoder().decode(EventItem.self, from: Data(storedEvent.utf8))
        XCTAssertFalse(event.interested)
        XCTAssertTrue(event.going)
        XCTAssertEqual(event.rsvp?.interested, 0)
    }

    func testInterestedRoundTripsAsAPlainBool() throws {
        var event = try JSONDecoder().decode(EventItem.self, from: Data(storedEvent.utf8))
        event.interested = true
        let data = try JSONEncoder().encode(event)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["interested"] as? Bool, true)
        XCTAssertTrue(try JSONDecoder().decode(EventItem.self, from: data).interested)
    }

    /// The bundled fixtures the app loads at launch (SocialHubApp.swift) decode, events included.
    func testBundledFixturesDecodeAtLaunch() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        XCTAssertFalse(fixtures.events.isEmpty)
        XCTAssertTrue(fixtures.events.allSatisfy { !$0.interested })
    }
}
