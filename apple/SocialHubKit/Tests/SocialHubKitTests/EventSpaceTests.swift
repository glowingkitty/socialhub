import XCTest
@testable import SocialHubKit

final class EventSpaceTests: XCTestCase {
    private func space(_ id: String, _ title: String, _ address: String, saved: Bool = false) -> SpaceItem {
        SpaceItem(city: "Berlin", id: id, title: title, distance: "", rating: "", image: "", description: "", category: "",
                  visitors: [], saved: saved, address: address, hours: "", x: 0, y: 0)
    }

    func testChoicesOnlyRealSpacesSavedFirstSearchableByNameOrAddress() {
        let spaces = [space("a", "Art Hall", "Kunststraße 1, Berlin"), space("b", "Bike Shed", "Radweg 2, Berlin", saved: true),
                      space("c", "No Address", "")]
        XCTAssertEqual(EventSpace.choices(spaces, query: "", from: nil).map(\.id), ["b", "a"])
        XCTAssertEqual(EventSpace.choices(spaces, query: "kunst", from: nil).map(\.id), ["a"])
        XCTAssertEqual(EventSpace.choices(spaces, query: "bike shed", from: nil).map(\.id), ["b"])
        XCTAssertTrue(EventSpace.choices(spaces, query: "zzz", from: nil).isEmpty)
    }

    func testAnEventsPlaceIsItsSpace() {
        let place = EventSpace.place(at: space("a", "Art Hall", " Kunststraße 1, Berlin "))
        XCTAssertEqual(place.address, "Kunststraße 1, Berlin")
        XCTAssertEqual(place.label, "Art Hall")
        XCTAssertEqual(place.spaceId, "a")
    }

    func testCreationRuleInPersonNeedsAnExistingSpaceOnlineNone() {
        let known: (String) -> Bool = { $0 == "a" }
        XCTAssertEqual(EventSpace.problem(place: nil, online: false, known: known), "address_required")
        XCTAssertEqual(EventSpace.problem(place: EventPlace(address: "Free text 1"), online: false, known: known), "space_required")
        XCTAssertEqual(EventSpace.problem(place: EventPlace(address: "x", spaceId: "gone"), online: false, known: known), "space_required")
        XCTAssertNil(EventSpace.problem(place: EventPlace(address: "x", spaceId: "a"), online: false, known: known))
        XCTAssertNil(EventSpace.problem(place: nil, online: true, known: known))
    }

    func testValidationRefusesAFreeTextPlace() {
        var body = EventBody(title: "Picnic", text: "", startsAt: "2099-01-01T10:00:00+01:00", endsAt: "2099-01-01T12:00:00+01:00",
                             timezone: "Europe/Berlin", place: EventPlace(address: "Somewhere 1"))
        XCTAssertThrowsError(try ItemValidation.check(body, audience: .everyone, invitees: []))
        body.place = EventPlace(address: "Somewhere 1", spaceId: "space-1")
        XCTAssertNoThrow(try ItemValidation.check(body, audience: .everyone, invitees: []))
    }
}
