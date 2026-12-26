// The public People directory (docs/specs/message-requests.md "Public profiles in People"):
// every signed-up account that didn't hide itself, for everyone (signed-out visitors and
// guests included). Entries carry public fields only (username, public name, public city, the
// distance in km from the viewer's city, picture/background versions, whether they take
// message requests). Here: the entry model, its card (`Person`), the paged loader state
// (pages of 24 via `offset`/`next_offset`, deduplicated by id), the `near` parameter (the
// viewer's city centre rounded to one decimal; never stored by the server), the order
// (nearest city first, then cities without a distance, then "Around the world"), and the small
// JSON cache the app keeps in its Caches folder so the last pages show at once.
//
// Web counterparts: frontend/src/lib/public-directory.ts (load, cache, order, toPerson),
// frontend/src/lib/pages/PeoplePage.tsx (public profiles in Other people, filler after the last page),
// frontend/src/lib/circle-order.ts (distance-ordered circle-e sections)
import Foundation

/// One entry of `GET /public/people` (core op `directory`) or `directory_person`.
public struct DirectoryPerson: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var username: String
    /// Public display name (the server falls back to the username).
    public var name: String
    /// Public city (text), nil when none.
    public var city: String?
    /// Whole km from the viewer's city; nil without a city centre on either side.
    public var distanceKm: Int?
    public var photoVersion: Int?
    public var backgroundVersion: Int?
    /// The public background's crop in wire form (`BackgroundCrop(wire:)`), or nil.
    public var backgroundCrop: JSONValue?
    /// Whether they take message requests (the Message button shows only then).
    public var messageRequests: Bool
    /// Their public signing key: the generated avatar (docs/specs/generated-avatars.md).
    public var signingPublicKey: String?
    /// Only when one person is fetched (`directory_person`, `/public/people/{id}`): their public
    /// "about me" and public links (nil: not sent).
    public var filterProfile: PeopleFilterProfile? = nil
    public var interests: JSONValue? = nil
    public var about: String? = nil
    public var links: [PublicLink]? = nil
    /// …and the About me story's public items, in order (AboutStory.swift).
    public var story: [StoryItem]? = nil

    enum CodingKeys: String, CodingKey {
        case id, username, name, city, about, links, story
        case distanceKm = "distance_km", photoVersion = "photo_version", backgroundVersion = "background_version"
        case backgroundCrop = "background_crop", messageRequests = "message_requests"
        case signingPublicKey = "signing_public_key"
        case filterProfile = "filter_profile", interests
    }

    public init(id: String, username: String, name: String, city: String? = nil, distanceKm: Int? = nil,
                photoVersion: Int? = nil, backgroundVersion: Int? = nil, backgroundCrop: JSONValue? = nil,
                messageRequests: Bool = true, signingPublicKey: String? = nil) {
        self.id = id; self.username = username; self.name = name; self.city = city; self.distanceKm = distanceKm
        self.photoVersion = photoVersion; self.backgroundVersion = backgroundVersion
        self.backgroundCrop = backgroundCrop; self.messageRequests = messageRequests
        self.signingPublicKey = signingPublicKey
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        username = try c.decode(String.self, forKey: .username)
        let name = try c.decodeIfPresent(String.self, forKey: .name)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.name = name.isEmpty ? username : name
        let city = try c.decodeIfPresent(String.self, forKey: .city)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.city = city.isEmpty ? nil : city
        distanceKm = try c.decodeIfPresent(Double.self, forKey: .distanceKm).map { Int($0.rounded()) }
        photoVersion = try c.decodeIfPresent(Int.self, forKey: .photoVersion)
        backgroundVersion = try c.decodeIfPresent(Int.self, forKey: .backgroundVersion)
        let crop = try c.decodeIfPresent(JSONValue.self, forKey: .backgroundCrop)
        backgroundCrop = crop?.isNull == true ? nil : crop
        messageRequests = try c.decodeIfPresent(Bool.self, forKey: .messageRequests) ?? true
        signingPublicKey = try c.decodeIfPresent(String.self, forKey: .signingPublicKey)
        filterProfile = try c.decodeIfPresent(PeopleFilterProfile.self, forKey: .filterProfile)
        interests = try c.decodeIfPresent(JSONValue.self, forKey: .interests)
        about = try c.decodeIfPresent(String.self, forKey: .about)?.trimmingCharacters(in: .whitespacesAndNewlines)
        links = try c.decodeIfPresent(JSONValue.self, forKey: .links).map(PublicLink.list)
        story = try c.decodeIfPresent(JSONValue.self, forKey: .story).map { StoryItem.list($0, visibility: .everyone) }
    }

    /// The public background's crop (default when the entry has none).
    public var crop: BackgroundCrop { backgroundCrop.map { BackgroundCrop(wire: $0) } ?? .default }
}

