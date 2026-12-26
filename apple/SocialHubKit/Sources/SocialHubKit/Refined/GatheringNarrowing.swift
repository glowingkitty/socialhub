// The filters of Events and Spaces in the refined design. Everything is worked out on this device from the
// loaded lists.
// Web counterpart: frontend/src/lib/gathering-filters.ts
import Foundation

public enum EventWhen: String, CaseIterable, Hashable, Sendable {
    case week, today, tomorrow, weekend

    public var title: String {
        switch self {
        case .week: L10n.Events.whenWeek
        case .today: L10n.Events.whenToday
        case .tomorrow: L10n.Events.whenTomorrow
        case .weekend: L10n.Events.whenWeekend
        }
    }

    public var icon: LucideIcon {
        switch self {
        case .week: .calendarCheck
        case .today: .sun
        case .tomorrow: .sunrise
        case .weekend: .partyPopper
        }
    }

    /// Does the event take place in this span? One under way counts for the days it covers.
    public func matches(start: Date?, end: Date?, now: Date, calendar: Calendar = .current) -> Bool {
        guard let start else { return false }
        let today = calendar.startOfDay(for: now)
        // Monday is 0.
        let weekday = (calendar.component(.weekday, from: now) + 5) % 7
        let days: (from: Int, to: Int)
        switch self {
        case .today: days = (0, 1)
        case .tomorrow: days = (1, 2)
        // Saturday and Sunday; on a Sunday only what is left of it.
        case .weekend: days = (max(0, 5 - weekday), 7 - weekday)
        case .week: days = (0, 7 - weekday)
        }
        guard let from = calendar.date(byAdding: .day, value: days.from, to: today),
              let to = calendar.date(byAdding: .day, value: days.to, to: today) else { return false }
        return start < to && max(end ?? start, start) >= from
    }
}

public enum GatheringDistance {
    /// The slider's stops in km; the far end means any distance (0).
    public static let stops = [1, 2, 5, 10, 25, 50, 100, 0]

    /// Something without a known place doesn't match a distance.
    public static func matches(_ distance: Int, from here: GeoPoint?, to there: GeoPoint?) -> Bool {
        if distance == 0 { return true }
        guard let here, let there else { return false }
        return Geo.distanceKm(here, there) <= Double(distance)
    }
}

public struct EventNarrowing: Hashable, Sendable {
    public var when: EventWhen?
    /// km; 0 is any.
    public var distance = 0
    public var friends = false
    public var interested = false

    public init() {}

    public var count: Int { (when == nil ? 0 : 1) + (distance == 0 ? 0 : 1) + (friends ? 1 : 0) + (interested ? 1 : 0) }
}

public struct SpaceNarrowing: Hashable, Sendable {
    /// Stored types (`SpaceType.rawValue`).
    public var types: Set<String> = []
    public var distance = 0
    public var open = false
    public var friends = false

    public init() {}

    public var count: Int { types.count + (distance == 0 ? 0 : 1) + (open ? 1 : 0) + (friends ? 1 : 0) }

    /// Open right now, when the hours can be read as days.
    public static func isOpen(_ hours: String, now: Date, calendar: Calendar = .current) -> Bool {
        OpeningWeek(hours)?.next(now: now, calendar: calendar)?.open == true
    }
}
