import XCTest
@testable import SocialHubKit

final class EventActionsTests: XCTestCase {
    let link = URL(string: "https://example.org/?panel=event:ev1#events")!

    private func item(timezone: String = "Europe/Berlin") -> EventItem {
        var item = EventItem(host: nil, hostId: "p1", id: "ev1", title: "Game night", venue: "Café Kosmos", spaceId: "",
                             date: "", time: "", image: "", description: "Bring a game.", category: "", attendees: [],
                             going: false, address: "Spreeufer 1, Berlin", x: 0, y: 0, latitude: 52.5, longitude: 13.4)
        item.startsAt = "2030-12-05T19:00:00+01:00"
        item.endsAt = "2030-12-05T22:00:00+01:00"
        item.body = EventBody(title: "Game night", text: "Bring a game.", startsAt: item.startsAt!, endsAt: item.endsAt!,
                              timezone: timezone)
        return item
    }

    func testPrefillKeepsInstantZoneAndLocation() {
        let prefill = CalendarPrefill(event: item(), link: link)
        XCTAssertEqual(prefill.title, "Game night")
        XCTAssertEqual(prefill.timeZone.identifier, "Europe/Berlin")
        XCTAssertEqual(prefill.start, ItemDates.date("2030-12-05T18:00:00Z"))
        XCTAssertEqual(prefill.end, ItemDates.date("2030-12-05T21:00:00Z"))
        XCTAssertEqual(prefill.location, "Café Kosmos, Spreeufer 1, Berlin")
        XCTAssertEqual(prefill.latitude, 52.5)
        XCTAssertEqual(prefill.longitude, 13.4)
        XCTAssertEqual(prefill.url, link)
        XCTAssertEqual(prefill.notes, "Bring a game.")
        let ics = prefill.ics(uid: "ev1")
        XCTAssertTrue(ics.contains("DTSTART:20301205T180000Z"))
        XCTAssertTrue(ics.contains("LOCATION:Café Kosmos\\, Spreeufer 1\\, Berlin"))
        XCTAssertTrue(ics.contains("GEO:52.5;13.4"))
        XCTAssertTrue(ics.contains("URL:\(link.absoluteString)"))
    }

    func testHiddenAddressLeavesNoLocationOrCoordinates() {
        var hidden = item()
        hidden.addressHidden = true // latitude/longitude are then the area circle's centre
        let prefill = CalendarPrefill(event: hidden, link: link)
        XCTAssertEqual(prefill.location, "")
        XCTAssertNil(prefill.latitude)
        XCTAssertNil(prefill.longitude)
        XCTAssertFalse(prefill.ics(uid: "ev1").contains("GEO:"))
    }

    func testMissingEndLastsOneHour() {
        var open = item(timezone: "America/New_York")
        open.endsAt = nil
        let prefill = CalendarPrefill(event: open, link: link)
        XCTAssertEqual(prefill.end.timeIntervalSince(prefill.start), 3600)
        XCTAssertEqual(prefill.timeZone.identifier, "America/New_York")
    }

    func testDirectionsUseCoordinatesAndName() {
        let place = MapDestination(name: "Café Kosmos", address: "Spreeufer 1, Berlin", latitude: 52.5, longitude: 13.4)
        XCTAssertEqual(place.googleApp?.absoluteString, "comgooglemaps://?daddr=52.5,13.4")
        XCTAssertEqual(place.googleWeb?.absoluteString,
                       "https://www.google.com/maps/dir/?api=1&destination=52.5,13.4#Caf%C3%A9%20Kosmos")
        let typed = MapDestination(name: "", address: "Spreeufer 1", latitude: nil, longitude: nil)
        XCTAssertEqual(typed.name, "Spreeufer 1")
        XCTAssertEqual(typed.appleMaps?.absoluteString, "maps://?daddr=Spreeufer%201")
    }
}
