// Post locations people can read and use (owner request, 29 Nov 2026):
// - An exact spot is named on the author's device when they choose it: the venue and city when a
//   named place is within a few dozen metres, otherwise the city. The app gets the candidates from
//   the system's on-device lookups (MapKit points of interest and reverse geocoding); this file
//   turns them into the name. Only the name and the rounded spot are stored in the post.
// - Older posts whose label is the generic "Exact spot" read "Near <city>" or "Pinned spot".
// - Tapping a post's place opens the Posts map centred there (`PostMapFocus`).
//
// Web counterparts: frontend/src/lib/post-place-name.ts, frontend/src/lib/post-place.ts,
// frontend/src/lib/places.ts (KNOWN_CITIES, distanceMetres).
import Foundation

/// One result of a reverse lookup around a spot (closest or most relevant first).
public struct PlaceCandidate: Equatable, Sendable {
    public enum Kind: Sendable {
        /// A named place people go to (café, hackerspace, park, shop…; web `PLACE_KEYS`).
        case venue
        /// The city, town or village itself (web `osm_key: place`).
        case city
        /// Anything else (a street, an address): only its city counts.
        case other
    }

    public var name: String?
    /// The city the result lies in (CLPlacemark `locality`; web `city`/`town`/`village`).
    public var locality: String?
    /// Where the result is; a venue without one (an area of interest around the spot) counts as
    /// at the edge of the venue radius, so a named place nearer the spot wins.
    public var point: GeoPoint?
    public var kind: Kind

    public init(name: String?, locality: String? = nil, point: GeoPoint? = nil, kind: Kind) {
        self.name = name
        self.locality = locality
        self.point = point
        self.kind = kind
    }
}

public enum PostPlaces {
    /// The label older posts stored for an exact spot before spots were named.
    public static let genericSpot = "Exact spot" // i18n-ignore: stored location sentinel
    /// A named place this close to the spot is taken as where the post was written.
    public static let venueRadius: Double = 60
    /// The last fallback when neither a lookup nor a known city names the spot.
    public static var pinnedSpot: String { L10n.Composer.pinnedSpot }
    /// The composer's status while the spot is named (web PostComposer).
    public static var naming: String { L10n.Composer.namingPlace }
    /// Known cities within this distance name a spot offline.
    public static let nearbyCityRadius: Double = 40_000

    /// The cities this app knows (web `KNOWN_CITIES` in places.ts; the fixtures carry the same table).
    public static let knownCities: [String: GeoPoint] = [
        "aarhus": GeoPoint(latitude: 56.1629, longitude: 10.2039),
        "berlin": GeoPoint(latitude: 52.52, longitude: 13.405),
        "bremen": GeoPoint(latitude: 53.0793, longitude: 8.8017),
        "cologne": GeoPoint(latitude: 50.9375, longitude: 6.9603),
        "copenhagen": GeoPoint(latitude: 55.6761, longitude: 12.5683),
        "dresden": GeoPoint(latitude: 51.0504, longitude: 13.7373),
        "hamburg": GeoPoint(latitude: 53.5511, longitude: 9.9937),
        "hannover": GeoPoint(latitude: 52.3759, longitude: 9.732),
        "leipzig": GeoPoint(latitude: 51.3397, longitude: 12.3731),
        "lisbon": GeoPoint(latitude: 38.7223, longitude: -9.1393),
        "munich": GeoPoint(latitude: 48.1351, longitude: 11.582),
        "porto": GeoPoint(latitude: 41.1579, longitude: -8.6291),
        "potsdam": GeoPoint(latitude: 52.3906, longitude: 13.0645),
    ]

    private static func nonEmpty(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }

    /// "Venue, City" or "City" for a spot from lookup results (web `placeName`); nil when none names it.
    public static func placeName(_ candidates: [PlaceCandidate], spot: GeoPoint) -> String? {
        var city: String?
        var venue: (name: String, distance: Double)?
        for candidate in candidates {
            if city == nil {
                city = candidate.kind == .city ? nonEmpty(candidate.name) : nonEmpty(candidate.locality)
            }
            guard candidate.kind == .venue, let name = nonEmpty(candidate.name) else { continue }
            let distance = candidate.point.map { Geo.distanceMetres(spot, $0) } ?? venueRadius
            if distance <= venueRadius && (venue == nil || distance < venue!.distance) { venue = (name, distance) }
        }
        if let venue, let city, venue.name != city { return "\(venue.name), \(city)" }
        return venue?.name ?? city
    }

    /// The closest city this app knows, within 40 km (offline fallback; web `nearestKnownCity`).
    public static func nearestKnownCity(_ spot: GeoPoint, in cities: [String: GeoPoint] = knownCities) -> String? {
        var best: (name: String, distance: Double)?
        for (name, point) in cities.sorted(by: { $0.key < $1.key }) {
            let distance = Geo.distanceMetres(spot, point)
            if distance <= nearbyCityRadius && (best == nil || distance < best!.distance) { best = (name, distance) }
        }
        return best.map { titleCase($0.name) }
    }

