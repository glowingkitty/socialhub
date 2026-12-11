// Posts logic shared by the native Posts section and profile post lists: which posts you may
// see (web `visiblePosts`), the list grouping (Nearby = the widening circles of
// CircleOrder.swift by author / Newest), the post
// location choices of the composer, comment authors, and the map pin clustering.
//
// Web counterparts: frontend/src/lib/circles.ts (visiblePosts, relationMatches, canViewPost),
// frontend/src/lib/circle-order.ts, frontend/src/lib/pages/PostsPage.tsx (list groups, publish, map pins),
// frontend/src/lib/post-location.ts, frontend/src/lib/components/PostCard.tsx (commenters),
// frontend/src/lib/components/PeopleMap.tsx (supercluster, radius 60)
import Foundation

// MARK: Filters

/// Relationship filter of the Posts filter panel (web `CircleFilter`).
public enum PostFilter: String, CaseIterable, Sendable {
    case all, close, met, following, discover
    public var label: String {
        switch self {
        case .all: L10n.Posts.filterNearby
        case .close: L10n.Posts.filterClose
        case .met: L10n.Posts.filterMet
        case .following: L10n.Posts.filterFollowing
        case .discover: L10n.Posts.filterDiscover
        }
    }
}

/// Audience filter (web `PostAudienceFilter`).
public enum PostAudienceFilter: String, CaseIterable, Sendable {
    case all, `public`, met, close
    public var label: String {
        switch self {
        case .all: L10n.Posts.visibilityAll
        case .public: L10n.Posts.visibilityPublic
        case .met: L10n.Posts.visibilityMet
        case .close: L10n.Posts.visibilityClose
        }
    }
}

// MARK: Visible posts and their circles

public enum PostCircles {
    /// The viewer's city (web `circleContext`): the shared current city, else Berlin.
    public static func contextCity(_ me: Person) -> String {
        let city = (me.currentCity ?? "").trimmingCharacters(in: .whitespaces)
        return city.isEmpty ? "Berlin" : city
    }

    public static func relationMatches(_ person: Person, _ filter: PostFilter) -> Bool {
        switch filter {
        case .all, .discover: true
        case .close: CircleOrder.relation(person) == .close
        case .met: CircleOrder.isMet(person)
        case .following: person.following
        }
    }

    /// Live posts are only here when the server delivered them and this device could decrypt
    /// them, which already decided who may read them (close friends are the author's private
    /// list, web circles.ts `REAL_BACKEND`).
    public static func canViewPost(_ post: Post, author: Person, own: Bool) -> Bool {
        if post.live == true { return true }
        return own || post.audience == "public" || (author.connected && (post.audience != "close" || author.closeFriend == true))
    }

    public static func latestOwnPost(in posts: [Post], userID: String) -> Post? {
        var latest: Post?
        var latestDate = Date.distantPast
        for post in posts where post.authorId == userID {
            let date = post.createdAt ?? ListGrouper.postDate(post.time) ?? .distantPast
            if latest == nil || date > latestDate {
                latest = post
                latestDate = date
            }
        }
        return latest
    }

    /// The posts a filter shows, in their original order (grouping is `listGroups`, web
    /// `visiblePosts`). Non-public posts only from real connections (demo filler never counts);
    /// the viewer's own posts always show.
    public static func visiblePosts(_ posts: [Post], people: [Person], me: Person, filter: PostFilter = .all,
                                    audience: PostAudienceFilter = .all, search: String = "") -> [Post] {
        var authors: [String: Person] = [:]
        for person in people where authors[person.id] == nil { authors[person.id] = person }
        authors[me.id] = me
        var seen = Set<String>()
        return posts.filter { post in
            guard seen.insert(post.id).inserted, let author = authors[post.authorId] else { return false }
            let own = post.authorId == me.id
            if !own && DemoFiller.isDemoFiller(author) && post.audience != "public" { return false }
            if !canViewPost(post, author: author, own: own) { return false }
            if filter == .discover && post.audience != "public" { return false }
            if !own && !relationMatches(author, filter) { return false }
            if audience != .all && post.audience != audience.rawValue { return false }
            return SearchText.matchesPost(search, post: post, author: author.name)
        }
    }

    /// The list below the posts map: the widening circles by author ("Posts from close friends
    /// nearby" · Berlin, … "Posts from other people"), or by day with the Newest sort.
    public static func listGroups(_ posts: [Post], sort: ListSort, me: Person, authorOf: (String) -> Person?,
                                  grouper: ListGrouper) -> [ListGroup<Post>] {
        if sort == .newest {
            return ListGrouper.groupByNewest(posts, dateOf: { $0.createdAt ?? ListGrouper.postDate($0.time) })
        }
        return CircleOrder.group(.posts, items: posts, personOf: { authorOf($0.authorId) }, here: contextCity(me), grouper: grouper)
    }

