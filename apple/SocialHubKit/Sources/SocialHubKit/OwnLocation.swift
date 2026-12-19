// Where you are shown to people you've met (docs/specs/people-location.md). Privacy first:
//
// - Your home city is set once (About me). This device notices when you are in another city:
//   Core Location with reduced accuracy, rounded here to a 0.05° grid before anything else sees
//   it, then turned into a city and area name; or a city you pick by hand. A manual pick wins
//   until you ask for your location again.
// - Only the names (city, area, country) are shared, end-to-end encrypted in your private profile
//   that only people you've met can open (core `profile_location_set`). The server never gets
//   coordinates; the coarse point stays on this device to draw the map circle.
//
// Web counterpart: frontend/src/lib/own-location.ts. The app side (Core Location, geocoding,
// UserDefaults, the core call) is AppModel+Location.swift.
import Foundation

public enum OwnLocation {
    public enum Source: String, Codable, Sendable { case home, device, manual }

    public struct Shown: Codable, Equatable, Sendable {
        public var city: String
        public var area: String?
        public var country: String?
        public var source: Source
        /// ms since 1970.
        public var at: Int64
        /// Coarse point for the map circle: never shared.
        public var point: GeoPoint?
        public init(city: String, area: String? = nil, country: String? = nil, source: Source, at: Int64, point: GeoPoint? = nil) {
            self.city = city; self.area = area; self.country = country; self.source = source; self.at = at; self.point = point
        }

        /// What people you've met receive: names only (`profile_location_set`).
        public var wire: JSONValue {
            var fields: [String: JSONValue] = ["city": .string(city), "source": .string(source.rawValue), "at": .number(Double(at))]
            if let area, !area.isEmpty { fields["area"] = .string(area) }
            if let country, !country.isEmpty { fields["country"] = .string(country) }
            return .object(fields)
        }

        /// A connection's shared location (`shared.location`), nil when none or invalid.
        public static func from(wire: JSONValue) -> Shown? {
            guard let city = wire["city"].string?.trimmingCharacters(in: .whitespacesAndNewlines), !city.isEmpty else { return nil }
            return Shown(city: city, area: wire["area"].string, country: wire["country"].string,
                         source: Source(rawValue: wire["source"].string ?? "") ?? .device, at: 0)
        }
    }

    /// Kept on this device (UserDefaults `storageKey`).
    public struct Stored: Codable, Equatable, Sendable {
        public var current: Shown?
        /// "Update when I travel": check the city when People opens (no prompt once allowed).
        public var auto: Bool
        /// Times the "pull down" hint was shown; it stops after `hintTimes` or once the panel opened.
        public var hints: Int
        public var lastCheck: Double
        public init(current: Shown? = nil, auto: Bool = false, hints: Int = 0, lastCheck: Double = 0) {
            self.current = current; self.auto = auto; self.hints = hints; self.lastCheck = lastCheck
        }
        public static func load(_ data: Data?) -> Stored {
            guard let data, let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return Stored() }
            return stored
        }
        public var data: Data? { try? JSONEncoder().encode(self) }
    }

    /// Key in the sealed private settings (`PrivatePrefs`; older builds kept it in UserDefaults).
    public static let storageKey = "socialhub.ownLocation.v1"
    public static let hintTimes = 2
    /// Grid the device position is rounded to before any lookup (about 5 km).
    public static let coarseDegrees = 0.05
    /// Circle around an area, and around a whole city (m).
    public static let areaRadius = 2500.0
    public static let cityRadius = 9000.0
    public static let autoEvery: TimeInterval = 30 * 60
    static let knownCityKm = 30.0

    /// Round a position to the coarse grid: the finest point this app ever keeps.
    public static func coarsen(_ point: GeoPoint) -> GeoPoint {
        func round(_ value: Double) -> Double { ((value / coarseDegrees).rounded() * coarseDegrees * 10_000).rounded() / 10_000 }
        return GeoPoint(latitude: round(point.latitude), longitude: round(point.longitude))
    }

    /// Nearest fixture city within 30 km (offline fallback).
    public static func nearestKnownCity(_ point: GeoPoint, grouper: ListGrouper) -> String? {
        grouper.cityNear(point, maxKm: knownCityKm)
    }

    /// "Berlin Mitte", "Lisbon", or the home city.
    public static func place(_ current: Shown?, home: String?) -> String? {
        if let current {
            if let area = current.area, !area.isEmpty, area != current.city { return L10n.People.placeWithArea(city: current.city, area: area) }
            return current.city
        }
        return home
    }

    public static func radius(_ current: Shown?) -> Double { current?.area?.isEmpty == false ? areaRadius : cityRadius }

    static func same(_ a: String?, _ b: String?) -> Bool {
        (a ?? "").trimmingCharacters(in: .whitespaces).lowercased() == (b ?? "").trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// Whether a change needs sharing (city, area or source differ).
    public static func differs(_ a: Shown?, _ b: Shown?) -> Bool {
        !(same(a?.city, b?.city) && same(a?.area, b?.area) && a?.source == b?.source)
    }

    /// A detected or picked place in your home city (no area) means "home": nothing to share.
    public static func isHome(city: String, area: String?, home: String?) -> Bool {
        guard let home else { return false }
        return (area ?? "").isEmpty && same(PeopleOrder.first(city), PeopleOrder.first(home))
    }
}
