// Kit tests for Events and Spaces: map clustering/fit maths, groups, familiar-face text and new
// records. They run only on Marco's Mac (apple/README.md "Build and test on the Mac"), never in the cloud or on the dev server.
import XCTest
@testable import SocialHubKit

final class EventsTests: XCTestCase {
    func testCatalogImagesUseOnlyPublicListingIDs() throws {
        let api = try XCTUnwrap(URL(string: "https://example.test/api"))
        let fixtures = try SocialHubKitTests.fixtures()
        var event = fixtures.events[0]
        event.id = "377e1578-6ab1-4ad3-834a-e5664e1b4e01"
        event.live = true
        event.latitude = 52.52
        event.longitude = 13.38
        event.audience = .met
        XCTAssertNil(CatalogMapImages.url(api: api, event: event))
        event.audience = .everyone
        event.addressHidden = true
        XCTAssertEqual(CatalogMapImages.url(api: api, event: event)?.absoluteString,
                       "https://example.test/api/public/map-images/event/\(event.id)")
        event.longitude = nil
        XCTAssertNil(CatalogMapImages.url(api: api, event: event))

        var space = fixtures.spaces[0]
        space.id = "a41b16a3-f8d5-48a2-b7bd-a5d2746765a2"
        space.latitude = 52.52
        space.longitude = 13.38
        XCTAssertNil(CatalogMapImages.url(api: api, space: space))
        space.live = true
        XCTAssertEqual(CatalogMapImages.url(api: api, space: space)?.absoluteString,
                       "https://example.test/api/public/map-images/space/\(space.id)")
    }

    func testMercatorRoundTrips() {
        for latitude in [-60.0, 0, 52.52, 70] {
            XCTAssertEqual(Mercator.latitude(Mercator.y(latitude)), latitude, accuracy: 1e-9)
        }
        XCTAssertEqual(Mercator.longitude(Mercator.x(13.405)), 13.405, accuracy: 1e-9)
        XCTAssertEqual(Mercator.y(0), 0.5, accuracy: 1e-12)
    }

    func testViewportZoomMatchesSlippyMapLevels() {
        let viewport = MapClustering.viewport(center: GeoPoint(latitude: 52.52, longitude: 13.4), zoom: 15, width: 402, height: 249)
        XCTAssertEqual(viewport.zoom, 15, accuracy: 1e-9)
        XCTAssertEqual(viewport.longitudeDelta, 402 / (256 * pow(2, 15)) * 360, accuracy: 1e-12)
    }

    func testNearbyPlacesMergeWhenZoomedOutAndSplitWhenZoomedIn() {
        let points = [
            ClusterPoint(id: "a", point: GeoPoint(latitude: 52.4964, longitude: 13.4304)),
            ClusterPoint(id: "b", point: GeoPoint(latitude: 52.4838, longitude: 13.4317)),
            ClusterPoint(id: "far", point: GeoPoint(latitude: 52.3995, longitude: 13.0671)),
        ]
        let out = MapClustering.viewport(center: GeoPoint(latitude: 52.5, longitude: 13.4), zoom: 10, width: 402, height: 249)
        let merged = MapClustering.clusters(points, viewport: out)
        XCTAssertEqual(merged.count, 2)
        let bubble = merged.first { $0.isCluster }
        XCTAssertEqual(bubble?.memberIds.sorted(), ["a", "b"])
        XCTAssertEqual(bubble?.count, 2)

        let close = MapClustering.viewport(center: GeoPoint(latitude: 52.49, longitude: 13.43), zoom: 15, width: 402, height: 249)
        XCTAssertTrue(MapClustering.clusters(points, viewport: close).allSatisfy { !$0.isCluster })

        // The selected place never hides inside a bubble.
        XCTAssertTrue(MapClustering.clusters(points, viewport: out, excluded: ["a"]).allSatisfy { !$0.isCluster })

        guard let bubble, let expanded = MapClustering.expansion(of: bubble, points: points, from: out) else {
            return XCTFail("Expected a zoom that separates the cluster")
        }
        XCTAssertGreaterThan(expanded.zoom, out.zoom)
        XCTAssertEqual(MapClustering.clusters(points.filter { $0.id != "far" }, viewport: expanded).count, 2)
    }

    func testIdenticalAndNearlyIdenticalPlacesStayGroupedAtMaximumZoom() {
        let point = GeoPoint(latitude: 52.5132, longitude: 13.4537)
        let points = [
            ClusterPoint(id: "first", point: point),
            ClusterPoint(id: "second", point: point),
            ClusterPoint(id: "nearby", point: GeoPoint(latitude: 52.5132, longitude: 13.45371))
        ]
        let zoomedOut = MapClustering.viewport(center: point, zoom: 12, width: 402, height: 874)
        let closest = MapClustering.viewport(center: point, zoom: 19, width: 402, height: 874)
        let fit = MapClustering.fit([point, point], width: 390, height: 844,
                                    padding: ClusterPadding(top: 150, left: 60, bottom: 170, right: 130))
        XCTAssertEqual(fit.center, point)
        let clusters = MapClustering.clusters(points, viewport: zoomedOut)
        XCTAssertEqual(clusters.count, 1)
        XCTAssertEqual(clusters.first?.count, 3)
        if let cluster = clusters.first {
            XCTAssertNil(MapClustering.expansion(of: cluster, points: points, from: zoomedOut))
        }
        XCTAssertEqual(MapClustering.clusters(points, viewport: closest).first?.memberIds, ["first", "second", "nearby"])
    }