/// One page: the people and where the next page starts (nil: no more pages).
public struct DirectoryPage: Codable, Equatable, Sendable {
    public var people: [DirectoryPerson]
    public var nextOffset: Int?
    enum CodingKeys: String, CodingKey { case people, nextOffset = "next_offset" }
    public init(people: [DirectoryPerson], nextOffset: Int? = nil) { self.people = people; self.nextOffset = nextOffset }

    public init(_ json: JSONValue) throws {
        self = try JSONDecoder().decode(DirectoryPage.self, from: JSONEncoder().encode(json))
    }
}

/// The paged loader: what is shown, where the next page starts, and whether the dummy filler
/// may show yet (only after the last page, or when loading failed).
public struct PublicDirectoryState: Codable, Equatable, Sendable {
    public var near: String?
    public var people: [DirectoryPerson] = []
    /// Offset of the next page; nil after the last page.
    public var nextOffset: Int?
    /// At least one page (or the cache) is in.
    public var loaded = false
    /// A page request is running (not cached).
    public var loading = false
    /// The last request failed (not cached).
    public var failed = false
    /// The shown list belongs to another city than `near`: the first page replaces it instead of
    /// merging into it (the old list stays on screen until then). Never saved.
    public var replacing = false

    enum CodingKeys: String, CodingKey { case near, people, nextOffset = "next_offset", loaded }

    public init(near: String? = nil) { self.near = near }

    /// More pages to load.
    public var hasMore: Bool { !loaded || nextOffset != nil }

    /// The dummy filler shows only after the directory has no more pages or failed; until then
    /// a loading row stands where it would be.
    public var fillerReady: Bool { failed || (loaded && nextOffset == nil) }

    /// Start a page request: returns its offset, or nil when one is running or there is no
    /// more. `refresh` reloads from the first page (the cached pages stay shown meanwhile).
    public mutating func begin(refresh: Bool = false) -> Int? {
        guard !loading else { return nil }
        let offset: Int?
        if refresh || !loaded { offset = 0 } else { offset = nextOffset }
        guard let offset else { return nil }
        loading = true
        failed = false
        return offset
    }