    /// Who wrote a comment: the viewer by full or first name, else the person whose id is the
    /// first name in lower case (web PostCard commenter avatars).
    public static func commenterId(_ comment: Comment, me: Person) -> String {
        let first = me.name.split(separator: " ").first.map(String.init) ?? me.name
        if comment.author == me.name || comment.author == first { return me.id }
        return comment.author.lowercased().split(separator: " ").first.map(String.init) ?? comment.author.lowercased()
    }
}

// MARK: Post location

/// The composer's location choice (web `LocationChoice`).
public enum PostLocationChoice: String, CaseIterable, Sendable {
    case city, country, exact, none
}

public struct PostLocationOption: Hashable, Sendable {
    public var label: String
    public var point: GeoPoint
}

public enum PostLocations {
    /// Approximate country centres for country-level posts (never the author's position).
    public static let countryCenters: [String: GeoPoint] = [
        "denmark": GeoPoint(latitude: 56.2639, longitude: 9.5018),
        "france": GeoPoint(latitude: 46.2276, longitude: 2.2137),
        "germany": GeoPoint(latitude: 51.1657, longitude: 10.4515),
        "netherlands": GeoPoint(latitude: 52.1326, longitude: 5.2913),
        "portugal": GeoPoint(latitude: 39.3999, longitude: -8.2245),
        "spain": GeoPoint(latitude: 40.4637, longitude: -3.7492),
    ]

    static func nonEmpty(_ value: String?) -> String? {
        guard let value, !value.isEmpty else { return nil }
        return value
    }

    /// City and country from the profile, so City/Country need no device position at all.
    public static func city(for me: Person, grouper: ListGrouper) -> PostLocationOption? {
        guard let label = nonEmpty(me.currentCity) ?? nonEmpty(me.homeCity) ?? nonEmpty(me.location),
              let point = grouper.knownCity(label) else { return nil }
        return PostLocationOption(label: label, point: point)
    }

    public static func country(for me: Person) -> PostLocationOption? {
        guard let label = nonEmpty(me.country), let point = countryCenters[label.lowercased()] else { return nil }
        return PostLocationOption(label: label, point: point)
    }

    /// Only the chosen precision is stored; "exact" keeps the spot rounded to about 1 m and the
    /// name this device gave it when it was chosen (PostPlaces.swift; "Exact spot" until then).
    public static func location(_ choice: PostLocationChoice, me: Person, exact: GeoPoint?, exactName: String? = nil,
                                grouper: ListGrouper) -> PostLocation? {
        switch choice {
        case .city:
            guard let option = city(for: me, grouper: grouper) else { return nil }
            return PostLocation(precision: "city", label: option.label, latitude: option.point.latitude, longitude: option.point.longitude)
        case .country:
            guard let option = country(for: me) else { return nil }
            return PostLocation(precision: "country", label: option.label, latitude: option.point.latitude, longitude: option.point.longitude)
        case .exact:
            guard let exact else { return nil }
            return PostLocation(precision: "exact", label: nonEmpty(exactName) ?? PostPlaces.genericSpot,
                                latitude: (exact.latitude * 100_000).rounded() / 100_000,
                                longitude: (exact.longitude * 100_000).rounded() / 100_000)
        case .none:
            return nil
        }
    }

    /// "xHain Hack & Makespace", "Berlin", "Portugal (country)", "Near Berlin" for an older
    /// unnamed spot (web `locationText` → `placeText`).
    public static func text(_ location: PostLocation) -> String {
        PostPlaces.placeText(location)
    }
}

extension PostLocation {
    /// Public factory (the synthesized memberwise initializer is internal to the kit).
    public static func make(precision: String, label: String, latitude: Double, longitude: Double) -> PostLocation {
        PostLocation(precision: precision, label: label, latitude: latitude, longitude: longitude)
    }
}

extension Post {
    /// A new post as the composer publishes it (web PostsPage `publish`).
    public static func composed(id: String, authorId: String, text: String, time: String, audience: String,
                                image: String? = nil, imageAlt: String? = nil, video: String? = nil,
                                mediaLayout: String? = nil, location: PostLocation? = nil) -> Post {
        Post(id: id, authorId: authorId, text: text, time: time, audience: audience, image: image, imageAlt: imageAlt,
             video: video, mediaLayout: mediaLayout, ai: nil, liked: false, likes: 0, comments: [], location: location)
    }

    /// Like or unlike: the count follows the state.
    public mutating func toggleLike() {
        liked.toggle()
        likes = max(0, likes + (liked ? 1 : -1))
    }
}

// MARK: Map pins and clustering

