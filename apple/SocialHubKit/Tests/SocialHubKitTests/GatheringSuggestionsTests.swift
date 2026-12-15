// The events and spaces the shared place picker suggests: events only from 2 h before they start
// until 2 h after they end (3 h assumed without an end time), spaces always, each with its type
// label. Fake clock: every check passes `now`.
//
// Web counterpart: frontend/tests/unit/gathering-suggestions.spec.ts (gathering-geo.ts)
import XCTest
@testable import SocialHubKit

final class GatheringSuggestionsTests: XCTestCase {
    // xHain Robotics Night, Sat 6 Dec 2026 19:00–21:00 in Berlin (UTC+1): 18:00–20:00 UTC.
    let robotics = GatheringTiming.event(startsAt: "2026-12-06T19:00:00+01:00", endsAt: "2026-12-06T21:00:00+01:00")

    private func at(_ utc: String) -> Date {
        ISO8601DateFormatter().date(from: "2026-12-06T\(utc):00Z")!
    }
    private func label(_ timing: GatheringTiming, _ now: Date) -> String? {
        PrivateProfile.gatheringLabel(timing, now: now)
    }

    func testAnEventIsHiddenUntil2HoursBeforeItStarts() {
        XCTAssertNil(label(robotics, at("15:59")))
        XCTAssertEqual(label(robotics, at("16:00")), "Event · starts in 2 h")
    }

    func testInsideThePreWindowItSaysWhenItStarts() {
        XCTAssertEqual(label(robotics, at("16:50")), "Event · starts in 1 h")
        XCTAssertEqual(label(robotics, at("17:20")), "Event · starts in 40 min")
        XCTAssertEqual(label(robotics, at("17:59")), "Event · starts in 1 min")
    }

    func testDuringTheEventItIsOnNow() {
        XCTAssertEqual(label(robotics, at("18:00")), "Event · now")
        XCTAssertEqual(label(robotics, at("19:59")), "Event · now")
    }

    func testUpTo2HoursAfterTheEndItSaysWhenItEnded() {
        XCTAssertEqual(label(robotics, at("20:00").addingTimeInterval(30)), "Event · just ended")
        XCTAssertEqual(label(robotics, at("20:25")), "Event · ended 25 min ago")
        XCTAssertEqual(label(robotics, at("21:00")), "Event · ended 1 h ago")
        XCTAssertEqual(label(robotics, at("22:00")), "Event · ended 2 h ago")
    }

    func testLaterThan2HoursAfterTheEndItIsHidden() {
        XCTAssertNil(label(robotics, at("22:01")))
        XCTAssertNil(label(robotics, at("23:59").addingTimeInterval(11 * 3600)))
    }

    func testAnEventWithoutAnEndTimeIsAssumedToLast3Hours() {
        XCTAssertEqual(PrivateProfile.assumedEventDuration, 3 * 3600)
        let open = GatheringTiming.event(startsAt: "2026-12-06T19:00:00+01:00", endsAt: nil)
        XCTAssertEqual(label(open, at("20:30")), "Event · now")
        XCTAssertEqual(label(open, at("21:30")), "Event · ended 30 min ago")
        XCTAssertEqual(label(open, at("23:00")), "Event · ended 2 h ago")
        XCTAssertNil(label(open, at("23:01")))
        // Without a readable start time an event is never suggested.
        XCTAssertNil(label(.event(startsAt: nil, endsAt: nil), at("18:00")))
    }

    func testTheSameInstantReadsTheSameInAnyOffset() {
        let utc = GatheringTiming.event(startsAt: "2026-12-06T18:00:00Z", endsAt: "2026-12-06T20:00:00Z")
        let tokyo = GatheringTiming.event(startsAt: "2026-12-07T03:00:00+09:00", endsAt: "2026-12-07T05:00:00+09:00")
        for now in [at("15:59"), at("17:20"), at("19:00"), at("21:00"), at("22:01")] {
            XCTAssertEqual(label(utc, now), label(robotics, now))
            XCTAssertEqual(label(tokyo, now), label(robotics, now))
        }
    }

    func testASpaceIsAlwaysSuggestedWithItsKind() {
        for now in [at("00:00"), at("19:00"), Date(timeIntervalSince1970: 1_900_000_000)] {
            XCTAssertEqual(label(.space(kind: "Hackerspace"), now), "Space · hackerspace")
            XCTAssertEqual(label(.space(kind: nil), now), "Space")
        }
    }

