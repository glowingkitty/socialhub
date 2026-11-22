// Shared list grouping for People, Posts, Events and Spaces, ported 1:1 from the web demo so
// both clients show the same section headings ("Close friends nearby · Berlin", …) in the
// same order.
//
// Web counterparts: frontend/src/lib/list-groups.ts, frontend/src/lib/circles.ts
import Foundation

public enum ListSection: String, Sendable { case people, posts, events, spaces }
public enum ListSort: String, Sendable, CaseIterable { case nearby, newest, upcoming, name }

public struct SortOption: Hashable, Sendable {
    public let id: ListSort
    public let label: String
}

public enum Sorts {
    public static func options(for section: ListSection) -> [SortOption] {
        switch section {
        case .people: [SortOption(id: .nearby, label: "Nearby first"), SortOption(id: .name, label: "Name (A–Z)")]
        case .posts: [SortOption(id: .nearby, label: "Nearby first"), SortOption(id: .newest, label: "Newest")]
        case .events: [SortOption(id: .nearby, label: "Nearby first"), SortOption(id: .upcoming, label: "Upcoming"),
                       SortOption(id: .name, label: "Name (A–Z)")]
        case .spaces: [SortOption(id: .nearby, label: "Nearby first"), SortOption(id: .name, label: "Name (A–Z)")]
        }
    }
}

/// Two-line heading: small kicker above, the large name below.
public struct ListHeading: Hashable, Sendable {
    public var kicker: String?
    public var title: String
    public init(kicker: String? = nil, title: String) { self.kicker = kicker; self.title = title }
}

public struct ListGroup<T>: Identifiable {
    public var key: String
    public var heading: ListHeading?
    public var city: String?
    public var distanceKm: Int?
    public var items: [T]
    public var id: String { key }
}

public struct Placed: Sendable {
    public var city: String?
    public var point: GeoPoint?
    public init(city: String? = nil, point: GeoPoint? = nil) { self.city = city; self.point = point }
}

public enum Tier: String, Sendable, CaseIterable { case you, close, met }

public enum Geo {
    public static func distanceKm(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let radians = Double.pi / 180
        let dLat = (b.latitude - a.latitude) * radians
        let dLon = (b.longitude - a.longitude) * radians
        let h = pow(sin(dLat / 2), 2) + cos(a.latitude * radians) * cos(b.latitude * radians) * pow(sin(dLon / 2), 2)
        return 2 * 6371 * asin(sqrt(h))
    }
    public static func distanceMetres(_ a: GeoPoint, _ b: GeoPoint) -> Double { distanceKm(a, b) * 1000 }
}

/// Grouping over the known fixture cities (web `KNOWN_CITIES`).
public struct ListGrouper: Sendable {
    public let knownCities: [String: GeoPoint]
    public init(knownCities: [String: GeoPoint]) { self.knownCities = knownCities }

    static let noun: [ListSection: String] = [.people: "People", .posts: "Posts", .events: "Events", .spaces: "Spaces"]
    static let tierKicker: [ListSection: [Tier: (String, String)]] = [
        .people: [.you: ("You", "You"), .close: ("Close friends nearby", "Close friends around"),
                  .met: ("People you've met nearby", "People you've met around")],
        .posts: [.you: ("Your posts", "Your posts"), .close: ("Posts from close friends nearby", "Posts from close friends around"),
                 .met: ("Posts from people you've met nearby", "Posts from people you've met around")],
    ]

    static func normalize(_ value: String?) -> String {
        guard let value else { return "" }
        return (value.split(separator: ",", omittingEmptySubsequences: false).first.map(String.init) ?? value)
            .trimmingCharacters(in: .whitespaces).lowercased()
    }

    /// "berlin" → "Berlin", "frankfurt-am-main" → "Frankfurt-Am-Main" (web `title`).
    static func titleCase(_ key: String) -> String {
        var result = ""
        var upperNext = true
        for char in key {
            result.append(upperNext ? Character(String(char).uppercased()) : char)
            upperNext = char == " " || char == "-"
        }
        return result
    }

    public func knownCity(_ label: String?) -> GeoPoint? {
        let key = Self.normalize(label)
        return key.isEmpty ? nil : knownCities[key]
    }

    /// The fixture city a point belongs to (nearest known city within `maxKm`).
    public func cityNear(_ point: GeoPoint?, maxKm: Double = 30) -> String? {
        guard let point else { return nil }
        var best: (String, Double)?
        for (key, centre) in knownCities.sorted(by: { $0.key < $1.key }) {
            let km = Geo.distanceKm(point, centre)
            if km <= maxKm, best == nil || km < best!.1 { best = (key, km) }
        }
        return best.map { Self.titleCase($0.0) }
    }

