// Location and place lookups for the contact form, on Apple's frameworks instead of the web's
// OpenStreetMap services: your position (Core Location, asked only when "Add where you met"
// is tapped), nearby named places (MapKit points of interest), place/city/address search
// (MKLocalSearch) and the city of a position (reverse geocoding).
//
// UI tests launch with -SHNoLocation so no permission alert appears (the picker then opens on
// the search, like a denied permission on the web).
//
// Web counterparts: frontend/src/lib/places.ts (currentPosition, nearbyPlaces, searchPlaces,
// searchCities, searchAddresses, cityAt, distanceMetres)
import Foundation
import CoreLocation
import MapKit
import SocialHubKit

/// A nearby place with its kind and distance (web `NearbyPlace`).
struct NearbyPlace: Identifiable, Hashable {
    var id: String
    var place: MeetingPlace
    var kind: String
    var distance: Double
}

/// A "City, Country" suggestion with its centre (web `CityOption`).
struct CityOption: Hashable {
    var label: String
    var point: GeoPoint
}

enum LocationError: Error { case unavailable, denied }

/// One-shot position fix. Requests "when in use" permission the first time.
@MainActor
final class LocationFetcher: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation, Error>?
    private var waitingForAuthorization = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    /// Location is already allowed (and not switched off for UI tests): a lookup never prompts.
    static var isGranted: Bool {
        if ProcessInfo.processInfo.arguments.contains("-SHNoLocation") { return false }
        guard CLLocationManager.locationServicesEnabled() else { return false }
        switch CLLocationManager().authorizationStatus {
        case .authorizedAlways: return true
        #if os(iOS)
        case .authorizedWhenInUse: return true
        #endif
        default: return false
        }
    }

    func current() async throws -> CLLocation {
        if ProcessInfo.processInfo.arguments.contains("-SHNoLocation") { throw LocationError.unavailable }
        guard CLLocationManager.locationServicesEnabled() else { throw LocationError.unavailable }
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            switch manager.authorizationStatus {
            case .notDetermined:
                waitingForAuthorization = true
                manager.requestWhenInUseAuthorization()
            case .denied, .restricted:
                finish(.failure(LocationError.denied))
            default:
                manager.requestLocation()
            }
        }
    }

    private func finish(_ result: Result<CLLocation, Error>) {
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume(with: result)
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        MainActor.assumeIsolated {
            guard self.waitingForAuthorization, status != .notDetermined else { return }
            self.waitingForAuthorization = false
            if status == .denied || status == .restricted {
                self.finish(.failure(LocationError.denied))
            } else {
                self.manager.requestLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let last = locations.last
        MainActor.assumeIsolated {
            if let last { self.finish(.success(last)) } else { self.finish(.failure(LocationError.unavailable)) }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        MainActor.assumeIsolated {
            self.finish(.failure(LocationError.unavailable))
        }
    }
}

@MainActor
enum PlaceLookup {
    static func meetingPlace(_ item: MKMapItem, source: String) -> MeetingPlace {
        let mark = item.placemark
        let street = [mark.thoroughfare, mark.subThoroughfare].compactMap { $0 }.joined(separator: " ")
        let name = item.name ?? (street.isEmpty ? "Pinned place" : street)
        return MeetingPlace(name: name, address: street.isEmpty || street == name ? nil : street,
                            city: mark.locality, country: mark.country,
                            latitude: mark.coordinate.latitude, longitude: mark.coordinate.longitude, source: source)
    }

    static func distance(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        CLLocation(latitude: a.latitude, longitude: a.longitude).distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }

    /// Readable kind from a MapKit category ("MKPOICategoryCafe" → "Cafe").
    static func kind(_ category: MKPointOfInterestCategory?) -> String {
        guard let raw = category?.rawValue else { return "Place" }
        let trimmed = raw.replacingOccurrences(of: "MKPOICategory", with: "")
        var words = ""
        for character in trimmed {
            if character.isUppercase && !words.isEmpty { words.append(" ") }
            words.append(character)
        }
        return words.isEmpty ? "Place" : words.prefix(1).uppercased() + words.dropFirst().lowercased()
    }

    /// Named places around a point, closest first.
    static func nearby(_ point: GeoPoint) async throws -> [NearbyPlace] {
        let center = CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
        let request = MKLocalPointsOfInterestRequest(center: center, radius: 300)
        let response = try await MKLocalSearch(request: request).start()
        let places = response.mapItems.enumerated().map { index, item -> NearbyPlace in
            let place = meetingPlace(item, source: "nearby")
            let distance = place.point.map { Self.distance($0, point) } ?? 0
            return NearbyPlace(id: "\(index)-\(place.name)", place: place, kind: kind(item.pointOfInterestCategory), distance: distance)
        }
        return places.sorted { $0.distance < $1.distance }
    }

    /// Places matching the text near a point.
    static func search(_ text: String, near point: GeoPoint?) async throws -> [MeetingPlace] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        request.resultTypes = [.pointOfInterest, .address]
        if let point {
            request.region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude),
                                                latitudinalMeters: 30_000, longitudinalMeters: 30_000)
        }
        let response = try await MKLocalSearch(request: request).start()
        return Array(response.mapItems.prefix(6)).map { meetingPlace($0, source: "search") }
    }

    /// "City, Country" suggestions for the home cities field.
    static func cities(_ text: String) async throws -> [CityOption] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        request.resultTypes = [.address]
        let response = try await MKLocalSearch(request: request).start()
        var seen = Set<String>()
        var options: [CityOption] = []
        for item in response.mapItems {
            let mark = item.placemark
            guard let city = mark.locality ?? item.name else { continue }
            let label = (mark.country.map { $0 != city ? "\(city), \($0)" : city }) ?? city
            guard !seen.contains(label) else { continue }
            seen.insert(label)
            options.append(CityOption(label: label, point: GeoPoint(latitude: mark.coordinate.latitude, longitude: mark.coordinate.longitude)))
        }
        return Array(options.prefix(5))
    }

    /// Street-level address suggestions near the contact's home city.
    static func addresses(_ text: String, near point: GeoPoint?) async throws -> [HomeAddress] {
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        request.resultTypes = [.address]
        if let point {
            request.region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude),
                                                latitudinalMeters: 40_000, longitudinalMeters: 40_000)
        }
        let response = try await MKLocalSearch(request: request).start()
        return Array(response.mapItems.prefix(5)).map { item in
            let mark = item.placemark
            let street = [mark.thoroughfare, mark.subThoroughfare].compactMap { $0 }.joined(separator: " ")
            let cityLine = [mark.postalCode, mark.locality].compactMap { $0 }.joined(separator: " ")
            let parts = [street, cityLine, mark.country ?? ""].filter { !$0.isEmpty }
            let label = parts.isEmpty ? (item.name ?? text) : parts.joined(separator: ", ")
            return HomeAddress(label: label, street: mark.thoroughfare, housenumber: mark.subThoroughfare,
                               postcode: mark.postalCode, city: mark.locality, country: mark.country,
                               latitude: mark.coordinate.latitude, longitude: mark.coordinate.longitude, source: "search")
        }
    }

    /// "City, Country" of a position (web `cityAt`).
    static func city(at point: GeoPoint) async -> String? {
        let location = CLLocation(latitude: point.latitude, longitude: point.longitude)
        guard let mark = try? await CLGeocoder().reverseGeocodeLocation(location).first, let city = mark.locality else { return nil }
        if let country = mark.country, country != city { return "\(city), \(country)" }
        return city
    }
}
