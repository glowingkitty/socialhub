// Location and place lookups for the contact form, on Apple's frameworks instead of the web's
// OpenStreetMap services: your position (Core Location, asked only when "Add where you met"
// is tapped), nearby named places (MapKit points of interest), place/city/address search
// (MKLocalSearch) and the city of a position (reverse geocoding).
//
// UI tests launch with -SHNoLocation so no permission alert appears (the picker then opens on
// the search, like a denied permission on the web), or with `-SHTestSpot <lat>,<lon>` for a fixed
// position; `-SHTestPlaces` gives synthetic nearby places and reverse lookups (no network), like
// the web tests' mocked place services. The post composer uses the same picker and lookups.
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

    /// `coarse`: reduced accuracy (about 3 km), enough to know the city (people-location.md).
    init(coarse: Bool = false) {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = coarse ? kCLLocationAccuracyReduced : kCLLocationAccuracyHundredMeters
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
        if let spot = PlaceLookup.testSpot { return CLLocation(latitude: spot.latitude, longitude: spot.longitude) }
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
    /// UI tests: the fixed position of `-SHTestSpot 52.5132,13.4537` (like Playwright's setGeolocation).
    nonisolated static var testSpot: GeoPoint? {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-SHUITest"), let index = arguments.firstIndex(of: "-SHTestSpot"),
              arguments.indices.contains(index + 1) else { return nil }
        let parts = arguments[index + 1].split(separator: ",").compactMap { Double($0) }
        return parts.count == 2 ? GeoPoint(latitude: parts[0], longitude: parts[1]) : nil
    }

    /// UI tests: synthetic lookups instead of MapKit (`-SHTestPlaces`), else none at all.
    nonisolated static var testing: Bool { ProcessInfo.processInfo.arguments.contains("-SHUITest") && testSpot != nil }
    nonisolated static var testPlaces: Bool { ProcessInfo.processInfo.arguments.contains("-SHTestPlaces") }

    /// The hackerspace 7 m from the test spot and a café further away (web contact-helpers `mockPlaces`).
    static func testNearby(_ point: GeoPoint) -> [NearbyPlace] {
        guard testPlaces else { return [] }
        let places = [
            (MeetingPlace(name: "xHain Hack & Makespace", address: "Grünberger Straße 16", city: "Berlin", country: "Germany", // i18n-ignore: test fixture or place name format
                          latitude: 52.51325, longitude: 13.45375, source: "nearby",
                          category: "Hackerspace", streetAddress: "Grünberger Straße 16", postcode: "10243", // i18n-ignore: test fixture
                          osmId: "node/42"), "Hackerspace"), // i18n-ignore: test fixture
            (MeetingPlace(name: "Café Mainzer", address: "Mainzer Straße 3", city: "Berlin", country: "Germany", // i18n-ignore: test fixture or place name format
                          latitude: 52.5139, longitude: 13.4545, source: "nearby"), "Cafe"),
        ]
        return places.enumerated().map { index, entry in
            NearbyPlace(id: "\(index)-\(entry.0.name)", place: entry.0, kind: entry.1, distance: distance(entry.0.point!, point))
        }.sorted { $0.distance < $1.distance }
    }

    static func meetingPlace(_ item: MKMapItem, source: String) -> MeetingPlace {
        let mark = item.placemark
        let street = [mark.thoroughfare, mark.subThoroughfare].compactMap { $0 }.joined(separator: " ")
        let name = item.name ?? (street.isEmpty ? L10n.Places.pinned : street)
        return MeetingPlace(name: name, address: street.isEmpty || street == name ? nil : street,
                            city: mark.locality, country: mark.country,
                            latitude: mark.coordinate.latitude, longitude: mark.coordinate.longitude, source: source,
                            category: item.pointOfInterestCategory.map { kind($0) },
                            streetAddress: street.isEmpty ? nil : street, postcode: mark.postalCode)
    }

    static func distance(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        CLLocation(latitude: a.latitude, longitude: a.longitude).distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }

    /// Readable kind from a MapKit category ("MKPOICategoryCafe" → "Cafe").
    static func kind(_ category: MKPointOfInterestCategory?) -> String {
        guard let raw = category?.rawValue else { return L10n.Places.kindPlace }
        let trimmed = raw.replacingOccurrences(of: "MKPOICategory", with: "")
        var words = ""
        for character in trimmed {
            if character.isUppercase && !words.isEmpty { words.append(" ") }
            words.append(character)
        }
        return words.isEmpty ? L10n.Places.kindPlace : words.prefix(1).uppercased() + words.dropFirst().lowercased()
    }

    /// Named places around a point, closest first.
    static func nearby(_ point: GeoPoint) async throws -> [NearbyPlace] {
        if testing { return testNearby(point) }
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
        if testing { return testNearby(testSpot!).map(\.place).filter { $0.name.localizedCaseInsensitiveContains(text) } }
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
        if testing {
            return text.lowercased().hasPrefix("berl") ? [CityOption(label: "Berlin, Germany", point: GeoPoint(latitude: 52.52, longitude: 13.405))] : [] // i18n-ignore: test fixture or place name format
        }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        request.resultTypes = [.address]
        let response = try await MKLocalSearch(request: request).start()
        var seen = Set<String>()
        var options: [CityOption] = []
        for item in response.mapItems {
            let mark = item.placemark
            guard let city = mark.locality ?? item.name else { continue }
            let label = (mark.country.map { $0 != city ? "\(city), \($0)" : city }) ?? city // i18n-ignore: test fixture or place name format
            guard !seen.contains(label) else { continue }
            seen.insert(label)
            options.append(CityOption(label: label, point: GeoPoint(latitude: mark.coordinate.latitude, longitude: mark.coordinate.longitude)))
        }
        return Array(options.prefix(5))
    }

    /// Street-level address suggestions near the contact's home city.
    static func addresses(_ text: String, near point: GeoPoint?) async throws -> [HomeAddress] {
        if testing { return [] }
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

    /// City, area ("Mitte") and country of an already coarsened position (people-location.md;
    /// web `reverseArea`). The system geocoder runs on Apple's services, never ours.
    static func area(at point: GeoPoint) async -> (city: String, area: String?, country: String?)? {
        if testing { return testPlaces ? ("Berlin", "Mitte", "Germany") : nil } // i18n-ignore: test fixture or place name format
        let location = CLLocation(latitude: point.latitude, longitude: point.longitude)
        guard let mark = try? await CLGeocoder().reverseGeocodeLocation(location).first, let city = mark.locality else { return nil }
        let area = mark.subLocality.flatMap { $0 == city ? nil : $0 }
        return (city, area, mark.country)
    }

    /// A city or a city area for "where you are shown" (web `searchShownPlaces`).
    static func shownPlaces(_ text: String) async throws -> [(city: String, area: String?, country: String?, point: GeoPoint)] {
        if testing {
            guard text.lowercased().hasPrefix("hamb") else { return [] }
            return [("Hamburg", nil, "Germany", GeoPoint(latitude: 53.5511, longitude: 9.9937)), // i18n-ignore: test fixture or place name format
                    ("Hamburg", "St. Pauli", "Germany", GeoPoint(latitude: 53.55, longitude: 9.96))] // i18n-ignore: test fixture or place name format
        }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = text
        request.resultTypes = [.address]
        let response = try await MKLocalSearch(request: request).start()
        var seen = Set<String>()
        var options: [(city: String, area: String?, country: String?, point: GeoPoint)] = []
        for item in response.mapItems {
            let mark = item.placemark
            guard let city = mark.locality else { continue }
            let area = mark.subLocality.flatMap { $0 == city ? nil : $0 }
            guard seen.insert("\(city)|\(area ?? "")").inserted else { continue }
            options.append((city, area, mark.country, GeoPoint(latitude: mark.coordinate.latitude, longitude: mark.coordinate.longitude)))
        }
        return Array(options.prefix(6))
    }

    /// "City, Country" of a position (web `cityAt`).
    static func city(at point: GeoPoint) async -> String? {
        if testing { return testPlaces ? "Berlin, Germany" : nil } // i18n-ignore: test fixture or place name format
        let location = CLLocation(latitude: point.latitude, longitude: point.longitude)
        guard let mark = try? await CLGeocoder().reverseGeocodeLocation(location).first, let city = mark.locality else { return nil }
        if let country = mark.country, country != city { return "\(city), \(country)" } // i18n-ignore: test fixture or place name format
        return city
    }
}