/// A post on the map, at its stored precision (web PostsPage `postPins`).
public struct PostPin: Identifiable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var avatar: String
    public var precision: String
    public var place: String
    public var point: GeoPoint
    public init(id: String, name: String, avatar: String, precision: String, place: String, point: GeoPoint) {
        self.id = id; self.name = name; self.avatar = avatar; self.precision = precision; self.place = place; self.point = point
    }

    public static func pins(_ posts: [Post], author: (String) -> Person?) -> [PostPin] {
        posts.compactMap { post in
            guard let location = post.location, let person = author(post.authorId) else { return nil }
            return PostPin(id: post.id, name: "\(person.name): \(String(post.text.prefix(60)))",
                           avatar: person.avatar, precision: location.precision, place: location.label,
                           point: location.point)
        }
    }

    /// Pins to fit on first view: those within 80 km of the current city, else all of them.
    public static func initial(_ pins: [PostPin], center: GeoPoint?, radiusKm: Double = 80) -> [PostPin] {
        guard let center else { return pins }
        let near = pins.filter { Geo.distanceKm(center, $0.point) <= radiusKm }
        return near.isEmpty ? pins : near
    }
}

/// A visible map area (north/south latitudes, west/east longitudes) on a screen of
/// `width` × `height` points, projected like MapKit (Web Mercator).
public struct MapViewport: Equatable, Sendable {
    public var north: Double
    public var south: Double
    public var west: Double
    public var east: Double
    public var width: Double
    public var height: Double
    public init(north: Double, south: Double, west: Double, east: Double, width: Double, height: Double) {
        self.north = north; self.south = south; self.west = west; self.east = east
        self.width = width; self.height = height
    }

    /// From a centre and spans (MapKit `MKCoordinateRegion`).
    public init(center: GeoPoint, latitudeDelta: Double, longitudeDelta: Double, width: Double, height: Double) {
        self.init(north: center.latitude + latitudeDelta / 2, south: center.latitude - latitudeDelta / 2,
                  west: center.longitude - longitudeDelta / 2, east: center.longitude + longitudeDelta / 2,
                  width: width, height: height)
    }

    static func mercatorY(_ latitude: Double) -> Double {
        let clamped = min(max(latitude, -85), 85) * Double.pi / 180
        return log(tan(Double.pi / 4 + clamped / 2))
    }

    /// Screen position (points from the top left) of a coordinate in this viewport.
    public func project(_ point: GeoPoint) -> (x: Double, y: Double) {
        let lonSpan = max(east - west, 1e-9)
        let x = (point.longitude - west) / lonSpan * width
        let top = Self.mercatorY(north)
        let span = max(top - Self.mercatorY(south), 1e-12)
        let y = (top - Self.mercatorY(point.latitude)) / span * height
        return (x, y)
    }
}

/// Pins that merged on screen (or a single pin when `members.count == 1`).
public struct PinCluster: Identifiable, Hashable, Sendable {
    public var members: [PostPin]
    public var point: GeoPoint
    public var id: String { members.map(\.id).joined(separator: "|") }
    public var count: Int { members.count }

    /// All members sit at (nearly) the same spot: zooming in would never split them, so a tap
    /// opens them together (web: cluster expansion zoom beyond 17).
    public var inseparable: Bool {
        guard let first = members.first else { return true }
        return members.allSatisfy { Geo.distanceMetres($0.point, first.point) < 25 }
    }
}

public enum PinClustering {
    /// Greedy screen-space clustering like supercluster (radius 60pt): each pin, in order,
    /// collects every free pin within `radius` points; the cluster sits at their centroid.
    public static func clusters(_ pins: [PostPin], viewport: MapViewport, radius: Double = 60) -> [PinCluster] {
        let projected = pins.map { viewport.project($0.point) }
        var taken = Array(repeating: false, count: pins.count)
        var result: [PinCluster] = []
        for index in pins.indices where !taken[index] {
            taken[index] = true
            var members = [pins[index]]
            let origin = projected[index]
            for other in pins.indices where !taken[other] {
                let dx = projected[other].x - origin.x, dy = projected[other].y - origin.y
                if dx * dx + dy * dy <= radius * radius {
                    taken[other] = true
                    members.append(pins[other])
                }
            }
            let latitude = members.map(\.point.latitude).reduce(0, +) / Double(members.count)
            let longitude = members.map(\.point.longitude).reduce(0, +) / Double(members.count)
            result.append(PinCluster(members: members, point: GeoPoint(latitude: latitude, longitude: longitude)))
        }
        return result
    }

    /// Bounding region of some points, with padding and a minimum span (web fitBounds, maxZoom 14).
    public static func fit(_ points: [GeoPoint], padding: Double = 1.5, minimumSpan: Double = 0.03)
        -> (center: GeoPoint, latitudeDelta: Double, longitudeDelta: Double)? {
        guard let first = points.first else { return nil }
        var minLat = first.latitude, maxLat = first.latitude, minLon = first.longitude, maxLon = first.longitude
        for point in points {
            minLat = min(minLat, point.latitude); maxLat = max(maxLat, point.latitude)
            minLon = min(minLon, point.longitude); maxLon = max(maxLon, point.longitude)
        }
        let center = GeoPoint(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
        return (center, max((maxLat - minLat) * padding, minimumSpan), max((maxLon - minLon) * padding, minimumSpan))
    }
}
