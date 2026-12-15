// Locale-aware dates, times, relative times, numbers, lists and durations in the UI language
// (docs/i18n.md). Web counterpart: frontend/src/lib/i18n/format.ts. Use these instead of
// formatters with a fixed locale or hand-built English date text.
import Foundation

public enum L10nFormat {
    public static func date(_ date: Date, style: Date.FormatStyle.DateStyle = .abbreviated) -> String {
        date.formatted(Date.FormatStyle(date: style, time: .omitted).locale(L10n.locale))
    }

    public static func time(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened).locale(L10n.locale))
    }

    public static func dateTime(_ date: Date, dateStyle: Date.FormatStyle.DateStyle = .abbreviated) -> String {
        date.formatted(Date.FormatStyle(date: dateStyle, time: .shortened).locale(L10n.locale))
    }

    /// A date from a template of fields (`"EEEMMMd"`, `"MMMMy"`), ordered for the language.
    public static func date(_ date: Date, template: String, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = L10n.locale
        formatter.timeZone = timeZone
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: date)
    }

    /// "3 min ago", "in 2 days", "yesterday"; under 45 seconds "now".
    public static func relative(_ date: Date, to now: Date = Date(), short: Bool = true) -> String {
        if abs(date.timeIntervalSince(now)) < 45 {
            return now.formatted(Date.RelativeFormatStyle(presentation: .named, unitsStyle: short ? .abbreviated : .wide, locale: L10n.locale))
        }
        #if canImport(Darwin)
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = L10n.locale
        formatter.unitsStyle = short ? .short : .full
        formatter.dateTimeStyle = .named
        return formatter.localizedString(for: date, relativeTo: now)
        #else
        // Linux (kit tests): relative to the real clock.
        return date.formatted(Date.RelativeFormatStyle(presentation: .named, unitsStyle: short ? .abbreviated : .wide, locale: L10n.locale))
        #endif
    }

    public static func number(_ value: Int) -> String {
        value.formatted(IntegerFormatStyle<Int>().locale(L10n.locale))
    }

    public static func number(_ value: Double, fractionDigits: Int = 1) -> String {
        value.formatted(FloatingPointFormatStyle<Double>().precision(.fractionLength(0...fractionDigits)).locale(L10n.locale))
    }

    public static func percent(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0)).locale(L10n.locale))
    }

    /// "a, b and c" in the UI language.
    public static func list(_ items: [String]) -> String {
        items.formatted(ListFormatStyle<StringStyle, [String]>(memberStyle: StringStyle()).locale(L10n.locale))
    }

    /// A spoken duration: "1 hr, 5 min" / "1 Std., 5 Min.".
    public static func duration(_ seconds: TimeInterval, wide: Bool = false) -> String {
        let s = max(0, Int(seconds.rounded()))
        let units: Set<Duration.UnitsFormatStyle.Unit> = s >= 3600 ? [.hours, .minutes] : s >= 60 ? [.minutes] : [.seconds]
        return Duration.seconds(s).formatted(Duration.UnitsFormatStyle(allowedUnits: units, width: wide ? .wide : .abbreviated).locale(L10n.locale))
    }

    /// Plain string member style for `list(_:)`.
    public struct StringStyle: FormatStyle, Sendable {
        public init() {}
        public func format(_ value: String) -> String { value }
    }

    /// A clock-style duration for media and calls: 0:07, 3:25, 1:02:03 (same in every language).
    public static func clock(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
}