    /// The stored name of a spot: the lookup's, else the nearest known city, else "Pinned spot"
    /// (web `nameSpot`).
    public static func name(for spot: GeoPoint, candidates: [PlaceCandidate],
                            cities: [String: GeoPoint] = knownCities) -> String {
        placeName(candidates, spot: spot) ?? nearestKnownCity(spot, in: cities) ?? pinnedSpot
    }

    /// What a post's location says: a named place, never the generic "Exact spot" (web `placeText`).
    public static func placeText(_ location: PostLocation, cities: [String: GeoPoint] = knownCities) -> String {
        if location.precision == "country" { return L10n.Composer.countryPlace(country: location.label) }
        if location.precision == "exact" && location.label == genericSpot {
            let point = GeoPoint(latitude: location.latitude, longitude: location.longitude)
            return nearestKnownCity(point, in: cities).map { "Near \($0)" } ?? pinnedSpot
        }
        return location.label
    }

    /// "Show xHain Hack & Makespace on the map" (web PostCard `.post-location-button`).
    public static func showOnMapLabel(_ location: PostLocation) -> String {
        L10n.Posts.showOnMap(place: placeText(location))
    }

    /// Web `\b\w` upper-casing: the first letter of every word.
    private static func titleCase(_ text: String) -> String {
        var result = ""
        var atWordStart = true
        for character in text {
            let isWord = character.isLetter || character.isNumber || character == "_"
            result += atWordStart && isWord ? character.uppercased() : String(character)
            atWordStart = !isWord
        }
        return result
    }
}

/// Which list a post card is in (web `PostListScope`, 29 Nov 2026): the Posts feed, or one
/// person's profile Posts tab ("me" for one's own). A tapped place opens the map of that list.
public enum PostListScope: Hashable, Sendable {
    case feed
    case profile(String)

    /// The profile whose Posts tab this is (nil: the feed).
    public var profileID: String? {
        if case .profile(let id) = self { return id }
        return nil
    }
}

/// The post whose spot a list's map shows, close up with its pin highlighted and its excerpt
/// open (web `postMapFocus`). `stamp` changes with every tap, so tapping the same place again
/// centres there again; `scope` is the list it was tapped in; `post` is kept so its pin shows even
/// where that map would not list it (e.g. an older own post on the feed map).
public struct PostMapFocus: Equatable, Sendable {
    public var postID: String
    public var point: GeoPoint
    public var stamp: Int
    public var scope: PostListScope
    public var post: Post?

    public init(postID: String, point: GeoPoint, stamp: Int, scope: PostListScope = .feed, post: Post? = nil) {
        self.postID = postID
        self.point = point
        self.stamp = stamp
        self.scope = scope
        self.post = post
    }

    /// Focus on this post (with a place) in that list's map; nil without a place.
    public init?(post: Post, scope: PostListScope, after previous: PostMapFocus?) {
        guard let location = post.location else { return nil }
        self.init(postID: post.id, point: location.point, stamp: (previous?.stamp ?? 0) + 1, scope: scope, post: post)
    }

    /// This focus when it belongs to that list's map (web `focusFor(scope)`), else nil.
    public func forScope(_ scope: PostListScope) -> PostMapFocus? { self.scope == scope ? self : nil }

    /// The posts a list's map pins: the listed ones, plus the tapped post when the list would not
    /// list it otherwise (web PostsOverview `focusedPost`).
    public static func mapPosts(_ listed: [Post], focus: PostMapFocus?) -> [Post] {
        guard let post = focus?.post, post.id == focus?.postID, !listed.contains(where: { $0.id == post.id }) else { return listed }
        return listed + [post]
    }

    /// Web Leaflet zoom 16 (256-pt tiles): the span a map of this width shows, in degrees of longitude.
    public static let zoom: Double = 16
    public static func longitudeSpan(width: Double) -> Double { width * 360 / (256 * pow(2, zoom)) }
}

extension PostCircles {
    /// One's own posts, newest first (web PostsPage `ownPosts`; posts without a date last, in order).
    public static func ownPostsNewestFirst(_ posts: [Post], userID: String) -> [Post] {
        posts.enumerated()
            .filter { $0.element.authorId == userID }
            .map { (offset: $0.offset, post: $0.element, date: $0.element.createdAt ?? ListGrouper.postDate($0.element.time)) }
            .sorted { a, b in
                switch (a.date, b.date) {
                case let (x?, y?) where x != y: return x > y
                case (.some, nil): return true
                case (nil, .some): return false
                default: return a.offset < b.offset
                }
            }
            .map(\.post)
    }

    /// The post right after the latest own one ("Show my older posts"; web PostsPage `olderOwn`).
    public static func olderOwnPost(in posts: [Post], userID: String) -> Post? {
        let own = ownPostsNewestFirst(posts, userID: userID)
        return own.count > 1 ? own[1] : nil
    }
}
