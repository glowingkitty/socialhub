// When an event takes place, as the calendar page of the refined event form changes it, and the month it
// shows.
//
// Web counterparts: frontend/src/lib/components/EventSheet.tsx (`pick`, `done`),
// frontend/src/lib/components/FormSheet.tsx (`MonthCalendar`)
import Foundation

public struct EventDays: Equatable, Sendable {
    public var start: Date
    public var end: Date
    /// "Several days": the next later day picked becomes the last one.
    public private(set) var several: Bool
    private let calendar: Calendar

    /// Without `several` it is worked out: an evening that ends after midnight is still one day.
    public init(start: Date, end: Date, several: Bool? = nil, timeZone: TimeZone = .current) {
        self.start = start
        self.end = end
        calendar = Self.calendar(timeZone)
        self.several = false
        self.several = several ?? (dayCount > 0 && !overnight)
    }

    static func calendar(_ timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    /// A day tapped in the calendar. The times of day stay.
    public mutating func pick(_ day: Date) {
        let first = calendar.startOfDay(for: start)
        let picked = calendar.startOfDay(for: day)
        if several, picked > first, calendar.isDate(start, inSameDayAs: end) || overnight {
            end = move(end, to: day)
            return
        }
        start = move(start, to: day)
        end = move(end, to: day)
    }

    public mutating func setSeveral(_ on: Bool) {
        several = on
        if !on { end = move(end, to: start) }
    }

    /// Before it is used: an end before the start on the same day means after midnight.
    public mutating func settle() {
        if !several { end = move(end, to: start) }
        guard end <= start, calendar.isDate(start, inSameDayAs: end) else { return }
        end = calendar.date(byAdding: .day, value: 1, to: end) ?? end
    }

    public func contains(_ day: Date) -> Bool {
        let picked = calendar.startOfDay(for: day)
        if !several { return calendar.isDate(day, inSameDayAs: start) }
        return picked >= calendar.startOfDay(for: start) && picked <= calendar.startOfDay(for: end)
    }

    // MARK: Words

    /// "Sat 5 Dec"
    public var day: String { label(start) }
    /// "Sat 5 Dec – Mon 7 Dec", nil for one day.
    public var range: String? {
        guard several, !calendar.isDate(start, inSameDayAs: end) else { return nil }
        return "\(label(start)) – \(label(end))" // i18n-ignore: range punctuation
    }
    public var startTime: String { ItemDates.clock(start, calendar.timeZone) }
    public var endTime: String { ItemDates.clock(end, calendar.timeZone) }

    private func label(_ date: Date) -> String {
        ItemDates.dateLabel(ItemDates.rfc3339(date, timeZone: calendar.timeZone), timeZone: calendar.timeZone)
    }

    /// One evening that ends in the night after.
    private var overnight: Bool { dayCount == 1 && minutes(end) <= minutes(start) }

    private var dayCount: Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: end)).day ?? 0
    }

    private func minutes(_ date: Date) -> Int {
        calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
    }

    private func move(_ time: Date, to day: Date) -> Date {
        let parts = calendar.dateComponents([.hour, .minute], from: time)
        return calendar.date(bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: day) ?? day
    }
}

/// One month, Monday first.
public struct MonthGrid: Equatable, Sendable {
    public let days: [Date]
    /// Empty places before the first day.
    public let blank: Int
    private let calendar: Calendar

    public init(of date: Date, timeZone: TimeZone = .current) {
        let calendar = EventDays.calendar(timeZone)
        self.calendar = calendar
        let first = calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
        let count = calendar.range(of: .day, in: .month, for: first)?.count ?? 30
        days = (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: first) }
        blank = (calendar.component(.weekday, from: first) + 5) % 7
    }

    public func moved(by months: Int) -> MonthGrid {
        let next = calendar.date(byAdding: .month, value: months, to: days[0]) ?? days[0]
        return MonthGrid(of: next, timeZone: calendar.timeZone)
    }

    /// "December", with the year when it isn't this one.
    public func name(now: Date = Date()) -> String {
        let sameYear = calendar.isDate(days[0], equalTo: now, toGranularity: .year)
        return L10nFormat.date(days[0], template: sameYear ? "LLLL" : "LLLLyyyy", timeZone: calendar.timeZone)
    }

    public func number(_ day: Date) -> String { L10nFormat.number(calendar.component(.day, from: day)) }

    /// "Saturday 5 December", for VoiceOver.
    public func spoken(_ day: Date) -> String { L10nFormat.date(day, template: "EEEEdMMMM", timeZone: calendar.timeZone) }
}
