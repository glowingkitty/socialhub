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
        let today = calendar.startOfDay(for: now)
        let meetingDay = calendar.startOfDay(for: date)
        let days = calendar.dateComponents([.day], from: meetingDay, to: today).day ?? 0
        let when: String
        switch days {
        case 0..<7:
            when = today.formatted(Date.AnchoredRelativeFormatStyle(
                anchor: meetingDay, allowedFields: [.day], presentation: .named, calendar: calendar))
        case 7..<28:
            let week = calendar.date(byAdding: .weekOfYear, value: -(days / 7), to: today) ?? meetingDay
            when = today.formatted(Date.AnchoredRelativeFormatStyle(
                anchor: week, allowedFields: [.week], presentation: .named, calendar: calendar))
        default:
            let month = DateFormatter()
            month.setLocalizedDateFormatFromTemplate("MMMM yyyy")
            when = month.string(from: date)
        }
        return "You met at \(place.name) · \(when)"
    }

    public static func detail(_ value: String?) -> String? {
        guard let value, let date = parse(value) else { return nil }
        return date.formatted(date: .long, time: value.count == 10 ? .omitted : .shortened)
    }
}
