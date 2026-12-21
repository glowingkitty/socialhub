// Web counterpart: frontend/src/lib/meeting-date.ts.
import Foundation

public enum MeetingDate {
    public enum Precision: String, CaseIterable {
        case unset, year, month, exact
    }

    public static func precision(_ value: String?) -> Precision {
        guard let value, !value.isEmpty else { return .unset }
        if partialValue(year: value, month: nil) != nil { return .year }
        if value.count == 7, value == partialValue(year: String(value.prefix(4)), month: String(value.suffix(2))) {
            return .month
        }
        return .exact
    }

    public static func partialValue(year: String, month: String?) -> String? {
        guard year.count == 4, year.allSatisfy({ $0.isASCII && $0.isNumber }), year != "0000" else { return nil }
        guard let month else { return year }
        guard month.count == 2, month.allSatisfy({ $0.isASCII && $0.isNumber }),
              let number = Int(month), (1...12).contains(number) else { return nil }
        return "\(year)-\(month)" // i18n-ignore: stored value
    }

    private static func partialDisplay(_ value: String?) -> String? {
        guard let value else { return nil }
        switch precision(value) {
        case .year: return value
        case .month: return parse(value + "-01").map { L10nFormat.date($0, template: "MMMMyyyy") }
        default: return nil
        }
    }

    public static func parse(_ value: String?) -> Date? {
        guard let value else { return nil }
        if value.count == 10 {
            return SharedFormatters.date(value, .format("yyyy-MM-dd"), locale: Locale(identifier: "en_US_POSIX"))
        }
        return SharedFormatters.parseISO(value)
    }

    public static func summary(_ place: MeetingPlace, now: Date = Date(), calendar: Calendar = .current) -> String {
        if let when = partialDisplay(place.date) { return L10n.Places.metAtWhen(place: place.name, when: when) }
        guard let date = parse(place.date) else { return L10n.Places.metAt(place: place.name) }
        let today = calendar.startOfDay(for: now)
        let meetingDay = calendar.startOfDay(for: date)
        let days = calendar.dateComponents([.day], from: meetingDay, to: today).day ?? 0
        let when: String
        switch days {
        case 0..<7:
            var style = Date.AnchoredRelativeFormatStyle(anchor: meetingDay, allowedFields: [.day], presentation: .named, calendar: calendar)
            style.locale = L10n.locale
            when = today.formatted(style)
        case 7..<28:
            let week = calendar.date(byAdding: .weekOfYear, value: -(days / 7), to: today) ?? meetingDay
            var style = Date.AnchoredRelativeFormatStyle(anchor: week, allowedFields: [.week], presentation: .named, calendar: calendar)
            style.locale = L10n.locale
            when = today.formatted(style)
        default:
            when = L10nFormat.date(date, template: "MMMMyyyy")
        }
        return L10n.Places.metAtWhen(place: place.name, when: when)
    }

    /// Keep a Spotlight subtitle stable between refreshes (no relative dates).
    static func spotlightMonth(_ value: String?) -> String? {
        partialDisplay(value) ?? parse(value).map { L10nFormat.date($0, template: "MMMMyyyy") }
    }

    public static func detail(_ value: String?) -> String? {
        if let partial = partialDisplay(value) { return partial }
        guard let value, let date = parse(value) else { return nil }
        // "10 December 2026 · 22:31", like the web.
        let day = date.formatted(Date.FormatStyle(date: .long, time: .omitted).locale(L10n.locale))
        if value.count == 10 { return day }
        let time = date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(L10n.locale))
        return "\(day) · \(time)" // i18n-ignore: no words (a separator between the date and the time)
    }
}