    func testFitShowsEveryPlaceInsideThePaddedArea() {
        let places = [GeoPoint(latitude: 52.5132, longitude: 13.4537), GeoPoint(latitude: 52.4838, longitude: 13.4317),
                      GeoPoint(latitude: 52.5262, longitude: 13.4362)]
        let padding = ClusterPadding(top: 84, left: 60, bottom: 30, right: 130)
        let viewport = MapClustering.fit(places, width: 402, height: 249, padding: padding)
        XCTAssertLessThanOrEqual(viewport.zoom, 16)
        XCTAssertEqual(viewport.zoom, viewport.zoom.rounded(), accuracy: 1e-9)
        let world = viewport.worldSize
        let cx = Mercator.x(viewport.center.longitude) * world, cy = Mercator.y(viewport.center.latitude) * world
        for place in places {
            let x = Mercator.x(place.longitude) * world - cx + 201
            let y = Mercator.y(place.latitude) * world - cy + 124.5
            XCTAssertGreaterThanOrEqual(x, padding.left - 0.5)
            XCTAssertLessThanOrEqual(x, 402 - padding.right + 0.5)
            XCTAssertGreaterThanOrEqual(y, padding.top - 0.5)
            XCTAssertLessThanOrEqual(y, 249 - padding.bottom + 0.5)
        }
        XCTAssertEqual(MapClustering.fit([places[0]], width: 402, height: 249).zoom, 15, accuracy: 1e-9)
        let berlin = GeoPoint(latitude: 52.52, longitude: 13.405)
        XCTAssertEqual(MapClustering.focus(places + [GeoPoint(latitude: 51.33, longitude: 12.34)], around: berlin).count, 3)
    }

    func testEventGroupsAndSortsMatchTheWeb() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        let grouper = ListGrouper(knownCities: fixtures.knownCities)
        let nearby = Gatherings.eventGroups(fixtures.events, sort: .nearby, grouper: grouper, here: "Berlin",
                                            pointOf: { Gatherings.eventPoint($0, fixtures: fixtures) })
        XCTAssertEqual(nearby.first?.heading, ListHeading(kicker: "Events nearby", title: "Berlin"))
        XCTAssertEqual(nearby.first?.items.first?.title, "Neurodivergent Crafting Night")
        XCTAssertEqual(nearby.dropFirst().first?.heading?.kicker, "Events around")
        let upcoming = Gatherings.eventGroups(fixtures.events, sort: .upcoming, grouper: grouper, here: "Berlin",
                                              pointOf: { Gatherings.eventPoint($0, fixtures: fixtures) })
        XCTAssertEqual(upcoming.first?.heading?.title, "Today")
        let named = Gatherings.eventGroups(fixtures.events, sort: .name, grouper: grouper, here: "Berlin",
                                           pointOf: { Gatherings.eventPoint($0, fixtures: fixtures) })
        XCTAssertEqual(named.count, 1)
        XCTAssertNil(named.first?.heading)
        XCTAssertEqual(named.first?.items.first?.title, "A Table for Everyone")
        let spaces = Gatherings.spaceGroups(fixtures.spaces, sort: .nearby, grouper: grouper, here: "Berlin",
                                            pointOf: { Gatherings.point($0, fixtures: fixtures) })
        XCTAssertEqual(spaces.first?.heading, ListHeading(kicker: "Spaces nearby", title: "Berlin"))
    }

    func testFiltersAndFamiliarFaces() throws {
        let fixtures = try SocialHubKitTests.fixtures()
        XCTAssertEqual(Gatherings.filterEvents(fixtures.events, search: "", goingOnly: true).map(\.id), ["drawing-circle"])
        XCTAssertEqual(Gatherings.filterEvents(fixtures.events, search: "makespace", goingOnly: false).map(\.id), ["crafting"])
        XCTAssertEqual(Gatherings.filterSpaces(fixtures.spaces, search: "", savedOnly: true).map(\.id), ["studio"])
        XCTAssertEqual(Gatherings.detailLabel(kind: .event, names: ["Christopher Lee", "Marco", "Lena"], going: false),
                       "Christopher and 2 others are going")
        XCTAssertEqual(Gatherings.detailLabel(kind: .space, names: ["Amina", "Sofia"], going: false), "Amina and 1 other were here")
        XCTAssertEqual(Gatherings.detailLabel(kind: .event, names: [], going: true), "You’re going")
        XCTAssertEqual(Gatherings.cardLabel(kind: .space, names: ["Lena"], going: false), "Lena was here")
        XCTAssertEqual(Gatherings.cardLabel(kind: .space, names: [], going: false), "Make this your next place")
    }

    func testLegacyPlaceWithoutCoordinatesUsesIllustratedMap() {
        let legacy = SpaceItem(id: "x", title: "", distance: "", rating: "", image: "", description: "", category: "",
                               visitors: [], saved: false, address: "", hours: "", x: 0, y: 100, latitude: nil, longitude: nil)
        XCTAssertEqual(Gatherings.point(legacy).latitude, 52.478, accuracy: 1e-9)
    }
}
