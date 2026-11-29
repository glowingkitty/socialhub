// Post places (owner request, 29 Nov 2026): an exact spot is named on this device when the author
// picks "Use my current location" ("Venue, City" when a named place is within 60 m, else the
// city), and tapping a post's place opens the Posts map centred close up on it with that post's
// pin highlighted. The lookups are the system's own (MapKit points of interest and CLGeocoder
// reverse geocoding: an allowed platform-service difference to the web's Photon lookup); the
// naming rules are SocialHubKit/PostPlaces.swift. Only the name and the rounded spot are stored.
//
// Web counterparts: frontend/src/lib/post-place-name.ts (nameSpot), frontend/src/lib/post-place.ts
// (showPostOnMap, postMapFocus), frontend/src/lib/components/PostComposer.tsx ("Naming the place…").
import Foundation
import CoreLocation
import MapKit
import SocialHubKit

extension AppModel {
    /// Open the Posts map centred close up on this post's spot with its pin highlighted (web
    /// `showPostOnMap`): from any section, without a detail panel.
    func showPostOnMap(_ post: Post) {
        guard let location = post.location else { return }
        postMenu = nil
        overlay = .none
        postMapFocus = PostMapFocus(postID: post.id, point: GeoPoint(latitude: location.latitude, longitude: location.longitude),
                                    stamp: (postMapFocus?.stamp ?? 0) + 1)
        mapMode.insert(.posts)
        if section != .posts { select(.posts) }
        routes[.posts] = []
    }

    /// The map closed (back to the list or grid): the focus goes (web `clearPostMapFocus`).
    func clearPostMapFocus() {
        if postMapFocus != nil { postMapFocus = nil }
    }
}

/// Names an exact spot on this device (web `nameSpot`).
enum PostSpotNamer {
    /// The stored name: the lookups' "Venue, City" or city, else the nearest known city, else
    /// "Pinned spot". Gives up on the lookups after 6 s (offline or slow), like the web.
    static func name(_ spot: GeoPoint) async -> String {
        PostPlaces.name(for: spot, candidates: await candidates(spot))
    }

    static func candidates(_ spot: GeoPoint) async -> [PlaceCandidate] {
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-SHUITest") {
            // UI tests: synthetic lookup results (no network, the same as posts-place.spec.ts).
            return arguments.contains("-SHTestPlaces") ? testCandidates : []
        }
        return await withTaskGroup(of: [PlaceCandidate]?.self) { group in
            group.addTask { await lookUp(spot) }
            group.addTask {
                try? await Task.sleep(for: .seconds(6))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first ?? []
        }
    }

    /// A street next to the spot and the hackerspace 7 m away (web posts-place.spec.ts).
    static let testCandidates: [PlaceCandidate] = [
        PlaceCandidate(name: "Mainzer Straße", locality: "Berlin", point: GeoPoint(latitude: 52.5131, longitude: 13.4536), kind: .other),
        PlaceCandidate(name: "xHain Hack & Makespace", locality: "Berlin", point: GeoPoint(latitude: 52.51325, longitude: 13.45375), kind: .venue),
    ]

    /// Points of interest people go to (not benches, parking or toilets; web `SKIP`).
    private static var skipped: [MKPointOfInterestCategory] {
        [.parking, .restroom, .atm, .evCharger, .gasStation, .publicTransport, .police, .fireStation]
    }

    /// The city from reverse geocoding (and its area of interest, a park or venue at the spot),
    /// then the named places within 60 m.
    private static func lookUp(_ spot: GeoPoint) async -> [PlaceCandidate] {
        async let city = geocoded(spot)
        async let venues = pointsOfInterest(spot)
        return await city + venues
    }

    private static func geocoded(_ spot: GeoPoint) async -> [PlaceCandidate] {
        let location = CLLocation(latitude: spot.latitude, longitude: spot.longitude)
        guard let placemark = try? await CLGeocoder().reverseGeocodeLocation(location).first else { return [] }
        return [PlaceCandidate(name: placemark.locality, kind: .city)]
            + (placemark.areasOfInterest ?? []).map { PlaceCandidate(name: $0, locality: placemark.locality, kind: .venue) }
    }

    private static func pointsOfInterest(_ spot: GeoPoint) async -> [PlaceCandidate] {
        let request = MKLocalPointsOfInterestRequest(center: CLLocationCoordinate2D(latitude: spot.latitude, longitude: spot.longitude),
                                                     radius: PostPlaces.venueRadius)
        request.pointOfInterestFilter = MKPointOfInterestFilter(excluding: skipped)
        guard let items = try? await MKLocalSearch(request: request).start().mapItems else { return [] }
        return items.map { item in
            let point = item.placemark.coordinate
            return PlaceCandidate(name: item.name, locality: item.placemark.locality,
                                  point: GeoPoint(latitude: point.latitude, longitude: point.longitude), kind: .venue)
        }
    }
}