    /// A page arrived. Later pages append, skipping ids already shown. Offset 0 is a refresh:
    /// it replaces the list, but keeps further cached pages when the first page didn't change
    /// (web `loadDirectory`), so nothing jumps.
    public mutating func apply(_ page: DirectoryPage, offset: Int) {
        var seen = Set<String>()
        var fresh: [DirectoryPerson] = []
        for person in page.people where seen.insert(person.id).inserted { fresh.append(person) }
        if offset == 0 {
            if replacing || people.isEmpty {
                people = fresh
                nextOffset = page.nextOffset
                replacing = false
            } else {
                // Refresh in place: cards the server still returns keep their position and take
                // the fresh data; cards inside the refreshed range it no longer returns go;
                // genuinely new ones follow the refreshed block. Nothing visible is reshuffled.
                let covered = page.nextOffset ?? Int.max
                let freshByID = Dictionary(fresh.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                let known = Set(people.map(\.id))
                var head: [DirectoryPerson] = []
                var tail: [DirectoryPerson] = []
                for (index, existing) in people.enumerated() {
                    if let updated = freshByID[existing.id] {
                        if index < covered { head.append(updated) } else { tail.append(updated) }
                    } else if index >= covered {
                        tail.append(existing)
                    }
                }
                people = head + fresh.filter { !known.contains($0.id) } + tail
                if tail.isEmpty { nextOffset = page.nextOffset }
            }
        } else {
            let shown = Set(people.map(\.id))
            people += fresh.filter { !shown.contains($0.id) }
            nextOffset = page.nextOffset
        }
        loaded = true
        loading = false
        failed = false
    }

    public mutating func fail() {
        loading = false
        failed = true
    }

    /// The viewer's city changed: start over (the order depends on it).
    public mutating func reset(near: String?) {
        self = PublicDirectoryState(near: near)
    }

    /// Load the next page when the card at `index` comes into view within `margin` of the end.
    public func shouldLoadMore(visibleIndex index: Int, margin: Int = 6) -> Bool {
        !loading && !failed && hasMore && index >= people.count - margin
    }
}

public enum PublicDirectory {
    /// Page size the client asks for (the server allows up to 48).
    public static let pageSize = 24
    /// How many people the cache keeps (the first pages).
    public static let cacheLimit = 96
    /// The Caches file name the app uses.
    /// Account and visitor lists live in separate files, so the early visitor load can never
    /// overwrite the account's cache. The old shared file is ignored and removed on sign-out.
    public static let legacyCacheFile = "public-directory.json"
    public static let accountCacheFile = "public-directory-account.json"
    public static let visitorCacheFile = "public-directory-visitor.json"
    /// Kept until the app target uses `cacheFile(signedIn:)`.
    public static let cacheFile = legacyCacheFile
    public static func cacheFile(signedIn: Bool) -> String { signedIn ? accountCacheFile : visitorCacheFile }

    // MARK: near

    /// `lat,lon` rounded to one decimal (about 10 km): the viewer's city, never more precise.
    public static func near(_ point: GeoPoint?) -> String? {
        guard let point, point.latitude.isFinite, point.longitude.isFinite,
              abs(point.latitude) <= 90, abs(point.longitude) <= 180 else { return nil }
        func one(_ value: Double) -> String {
            let rounded = (value * 10).rounded() / 10
            return String(format: "%.1f", rounded == 0 ? 0 : rounded)
        }
        return "\(one(point.latitude)),\(one(point.longitude))" // i18n-ignore: identifier
    }

    /// The viewer's city: their own public city centre, else the city People uses
    /// (`PeopleDirectory.context`, Berlin by default) from the known-city table.
    public static func near(ownCityPoint: GeoPoint?, contextCity: String, grouper: ListGrouper) -> String? {
        near(ownCityPoint ?? grouper.knownCity(contextCity))
    }

    // MARK: URLs (no session needed)

    /// The directory's `near` for an account: the own city once the profile is loaded, until then
    /// the point remembered from the last fetch (never the fallback city for a known account).
    public static func near(ownCityPoint: GeoPoint?, profileLoaded: Bool, remembered: String?,
                            contextCity: String, grouper: ListGrouper) -> String? {
        if !profileLoaded, let remembered { return remembered }
        return near(ownCityPoint: ownCityPoint, contextCity: contextCity, grouper: grouper)
    }

    public static func peopleURL(api: URL, near: String?, offset: Int, limit: Int = pageSize) -> URL {
        var parts = URLComponents(url: api.appendingPathComponent("public/people"), resolvingAgainstBaseURL: false)
        var items = [URLQueryItem(name: "offset", value: String(offset)), URLQueryItem(name: "limit", value: String(limit))]
        if let near, !near.isEmpty { items.insert(URLQueryItem(name: "near", value: near), at: 0) }
        parts?.queryItems = items
        return parts?.url ?? api
    }

    public static func personURL(api: URL, id: String) -> URL {
        api.appendingPathComponent("public/people").appendingPathComponent(accountId(id))
    }

