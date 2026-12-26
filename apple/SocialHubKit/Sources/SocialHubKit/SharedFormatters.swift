// Web counterpart: none (Apple performance seam; the web builds its Intl formatters in the browser).
// Creating an (ISO8601)DateFormatter loads ICU data and costs milliseconds, up to a visible hang on
// first use, so every formatter in the app comes from here. Cached formatters are shared between
// threads (Foundation formatters are thread-safe) and must never be changed by a caller.
import Foundation

public enum SharedFormatters {
    public enum Style: Hashable, Sendable {
        /// A fixed pattern ("HH:mm").
        case format(String)
        /// A localised template ("MMMd").
        case template(String)
        /// `timeStyle = .short`.
        case shortTime
        case mediumDateShortTime
        /// "Today", "Yesterday" in the system's own words, other days as a medium date.
        case relativeDate
    }

    private struct Key: Hashable {
        var style: Style
        var locale: String
        var timeZone: String
        var calendar: String
    }

    private final class Cache: @unchecked Sendable {
        let lock = NSLock()
        var dates: [Key: DateFormatter] = [:]
        var parsed: [String: Date?] = [:]
        var created = 0
        var localeObserver: NSObjectProtocol?

        init() {
            // The 12/24-hour setting changes formats without changing the locale identifier.
            localeObserver = NotificationCenter.default.addObserver(
                forName: NSLocale.currentLocaleDidChangeNotification, object: nil, queue: nil
            ) { [weak self] _ in
                guard let self else { return }
                self.lock.lock(); defer { self.lock.unlock() }
                self.dates = [:]
            }
        }
    }

    private final class ISO: @unchecked Sendable {
        let formatter = ISO8601DateFormatter()
        init(_ options: ISO8601DateFormatter.Options) { formatter.formatOptions = options }
    }

    private static let cache = Cache()
    private static let fractional = ISO([.withInternetDateTime, .withFractionalSeconds])
    private static let plain = ISO([.withInternetDateTime])
    private static let day = ISO([.withFullDate])
    private static let parsedLimit = 4_000

    /// How many `DateFormatter`s have been built (tests: rendering again must not add any).
    static var createdCount: Int {
        cache.lock.lock(); defer { cache.lock.unlock() }
        return cache.created
    }

    // MARK: ISO 8601

    /// An RFC 3339 instant, with or without fractional seconds. Each string is parsed once.
    public static func parseISO(_ value: String) -> Date? {
        cache.lock.lock()
        let known = cache.parsed[value]
        cache.lock.unlock()
        if let known { return known }
        let date = fractional.formatter.date(from: value) ?? plain.formatter.date(from: value)
        cache.lock.lock(); defer { cache.lock.unlock() }
        if cache.parsed.count >= parsedLimit { cache.parsed.removeAll(keepingCapacity: true) }
        cache.parsed.updateValue(date, forKey: value)
        return date
    }

    /// UTC with milliseconds, like the web's `Date.toISOString()`.
    public static func isoMilliseconds(_ date: Date) -> String { fractional.formatter.string(from: date) }

    /// UTC without fractional seconds ("2026-12-05T08:00:00Z").
    public static func isoSeconds(_ date: Date) -> String { plain.formatter.string(from: date) }

    /// The UTC day ("2026-12-05").
    public static func isoDay(_ date: Date) -> String { day.formatter.string(from: date) }

    // MARK: Display

    public static func string(_ date: Date, _ style: Style, locale: Locale = .current,
                              timeZone: TimeZone = .current, calendar: Calendar? = nil) -> String {
        formatter(style, locale: locale, timeZone: timeZone, calendar: calendar).string(from: date)
    }

    public static func date(_ text: String, _ style: Style, locale: Locale, timeZone: TimeZone = .current) -> Date? {
        formatter(style, locale: locale, timeZone: timeZone, calendar: nil).date(from: text)
    }

    private static func formatter(_ style: Style, locale: Locale, timeZone: TimeZone,
                                  calendar: Calendar?) -> DateFormatter {
        let key = Key(style: style, locale: locale.identifier, timeZone: timeZone.identifier,
                      calendar: calendar.map { "\($0.identifier)" } ?? "")
        cache.lock.lock(); defer { cache.lock.unlock() }
        if let formatter = cache.dates[key] { return formatter }
        let formatter = DateFormatter()
        formatter.locale = locale
        if let calendar { formatter.calendar = calendar }
        formatter.timeZone = timeZone
        switch style {
        case .format(let pattern): formatter.dateFormat = pattern
        case .template(let template): formatter.setLocalizedDateFormatFromTemplate(template)
        case .shortTime: formatter.timeStyle = .short
        case .mediumDateShortTime:
            formatter.dateStyle = .medium
            formatter.timeStyle = .short
        case .relativeDate:
            formatter.dateStyle = .medium
            formatter.timeStyle = .none
            formatter.doesRelativeDateFormatting = true
        }
        cache.dates[key] = formatter
        cache.created += 1
        return formatter
    }

    /// Loads ICU's date data away from the main thread, so the first list does not pay for it.
    public static func prewarm() {
        let now = Date()
        _ = parseISO(isoMilliseconds(now))
        _ = string(now, .format("HH:mm"), locale: Locale(identifier: "en_GB"))
        _ = string(now, .format("EEE d MMM"), locale: Locale(identifier: "en_GB"))
        _ = string(now, .template("MMMd"))
        _ = string(now, .shortTime)
        _ = string(now, .mediumDateShortTime)
    }
}