    func testThePickerSuggestsTheSpaceWhileItsEventIsHidden() throws {
        let here = GeoPoint(latitude: 52.512781, longitude: 13.449798)
        let places = [
            GatheringPlace(place: MeetingPlace(name: "xHain Robotics Night", latitude: 52.512781, longitude: 13.449798, source: "nearby"), gathering: robotics),
            GatheringPlace(place: MeetingPlace(name: "xHain hack+makespace", latitude: 52.5129, longitude: 13.4499, source: "nearby"), gathering: .space(kind: "Hackerspace")),
        ]
        let during = try XCTUnwrap(PrivateProfile.nearestGathering(to: here, in: places, now: at("19:00")))
        XCTAssertEqual(during.place.name, "xHain Robotics Night")
        XCTAssertEqual(during.label, "Event · now")
        let nextDay = try XCTUnwrap(PrivateProfile.nearestGathering(to: here, in: places, now: at("12:00").addingTimeInterval(24 * 3600)))
        XCTAssertEqual(nextDay.place.name, "xHain hack+makespace")
        XCTAssertEqual(nextDay.label, "Space · hackerspace")
        XCTAssertLessThan(nextDay.distance, 300)
        XCTAssertNil(PrivateProfile.nearestGathering(to: GeoPoint(latitude: 52.53, longitude: 13.40), in: places, now: at("19:00")))
    }
    func testASpaceThatIsAlsoOnTheMapIsListedOnceWithTheMapCity() {
        let space = MeetingPlace(name: "xHain Hack & Makespace", address: "Grünberger Straße 16, Berlin", latitude: 52.5132, longitude: 13.4537, source: "nearby")
        let found = [
            MeetingPlace(name: "Café Kreuzberg", city: "Berlin", latitude: 52.51345, longitude: 13.45402, source: "nearby"),
            MeetingPlace(name: "xHain Hack & Makespace", address: "Grünberger Straße 14", city: "Berlin", country: "Germany", latitude: 52.51321, longitude: 13.45371, source: "nearby"),
        ]
        let merged = PrivateProfile.mergeGatheringVenue(space, into: found)
        XCTAssertEqual(merged.duplicate, 1)
        XCTAssertEqual(merged.place.name, "xHain Hack & Makespace")
        XCTAssertEqual(merged.place.address, "Grünberger Straße 16, Berlin")
        XCTAssertEqual(merged.place.city, "Berlin")
        XCTAssertEqual(merged.place.country, "Germany")
        XCTAssertEqual(merged.place.latitude, 52.5132)
        // An event at the venue (another name) or a namesake further away keeps the map place.
        let event = MeetingPlace(name: "Neurodivergent Crafting Night", latitude: 52.5132, longitude: 13.4537, source: "nearby")
        XCTAssertNil(PrivateProfile.mergeGatheringVenue(event, into: found).duplicate)
        let far = MeetingPlace(name: "xHain Hack & Makespace", latitude: 52.5142, longitude: 13.4537, source: "nearby")
        XCTAssertNil(PrivateProfile.mergeGatheringVenue(far, into: found).duplicate)
    }
}

final class CatalogVenueTests: XCTestCase {
    func testEventViewKeepsTheMatchedSpace() throws {
        let view: JSONValue = ["id": "test-event", "body_access": "available", "space_id": "test-space",
                               "item": ["title": "Open workshop", "text": "", "starts_at": "2027-01-03T14:00:00Z",
                                        "ends_at": "2027-01-03T17:00:00Z", "timezone": "Europe/Berlin"]]
        let event = try XCTUnwrap(ItemViews.event(view, ownId: nil, hostPerson: nil, person: ItemPerson.init(id:name:)))
        XCTAssertEqual(event.spaceId, "test-space")
    }

    func testPhotoNoticeCanBeSentWithoutContactEmail() {
        let target = CatalogRemovalTarget(kind: .photo, id: "test-photo")
        let request = RemovalRequest(explanation: "This is my photo.", goodFaith: true, target: target)
        XCTAssertTrue(request.isReady)
        XCTAssertEqual(request.args["reason"].text, "image_copyright")
        XCTAssertEqual(request.args["target"]["kind"].text, "space_photo")
        XCTAssertEqual(request.args["target"]["id"].text, "test-photo")
    }
}