    /// The public background (`size` card or header); nil without a background.
    public static func backgroundURL(api: URL?, person: DirectoryPerson, size: String) -> String? {
        guard let api, let version = person.backgroundVersion else { return nil }
        var parts = URLComponents(url: api.appendingPathComponent("people").appendingPathComponent(person.id)
            .appendingPathComponent("profile-background"), resolvingAgainstBaseURL: false)
        parts?.queryItems = [URLQueryItem(name: "size", value: size), URLQueryItem(name: "v", value: String(version))]
        return parts?.url?.absoluteString
    }

    public static func decodePage(_ data: Data) throws -> DirectoryPage {
        try JSONDecoder().decode(DirectoryPage.self, from: data)
    }

    public static func decodePerson(_ data: Data) throws -> DirectoryPerson {
        try JSONDecoder().decode(DirectoryPerson.self, from: data)
    }

    // MARK: Cards

    /// The account id of a card id (`public-preview:<id>` or `acct:<id>`), else the id itself.
    public static func accountId(_ id: String) -> String {
        for prefix in [PublicPreviewAPI.personPrefix, LiveMirror.personPrefix] where id.hasPrefix(prefix) {
            return String(id.dropFirst(prefix.count))
        }
        return id
    }

    /// The card id: signed-in users get the live account id (`acct:<id>`, so the existing
    /// profile page with Message works); guests and signed-out visitors `public-preview:<id>`.
    public static func personId(_ entry: DirectoryPerson, signedIn: Bool) -> String {
        (signedIn ? LiveMirror.personPrefix : PublicPreviewAPI.personPrefix) + entry.id
    }

    /// The card: never connected, location = public city, the public picture and background.
    public static func person(_ entry: DirectoryPerson, api: URL?, signedIn: Bool = false) -> Person {
        var profile = PublicProfile(id: entry.id, username: entry.username, name: entry.name, city: entry.city)
        profile.photoVersion = entry.photoVersion
        var person = PublicPreviewAPI.person(profile, api: api)
        person.id = personId(entry, signedIn: signedIn)
        IdentityKeys.shared.remember(person.id, entry.signingPublicKey)
        person.publicDirectory = true
        person.messageRequests = entry.messageRequests
        person.distanceKm = entry.distanceKm
        person.homeCity = entry.city
        var fields = entry.filterProfile ?? PeopleFilterProfile()
        fields.city = fields.city ?? entry.city
        person.filterProfile = fields
        person.interests = Interests.fromWire(entry.interests ?? .null)
        if entry.about != nil || entry.links != nil {
            person.publicAbout = entry.about.flatMap { $0.isEmpty ? nil : $0 }
            person.publicLinks = entry.links ?? []
        }
        if let card = backgroundURL(api: api, person: entry, size: "card"),
           let header = backgroundURL(api: api, person: entry, size: "header") {
            person.background = ProfileBackground(card: card, header: header, crop: entry.crop)
        }
        return person
    }

    /// Directory order (spec "Order in People"): nearest first by `distance_km`, then people
    /// with a city but no distance, then no city ("Around the world"); ties keep server order.
    public static func ordered(_ people: [DirectoryPerson]) -> [DirectoryPerson] {
        func bucket(_ p: DirectoryPerson) -> Int { p.distanceKm != nil ? 0 : p.city != nil ? 1 : 2 }
        return people.enumerated().sorted { a, b in
            let ba = bucket(a.element), bb = bucket(b.element)
            if ba != bb { return ba < bb }
            let da = a.element.distanceKm ?? 0, db = b.element.distanceKm ?? 0
            if da != db { return da < db }
            return a.offset < b.offset
        }.map(\.element)
    }

    /// The cards People shows (Nearby and Discover, no interest filter, matching the search),
    /// ordered; people already shown elsewhere (`exclude`: account ids) are left out.
    public static func profiles(_ people: [DirectoryPerson], filter: CircleFilter, interests: [String], search: String,
                                api: URL?, signedIn: Bool, exclude: Set<String> = []) -> [Person] {
        guard filter == .all || filter == .discover else { return [] }
        var seen = exclude
        return ordered(people).filter { seen.insert($0.id).inserted }
            .map { person($0, api: api, signedIn: signedIn) }
            .filter { Interests.matches($0.interests, interests) && SearchText.matches(search, $0.name, $0.handle, $0.location, $0.interests.map(Interests.label).joined(separator: " ")) }
    }

