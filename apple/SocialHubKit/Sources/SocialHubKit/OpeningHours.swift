// A space's opening hours as days, read on this device from the one public text a space has
// (`SpaceItem.hours`). Nothing new is stored. Understood: OpenStreetMap's notation for simple weeks
// ("Mo-Fr 10:00-18:00; Sa 12:00-16:00") and plain entries ("Mon, 19:00–22:00", "Open Saturday ·
// 14:00–18:00"). Anything else gives nil and the text is shown as it is: never a guessed week.
// Web counterparts: frontend/src/lib/opening-hours.ts, frontend/src/lib/components/SpaceHours.tsx
import Foundation

/// Monday to Sunday; nil is closed.
public struct OpeningWeek: Hashable, Sendable {
    /// Minutes since midnight; `end` can pass 24:00.
    public struct Hours: Hashable, Sendable {
        public let start: Int
        public let end: Int
        public init(start: Int, end: Int) { self.start = start; self.end = end }

        /// "10:00 – 18:00" or "All day".
        public var label: String {
            if end - start == 1440 { return L10n.Spaces.allDay }
            return "\(Self.clock(start)) – \(Self.clock(end))" // i18n-ignore: times
        }

        private static func clock(_ minutes: Int) -> String {
            String(format: "%02d:%02d", minutes / 60 % 24, minutes % 60)
        }
    }

    public struct Next: Hashable, Sendable {
        public let open: Bool
        public let day: Int
        /// Days from today.
        public let ahead: Int
        public let hours: Hours

        /// "Open now", "Opens today" or "Opens Friday".
        public var label: String {
            if open { return L10n.Spaces.openNow }
            return ahead == 0 ? L10n.Spaces.opensToday : L10n.Spaces.opensDay(day: OpeningWeek.dayName(day))
        }
    }

    public private(set) var days: [Hours?]

    public init?(_ text: String?) {
        let source = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if source.isEmpty { return nil }
        if source == "24/7" {
            days = Array(repeating: Hours(start: 0, end: 1440), count: 7)
            return
        }
        days = Array(repeating: nil, count: 7)
        let rules = source.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        for rule in rules {
            if let closed = Self.groups(Self.closed, in: rule) {
                for day in Self.dayList(closed[0]) { days[day] = nil }
            } else if let match = Self.timed(rule, alone: rules.count == 1) {
                guard let hours = Self.hours(match) else { return nil }
                for day in Self.dayList(match[0]) {
                    // Two spans on one day don't fit one bar.
                    if days[day] != nil { return nil }
                    days[day] = hours
                }
            } else {
                return nil
            }
        }
        if days.allSatisfy({ $0 == nil }) { return nil }
    }

    /// Whether it is open at `now`, else the next opening.
    public func next(now: Date = Date(), calendar: Calendar = .current) -> Next? {
        let today = Self.weekday(now, calendar: calendar)
        let minute = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
        let yesterday = (today + 6) % 7
        if let late = days[yesterday], late.end - 1440 > minute { return Next(open: true, day: yesterday, ahead: 0, hours: late) }
        for ahead in 0...7 {
            let day = (today + ahead) % 7
            guard let hours = days[day] else { continue }
            if ahead == 0 && minute >= hours.end { continue }
            return Next(open: ahead == 0 && minute >= hours.start, day: day, ahead: ahead, hours: hours)
        }
        return nil
    }

    /// Monday-based: 0 = Monday.
    public static func weekday(_ date: Date, calendar: Calendar = .current) -> Int {
        (calendar.component(.weekday, from: date) + 5) % 7
    }

    /// "Friday", or "F" when narrow.
    public static func dayName(_ day: Int, narrow: Bool = false) -> String {
        // 2024-01-01 was a Monday; noon keeps the day in UTC.
        let date = Date(timeIntervalSince1970: 1_704_110_400 + Double(day) * 86_400)
        return SharedFormatters.string(date, .format(narrow ? "ccccc" : "cccc"), locale: L10n.locale, timeZone: TimeZone(identifier: "UTC")!)
    }

    /// The open days in words, for VoiceOver: "Open on Monday, Friday".
    public var spoken: String {
        let open = days.indices.filter { days[$0] != nil }.map { Self.dayName($0) }
        return L10n.Spaces.openOn(days: open.formatted(.list(type: .and).locale(L10n.locale)))
    }

    /// A day's bar on the boards: 9 closed, 18 to 28 by how long it is open.
    public static func barHeight(_ hours: Hours?) -> Double {
        guard let hours else { return 9 }
        let height = 9 + Double(hours.end - hours.start) / 20
        return max(18, min(28, height)).rounded()
    }

    // MARK: Reading

    private static let names = ["mo", "tu", "we", "th", "fr", "sa", "su"]
    private static let day = "(?:mo(?:n(?:day)?)?|tu(?:e(?:s(?:day)?)?)?|we(?:d(?:nesday)?)?|th(?:u(?:r(?:s(?:day)?)?)?)?|fr(?:i(?:day)?)?|sa(?:t(?:urday)?)?|su(?:n(?:day)?)?)"
    private static let dayWords = "(\(day)(?:\\s*[-–,]\\s*\(day))*)"
    private static let time = "(\\d{1,2}):(\\d{2})\\s*[-–]\\s*(\\d{1,2}):(\\d{2})"
    // i18n-ignore: a pattern for OpenStreetMap opening hours
    private static let open = "^(?:open\\s+)?\(dayWords)(?:\\s*[·,:]\\s*|\\s+)\(time)$"
    private static let closed = "^\(dayWords)\\s+(?:off|closed)$"

    private static func timed(_ rule: String, alone: Bool) -> [String]? {
        if let match = groups(open, in: rule) { return match }
        // A leading name ("Open community evening · Mon, 19:00–22:00") says nothing about when.
        guard alone, let dot = rule.firstIndex(of: "·") else { return nil }
        return groups(open, in: rule[rule.index(after: dot)...].trimmingCharacters(in: .whitespaces))
    }

    private static func hours(_ match: [String]) -> Hours? {
        let numbers = match.dropFirst().compactMap { Int($0) }
        guard numbers.count == 4 else { return nil }
        let (fromHour, fromMinute, toHour, toMinute) = (numbers[0], numbers[1], numbers[2], numbers[3])
        if fromHour > 23 || toHour > 24 || fromMinute > 59 || toMinute > 59 { return nil }
        if toHour == 24 && toMinute > 0 { return nil }
        let start = fromHour * 60 + fromMinute, end = toHour * 60 + toMinute
        return Hours(start: start, end: end > start ? end : end + 1440)
    }

    private static func dayList(_ text: String) -> [Int] {
        text.split(separator: ",").flatMap { part -> [Int] in
            let ends = part.split(whereSeparator: { $0 == "-" || $0 == "–" }).compactMap { index(String($0)) }
            guard let from = ends.first else { return [] }
            guard ends.count > 1 else { return [from] }
            let count = (ends[1] - from + 7) % 7
            return (0...count).map { (from + $0) % 7 }
        }
    }

    private static func index(_ name: String) -> Int? {
        names.firstIndex(of: String(name.trimmingCharacters(in: .whitespaces).prefix(2)).lowercased())
    }

    private static func groups(_ pattern: String, in text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<match.numberOfRanges).map { group in
            Range(match.range(at: group), in: text).map { String(text[$0]) } ?? ""
        }
    }
}
