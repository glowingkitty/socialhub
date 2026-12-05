// Empty texts, listing credits and the community event decoding (web tests/unit/empty-states.spec.ts).
import XCTest
@testable import SocialHubKit

final class GatheringEmptyTests: XCTestCase {
    func testEmptyTextsDependOnAnActiveSearchOrFilter() {
        XCTAssertEqual(GatheringEmpty.text(.event, search: "", filter: .all, interests: []), "There are no events yet.")
        XCTAssertEqual(GatheringEmpty.text(.space, search: " ", filter: .all, interests: []), "There are no spaces yet.")
        XCTAssertEqual(GatheringEmpty.text(.event, search: "xyz", filter: .all, interests: []), "No events match your search.")
        XCTAssertEqual(GatheringEmpty.text(.space, search: "", filter: .all, interests: ["3d-printing"]), "No spaces match your search.")
        XCTAssertEqual(GatheringEmpty.text(.event, search: "", filter: .interested, interests: []), "No events match your search.")
        XCTAssertEqual(GatheringEmpty.text(.event, search: "", filter: .going, interests: []), "You haven’t joined any matching events yet.")
        XCTAssertEqual(GatheringEmpty.text(.space, search: "", filter: .saved, interests: []), "You haven’t saved any matching spaces yet.")
    }

    func testAttributionNamesOpenStreetMapAndTheLicences() {
        XCTAssertEqual(ListingAttribution.text(ListingSource(name: "xHain", url: "https://x-hain.de/")), "")
        let source = ListingSource(name: "OpenStreetMap", url: "https://www.openstreetmap.org/node/1", licence: "ODbL-1.0", sources: [
            ListingContribution(name: "OpenStreetMap", url: "https://www.openstreetmap.org/node/1", licence: "ODbL-1.0"),
            ListingContribution(name: "Wikidata", url: "https://www.wikidata.org/wiki/Q1", licence: "CC0-1.0"),
            ListingContribution(name: "Example", url: "https://example.org/", licence: "operator-published facts"),
        ])
        XCTAssertEqual(ListingAttribution.text(source), "Data: © OpenStreetMap contributors (ODbL), Wikidata (CC0)")
    }

    func testAProfileKeepsItsOwnTextWhenNothingIsFiltered() {
        XCTAssertEqual(GatheringEmpty.text(.event, search: "", filter: .all, interests: [], nothingText: "No events yet."), "No events yet.")
        XCTAssertEqual(GatheringEmpty.text(.event, search: "x", filter: .all, interests: [], nothingText: "No events yet."), "No events match your search.")
    }

    func testSpacesAskForTheNearestFiveHundred() {
        XCTAssertEqual(SpaceViews.publicPath(near: nil), "spaces?limit=500")
        XCTAssertEqual(SpaceViews.publicPath(near: GeoPoint(latitude: 52.52, longitude: 13.405)), "spaces?limit=500&lat=52.52000&lon=13.40500")
    }

    func testASpaceListingCarriesItsWebsiteAndSources() throws {
        let json = #"""
            {"id":"s1","title":"Space","city":"Berlin","saves":0,"saved":false,"website":"https://example.org/",
            "listing_source":{"name":"OpenStreetMap","url":"https://www.openstreetmap.org/node/1","licence":"ODbL-1.0",
            "sources":[{"name":"OpenStreetMap","url":"https://www.openstreetmap.org/node/1","licence":"ODbL-1.0"}]}}
            """#
        let value = try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))
        let space = try XCTUnwrap(SpaceViews.item(value))
        XCTAssertEqual(space.website, "https://example.org/")
        XCTAssertEqual(space.listingSource?.licence, "ODbL-1.0")
        XCTAssertEqual(space.listingSource?.sources?.count, 1)
    }

    /// The staging shape of a community event (`/public/events` community_events, 5 Dec 2026).
    func testACommunityEventDecodes() throws {
        let json = #"""
            {"id":"6dbcf071-4257-5045-88b4-468e5eba4224","kind":"event","visibility":"public","body_access":"available",
            "listing_source":{"name":"Chaos Computer Club Berlin","url":"https://www.berlin.ccc.de/"},
            "item":{"title":"Linux & Löten im CCCB","text":"A workshop.","starts_at":"2026-12-05T13:00:00+01:00",
            "ends_at":"2026-12-05T17:00:00+01:00","timezone":"Europe/Berlin","external":{"url":"https://www.berlin.ccc.de/"},
            "place":{"label":"Chaos Computer Club Berlin","address":"Marienstraße 11, 10117 Berlin","lat_e6":52521940,"lon_e6":13382610}}}
            """#
        let value = try JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))
        let event = try XCTUnwrap(ItemViews.event(value, ownId: nil, hostPerson: nil) { ItemPerson(id: $0, name: $1) })
        XCTAssertEqual(event.latitude ?? 0, 52.52194, accuracy: 0.00001)
        XCTAssertEqual(event.listingSource?.name, "Chaos Computer Club Berlin")
        XCTAssertNil(event.host)
        XCTAssertEqual(Gatherings.filterEvents([event], search: "", goingOnly: false).count, 1)
    }
}