    /// Group by city, nearest first; People and Posts split each city by relationship tier.
    public func groupByPlace<T>(_ section: ListSection, items: [T], placeOf: (T) -> Placed?, here: String,
                                unplaced: (T) -> String = { _ in "Elsewhere" },
                                tierOf: ((T) -> Tier)? = nil) -> [ListGroup<T>] {
        let origin = knownCity(here)
        var cities: [String: ListGroup<T>] = [:]
        var cityOrder: [String] = []
        var rest: [String: ListGroup<T>] = [:]
        var restOrder: [String] = []
        for item in items {
            let place = placeOf(item)
            let named = place?.city?.split(separator: ",", omittingEmptySubsequences: false).first
                .map { $0.trimmingCharacters(in: .whitespaces) }
            let city = (named?.isEmpty == false ? named : nil) ?? cityNear(place?.point)
            guard let city else {
                let label = unplaced(item)
                if rest[label] == nil { rest[label] = ListGroup(key: "other:\(label)", heading: ListHeading(title: label), items: []); restOrder.append(label) }
                rest[label]!.items.append(item)
                continue
            }
            let key = Self.normalize(city)
            if cities[key] == nil {
                let centre = knownCity(city) ?? place?.point
                let local = key == Self.normalize(here)
                let distance: Int? = local ? 0 : (origin != nil && centre != nil ? Int(Geo.distanceKm(origin!, centre!).rounded()) : nil)
                cities[key] = ListGroup(key: "city:\(key)", heading: nil, city: city, distanceKm: distance, items: [])
                cityOrder.append(key)
            }
            cities[key]!.items.append(item)
        }
        let sorted = cityOrder.compactMap { cities[$0] }.enumerated().sorted { lhs, rhs in
            let a = lhs.element.distanceKm ?? Int.max, b = rhs.element.distanceKm ?? Int.max
            if a != b { return a < b }
            let c = lhs.element.city!.compare(rhs.element.city!)
            if c != .orderedSame { return c == .orderedAscending }
            return lhs.offset < rhs.offset
        }.map(\.element)
        let others = restOrder.compactMap { rest[$0] }
        guard let tierOf, section == .people || section == .posts, let kickers = Self.tierKicker[section] else {
            let noun = Self.noun[section] ?? ""
            return sorted.map { group in
                var group = group
                group.heading = ListHeading(kicker: "\(noun) \(group.distanceKm == 0 ? "nearby" : "around")", title: group.city!)
                return group
            } + others
        }
        var split: [ListGroup<T>] = []
        for group in sorted {
            for tier in Tier.allCases {
                let tierItems = group.items.filter { tierOf($0) == tier }
                guard !tierItems.isEmpty, let (nearby, around) = kickers[tier] else { continue }
                split.append(ListGroup(key: "\(group.key):\(tier.rawValue)",
                                       heading: ListHeading(kicker: group.distanceKm == 0 ? nearby : around, title: group.city!),
                                       city: group.city, distanceKm: group.distanceKm, items: tierItems))
            }
        }
        return split + others
    }

    public static func flatList<T>(_ items: [T], by compare: ((T, T) -> Bool)? = nil) -> [ListGroup<T>] {
        let sorted = compare.map { items.sorted(by: $0) } ?? items
        return sorted.isEmpty ? [] : [ListGroup(key: "all", heading: nil, items: sorted)]
    }

    // MARK: Dates (demo "today" is Fri 23 Oct 2026, 12:00)

