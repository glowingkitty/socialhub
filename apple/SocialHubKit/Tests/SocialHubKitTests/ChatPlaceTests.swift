import Foundation
import XCTest
@testable import SocialHubKit

final class ChatPlaceTests: XCTestCase {
    func testStructuredPlaceRoundTripsWithTheFullAddressAndOSMIdentifier() throws {
        let selection = MeetingPlace(name: "Canal Repair Café", city: "Berlin", latitude: 52.5321,
                                     longitude: 13.3849, source: "search", category: "cafe",
                                     streetAddress: "Musterstraße 12", postcode: "10115", osmId: "node/42")
        let place = ChatPlace(selection)
        let details = ChatMessageDetails(wire: ["place": place.wire], personId: { $0 })
        XCTAssertEqual(details.place, place)
        XCTAssertEqual(place.wire["street_address"].text, "Musterstraße 12")
        XCTAssertEqual(place.wire["osm_id"].text, "node/42")
        XCTAssertEqual(place.locality, "10115 Berlin")
        XCTAssertEqual(place.googleMapsApp?.scheme, "comgooglemaps")
        let google = try XCTUnwrap(place.googleMaps.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) })
        XCTAssertEqual(google.host, "www.google.com")
        XCTAssertEqual(google.queryItems?.first(where: { $0.name == "query" })?.value, "52.5321,13.3849")
        XCTAssertEqual(google.fragment, "Canal Repair Café")
        let apple = try XCTUnwrap(place.appleMaps.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) })
        XCTAssertEqual(apple.host, "maps.apple.com")
        XCTAssertEqual(apple.queryItems?.first(where: { $0.name == "ll" })?.value, "52.5321,13.3849")
        XCTAssertEqual(apple.queryItems?.first(where: { $0.name == "q" })?.value, "Canal Repair Café")
    }

    func testLegacyPlaceRequiresAnOSMMarkerAndAValidPoint() throws {
        let url = "https://www.openstreetmap.org/?mlat=0&mlon=-13.6"
        let legacy = try XCTUnwrap(ChatPlace.legacy("Old garden\r\n\(url)"))
        XCTAssertEqual(legacy.name, "Old garden")
        XCTAssertEqual(legacy.latitude, 0)
        XCTAssertEqual(legacy.longitude, -13.6)
        XCTAssertNil(legacy.streetAddress)
        XCTAssertNil(ChatPlace.legacy("Old garden\nhttps://www.openstreetmap.org/?mlat=&mlon=0"))
        XCTAssertNil(ChatPlace.legacy("Old garden\nhttps://example.com/?mlat=0&mlon=0"))
        XCTAssertNil(ChatPlace.legacy("Old garden\n\(url)\nA conversation continues"))
        XCTAssertNil(ChatPlace(wire: ["name": "Invalid", "latitude": 91, "longitude": 0]))
    }
}
