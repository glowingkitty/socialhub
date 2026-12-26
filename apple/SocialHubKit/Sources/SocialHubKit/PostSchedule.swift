// The time chosen for a post in the composer (docs/specs/posting.md "Scheduling"): within the
// next 30 days, at least a minute ahead.
//
// Web counterpart: frontend/src/lib/post-schedule.ts.
import Foundation

public enum PostSchedule {
    /// A sensible first suggestion: the next full hour that is at least an hour away.
    public static func defaultTime(now: Date, calendar: Calendar = .current) -> Date {
        let later = now.addingTimeInterval(3600)
        let hour = calendar.dateInterval(of: .hour, for: later)?.start ?? later
        return hour < later ? hour.addingTimeInterval(3600) : hour
    }

    /// Tonight at 20:00 (22:00 once that is less than five minutes away, none late in the evening)
    /// and tomorrow at 9:00.
    public static func suggested(now: Date, calendar: Calendar = .current) -> (tonight: Date?, tomorrow: Date) {
        let today = calendar.startOfDay(for: now)
        func at(_ hour: Int, on day: Date) -> Date { calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? day }
        let evening = [at(20, on: today), at(22, on: today)]
        let next = calendar.date(byAdding: .day, value: 1, to: today) ?? today.addingTimeInterval(86_400)
        return (evening.first { $0.timeIntervalSince(now) > 5 * 60 }, at(9, on: next))
    }

    /// The time when it can be used: more than a minute ahead and at most 30 days away.
    public static func usable(_ at: Date, now: Date) -> Date? {
        let ahead = at.timeIntervalSince(now)
        return ahead > 60 && ahead <= ScheduledItem.maxAdvance ? at : nil
    }
}

/// One of your own posts near a chosen time: scheduled, or published today (web: NearbyPost).
public struct NearbyPost: Equatable, Sendable {
    public var id: String
    public var at: Date
    public var text: String
    public var thumbnail: URL?
    public var audience: String?
    public var channels: [String]?
    public init(id: String, at: Date, text: String, thumbnail: URL? = nil, audience: String? = nil, channels: [String]? = nil) {
        self.id = id; self.at = at; self.text = text; self.thumbnail = thumbnail; self.audience = audience; self.channels = channels
    }
}

public struct ScheduleCollision: Equatable, Sendable {
    public var closest: NearbyPost
    public var apartMinutes: Int
    public var others: Int
    public var sameMinute: Bool
    public var suggestion: Date?
}

extension PostSchedule {
    /// How close two of your own posts may go out before the sheet points it out (owner,
    /// 23 Dec 2026). One shared number; web: POST_SPACING_MS.
    public static let collisionWindow: TimeInterval = 2 * 60 * 60

    private static func minute(_ date: Date) -> Int { Int((date.timeIntervalSince1970 / 60).rounded(.down)) }

    /// Posts within 2 hours of `at` (the post being moved, `self`, never counts). Only informs.
    public static func collision(at: Date, posts: [NearbyPost], now: Date, excluding own: String? = nil) -> ScheduleCollision? {
        let near = posts
            .filter { $0.id != own && $0.at >= now.addingTimeInterval(-collisionWindow) && abs($0.at.timeIntervalSince(at)) < collisionWindow }
            .sorted { a, b in
                let da = abs(a.at.timeIntervalSince(at)), db = abs(b.at.timeIntervalSince(at))
                return da == db ? a.at < b.at : da < db
            }
        guard let closest = near.first else { return nil }
        return ScheduleCollision(closest: closest, apartMinutes: abs(minute(closest.at) - minute(at)), others: near.count - 1,
                                 sameMinute: minute(closest.at) == minute(at),
                                 suggestion: freeTime(after: at, posts: posts, now: now, excluding: own))
    }

    /// The nearest time at or after `at` that is 2 hours from every own post, on a full 5 minutes.
    public static func freeTime(after at: Date, posts: [NearbyPost], now: Date, excluding own: String? = nil) -> Date? {
        let times = posts.filter { $0.id != own }.map(\.at).sorted()
        let step: TimeInterval = 5 * 60
        func round(_ t: TimeInterval) -> TimeInterval { (t / step).rounded(.up) * step }
        var candidate = at.timeIntervalSince1970
        for time in times.map(\.timeIntervalSince1970) where abs(time - candidate) < collisionWindow {
            candidate = time + collisionWindow
        }
        candidate = round(candidate)
        var guardCount = 0
        while guardCount < times.count, let blocking = times.map(\.timeIntervalSince1970).last(where: { abs($0 - candidate) < collisionWindow }) {
            candidate = round(blocking + collisionWindow)
            guardCount += 1
        }
        return usable(Date(timeIntervalSince1970: candidate), now: now)
    }

    /// Whether the UTC day of `at` (as the quota counts) already has `limit` posts going out.
    public static func dayFull(at: Date, posts: [NearbyPost], limit: Int?, excluding own: String? = nil) -> Bool {
        guard let limit, limit > 0 else { return false }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        return posts.filter { $0.id != own && utc.isDate($0.at, inSameDayAs: at) }.count >= limit
    }
}
