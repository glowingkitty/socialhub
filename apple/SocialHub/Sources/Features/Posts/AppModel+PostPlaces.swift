// Post places (owner request, 29 Nov 2026): an exact spot is named on this device when the author
// picks their own spot or a pin in the shared place picker ("Venue, City" when a named place is within 60 m, else the
// city), and tapping a post's place opens the map of the list it was tapped in (the Posts feed,
// or the profile's own Posts tab map) centred close up on it with that post's pin highlighted.
// The lookups are the system's own (MapKit points of interest and CLGeocoder reverse geocoding: an allowed platform-service difference to the web's Photon lookup); the
// naming rules are SocialHubKit/PostPlaces.swift. Only the name and the rounded spot are stored.
//
// Web counterparts: frontend/src/lib/post-place-name.ts (nameSpot), frontend/src/lib/post-place.ts
// (showPostOnMap, postMapFocus), frontend/src/lib/components/PostComposer.tsx ("Naming the place…").
import Foundation
import CoreLocation
import MapKit
import SocialHubKit

extension AppModel {
    /// Show this post on the map of the list it was tapped in (web `showPostOnMap(post, scope)`,
    /// owner report 29 Nov 2026), centred close up on its spot with its pin highlighted and its
    /// excerpt open. The Posts feed (and cards outside a list) use the Posts map; a profile's Posts
    /// tab switches that tab to its own map and stays on the profile.
    func showPostOnMap(_ post: Post, scope: PostListScope = .feed) {
        guard let focus = PostMapFocus(post: post, scope: scope, after: postMapFocus) else { return }
        postMenu = nil
        overlay = .none
        postMapFocus = focus
        if let personId = scope.profileID {
            // Stay on the profile: its Posts tab shows its own map. An own-post link (e.g. "Show my
            // older posts") keeps the list; leave it like the map button does.
            var views = profileViews[personId] ?? ProfileViews(postsGrid: personId != "me")
            views.tab = .posts
            views.postsMap = true
            profileViews[personId] = views
            if personId == "me" { clearOwnPostTarget() }
            return
        }
        mapMode.insert(.posts)
        if section != .posts { select(.posts) }
        routes[.posts] = []
    }

    /// A list's map closed (back to the list or grid): its focus goes (web `clearPostMapFocus`).
    /// Returns the post that was shown, so the list can bring it back into view.
    @discardableResult
    func clearPostMapFocus(in scope: PostListScope) -> String? {
        guard let focus = postMapFocus?.forScope(scope) else { return nil }
        postMapFocus = nil
        return focus.postID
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
        PlaceCandidate(name: "Mainzer Straße", locality: "Berlin", point: GeoPoint(latitude: 52.5131, longitude: 13.4536), kind: .other), // i18n-ignore: sample place names
        PlaceCandidate(name: "xHain Hack & Makespace", locality: "Berlin", point: GeoPoint(latitude: 52.51325, longitude: 13.45375), kind: .venue), // i18n-ignore: sample place names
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