    public static var demoToday: Date {
        var parts = DateComponents(); parts.year = 2026; parts.month = 10; parts.day = 23; parts.hour = 12
        return calendar.date(from: parts)!
    }
    static var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = .current; return c }
    static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    static let weekdays = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]

    /// Monday-based weekday: 0 = Monday … 6 = Sunday.
    static func weekday(_ date: Date) -> Int { (calendar.component(.weekday, from: date) + 5) % 7 }

    static func clock(_ text: String) -> (Int, Int)? {
        guard let range = text.range(of: #"(\d{1,2}):(\d{2})"#, options: .regularExpression) else { return nil }
        let parts = text[range].split(separator: ":").compactMap { Int($0) }
        return parts.count == 2 ? (parts[0], parts[1]) : nil
    }

    /// "Fri, Oct 23" (+ "18:00–21:00") → a date in the demo year.
    public static func eventDate(_ date: String, time: String = "", now: Date = demoToday) -> Date? {
        let last = date.split(separator: ",").last.map(String.init) ?? date
        guard let range = last.range(of: #"([A-Za-z]{3})[a-z]*\.?\s+(\d{1,2})"#, options: .regularExpression) else { return nil }
        let match = last[range]
        let month = months.firstIndex(of: String(match.prefix(3)).lowercased())
        let day = Int(match.split(whereSeparator: { $0 == " " || $0 == "." }).last ?? "")
        guard let month, let day else { return nil }
        let (hours, minutes) = clock(time) ?? (0, 0)
        var parts = DateComponents()
        parts.year = calendar.component(.year, from: now); parts.month = month + 1; parts.day = day
        parts.hour = hours; parts.minute = minutes
        return calendar.date(from: parts)
    }

    /// "2 min ago", "Yesterday, 11:40", "Monday", "Oct 12" → a date before `now`.
    public static func postDate(_ time: String, now: Date = demoToday) -> Date? {
        let text = time.trimmingCharacters(in: .whitespaces).lowercased()
        if let range = text.range(of: #"^(\d+)\s*(min|minute|hour|day|week)s?\s+ago$"#, options: .regularExpression) {
            let words = text[range].split(separator: " ")
            let count = Double(words.first ?? "") ?? 0
            let unit: Double = text.contains("hour") ? 3600 : text.contains("day") ? 86400 : text.contains("week") ? 604800 : 60
            return now.addingTimeInterval(-count * unit)
        }
        let parts = text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        let first = parts.first ?? ""
        let clockText = parts.count > 1 ? parts[1] : first
        let (hours, minutes) = clock(clockText) ?? (12, 0)
        let today = calendar.startOfDay(for: now)
        func at(_ base: Date) -> Date { calendar.date(bySettingHour: hours, minute: minutes, second: 0, of: base) ?? base }
        if first == "just now" { return now }
        if first.range(of: #"^\d{1,2}:\d{2}$"#, options: .regularExpression) != nil || first == "today" { return at(today) }
        if first == "yesterday" { return at(today.addingTimeInterval(-86400)) }
        if let day = weekdays.firstIndex(of: first) {
            let back = ((weekday(now) - day + 7) % 7 == 0) ? 7 : (weekday(now) - day + 7) % 7
            return at(today.addingTimeInterval(-Double(back) * 86400))
        }
        guard let date = eventDate(first, time: clockText, now: now) else { return nil }
        return date > now ? calendar.date(byAdding: .year, value: -1, to: date) : date
    }

    static func bucketed<T>(_ dated: [(item: T, time: Double)], buckets: [(String, (Double) -> Bool)]) -> [ListGroup<T>] {
        var groups: [ListGroup<T>] = []
        for (item, time) in dated {
            guard let label = buckets.first(where: { $0.1(time) })?.0 else { continue }
            if let index = groups.firstIndex(where: { $0.key == "time:\(label)" }) { groups[index].items.append(item) }
            else { groups.append(ListGroup(key: "time:\(label)", heading: ListHeading(title: label), items: [item])) }
        }
        let order = buckets.map { "time:\($0.0)" }
        return groups.sorted { (order.firstIndex(of: $0.key) ?? 0) < (order.firstIndex(of: $1.key) ?? 0) }
    }

    struct Timed<T> { let index: Int; let item: T; let time: Double }
    static func timed<T>(_ items: [T], dateOf: (T) -> Date?, missing: Double) -> [Timed<T>] {
        var result: [Timed<T>] = []
        for (index, item) in items.enumerated() {
            result.append(Timed(index: index, item: item, time: dateOf(item)?.timeIntervalSince1970 ?? missing))
        }
        return result
    }

    /// Posts, newest first: Today, This week, Earlier.
    public static func groupByNewest<T>(_ items: [T], dateOf: (T) -> Date?, now: Date = demoToday) -> [ListGroup<T>] {
        let today: Double = calendar.startOfDay(for: now).timeIntervalSince1970
        let dated = timed(items, dateOf: dateOf, missing: -Double.infinity).sorted { a, b in
            a.time != b.time ? a.time > b.time : a.index < b.index
        }
        let buckets: [(String, (Double) -> Bool)] = [
            ("Today", { $0 >= today }),
            ("This week", { $0 >= today - 6 * 86400 }),
            ("Earlier", { _ in true }),
        ]
        return bucketed(dated.map { (item: $0.item, time: $0.time) }, buckets: buckets)
    }

    /// Events, soonest first: Today, This week, This weekend, Next week, Later.
    public static func groupByUpcoming<T>(_ items: [T], dateOf: (T) -> Date?, now: Date = demoToday) -> [ListGroup<T>] {
        let today: Double = calendar.startOfDay(for: now).timeIntervalSince1970
        let day = Double(weekday(now))
        let saturday: Double = today + (5 - min(day, 5)) * 86400
        let nextMonday: Double = today + (7 - day) * 86400
        let nextWeek: Double = nextMonday + 7 * 86400
        let dated = timed(items, dateOf: dateOf, missing: Double.infinity).sorted { a, b in
            a.time != b.time ? a.time < b.time : a.index < b.index
        }
        let buckets: [(String, (Double) -> Bool)] = [
            ("Today", { $0 < today + 86400 }),
            ("This week", { $0 < saturday }),
            ("This weekend", { $0 < nextMonday }),
            ("Next week", { $0 < nextWeek }),
            ("Later", { _ in true }),
        ]
        return bucketed(dated.map { (item: $0.item, time: $0.time) }, buckets: buckets)
    }
}

/// Per-visit shuffle of people inside a group (web `orderPeople`): FNV-1a over UTF-16 code
/// units of "seed:id", so the same seed gives the same order on web and native.
public enum CircleOrder {
    public static func rank(_ id: String, seed: String) -> UInt32 {
        var result: UInt32 = 2_166_136_261
        for unit in "\(seed):\(id)".utf16 {
            result ^= UInt32(unit)
            result = result &* 16_777_619
        }
        return result
    }

    public static func ordered(_ people: [Person], seed: String) -> [Person] {
        people.sorted { a, b in
            let ra = rank(a.id, seed: seed), rb = rank(b.id, seed: seed)
            return ra != rb ? ra < rb : a.id < b.id
        }
    }
}