    /// Card id → `distance_km`, for `PeopleDirectory.build(publicDistances:)`.
    public static func distances(_ people: [DirectoryPerson], signedIn: Bool) -> [String: Int] {
        var result: [String: Int] = [:]
        for entry in people { if let km = entry.distanceKm { result[personId(entry, signedIn: signedIn)] = km } }
        return result
    }

    // MARK: Cache

    struct CacheFile: Codable {
        var version: Int
        /// Accounts and visitors see different ids and exclusions: separate caches.
        var signedIn: Bool
        var savedAt: Date
        var state: PublicDirectoryState
    }
    /// Every saved list: it belongs to the identity on this device (`DeviceWipe`).
    static let cacheFiles = [accountCacheFile, visitorCacheFile, legacyCacheFile]
    public static func clearCache(in caches: URL) {
        for name in cacheFiles { try? FileManager.default.removeItem(at: caches.appendingPathComponent(name)) }
    }

    /// Whose list for which city a request is for. With the account, so an answer still under way
    /// when this device is wiped is never shown to, or saved for, the next one.
    public static func requestKey(viewer: String, account: String?, near: String?) -> String {
        "\(viewer):\(account ?? ""):\(near ?? "")" // i18n-ignore: cache key
    }

    static let cacheVersion = 1
    /// Older caches are not shown (web: 24 hours).
    public static let cacheMaxAge: TimeInterval = 24 * 3600

    /// The first pages for the Caches folder (at most `cacheLimit` people).
    public static func encodeCache(_ state: PublicDirectoryState, signedIn: Bool, now: Date = Date()) throws -> Data {
        var kept = state
        if kept.people.count > cacheLimit {
            kept.people = Array(kept.people.prefix(cacheLimit))
            kept.nextOffset = cacheLimit
        }
        return try JSONEncoder().encode(CacheFile(version: cacheVersion, signedIn: signedIn, savedAt: now, state: kept))
    }

    /// The cached pages, only when they were loaded for the same `near` and kind of viewer
    /// within `cacheMaxAge` (else nil: start over).
    public static func decodeCache(_ data: Data, near: String?, signedIn: Bool, now: Date = Date()) -> PublicDirectoryState? {
        guard let file = try? JSONDecoder().decode(CacheFile.self, from: data),
              file.version == cacheVersion, file.signedIn == signedIn, file.state.near == near,
              now.timeIntervalSince(file.savedAt) <= cacheMaxAge, now >= file.savedAt.addingTimeInterval(-60) else { return nil }
        return file.state
    }
}

/// The account's own city point from its last profile fetch (sealed private settings,
/// `PrivatePrefs`; `defaults` picks which), so the People list
/// can show its cache at once on the next launch, before the session has restored.
public enum DirectoryMemory {
    static let key = "socialhub.directory.remembered"

    public struct Entry: Equatable, Sendable {
        public var account: String
        public var near: String?
    }

    public static func remember(account: String, near: String?, defaults: UserDefaults = .standard) {
        PrivatePrefs.for(defaults).set(["account": account, "near": near ?? ""], forKey: key)
    }

    public static func recall(defaults: UserDefaults = .standard) -> Entry? {
        guard let raw = PrivatePrefs.for(defaults).dictionary(forKey: key) as? [String: String],
              let account = raw["account"], !account.isEmpty else { return nil }
        let near = raw["near"] ?? ""
        return Entry(account: account, near: near.isEmpty ? nil : near)
    }

    public static func forget(defaults: UserDefaults = .standard) {
        PrivatePrefs.for(defaults).removeObject(forKey: key)
        defaults.removeObject(forKey: key)
    }
}
