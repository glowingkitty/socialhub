// Web counterpart: frontend/src/lib/meeting-date.ts.
import Foundation

public enum MeetingDate {
    public static func parse(_ value: String?) -> Date? {
        guard let value else { return nil }
        if value.count == 10 {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            return formatter.date(from: value)
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: value) { return date }
        iso.formatOptions = [.withInternetDateTime]
        return iso.date(from: value)
    }

    public static func summary(_ place: MeetingPlace, now: Date = Date(), calendar: Calendar = .current) -> String {
        guard let date = parse(place.date) else { return "You met at \(place.name)" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date),
                                           to: calendar.startOfDay(for: now)).day ?? 0
        let when: String
        switch days {
        case 0: when = "today"
        case 1: when = "yesterday"
        case 2..<14: when = "\(days) days ago"
        case 14..<60: when = "\(days / 7) weeks ago"
        default:
            let month = DateFormatter()
            month.locale = Locale(identifier: "en")
            month.dateFormat = "MMMM yyyy"
            when = "in \(month.string(from: date))"
        }
        return "You met \(when) at \(place.name)"
    }

    public static func detail(_ value: String?) -> String? {
        guard let value, let date = parse(value) else { return nil }
        return date.formatted(date: .long, time: value.count == 10 ? .omitted : .shortened)
    }
}
