// Web counterpart: frontend/src/lib/post-time.ts.
import Foundation

public enum PostTime {
    #if canImport(Darwin)
    private final class RelativeCache: @unchecked Sendable {
        private let lock = NSLock()
        private var formatters: [String: RelativeDateTimeFormatter] = [:]

        func formatter(_ locale: Locale, short: Bool) -> RelativeDateTimeFormatter {
            let key = "\(locale.identifier)|\(short)"
            lock.lock(); defer { lock.unlock() }
            if let formatter = formatters[key] { return formatter }
            let formatter = RelativeDateTimeFormatter()
            formatter.locale = locale
            formatter.dateTimeStyle = .named
            if short { formatter.unitsStyle = .short }
            formatters[key] = formatter
            return formatter
        }
    }

    private static let relativeCache = RelativeCache()
    #endif

    public static func label(_ post: Post, now: Date, compact: Bool = false, calendar: Calendar = .current,
                             locale: Locale = L10n.locale) -> String {
        guard let created = post.createdAt ?? ListGrouper.postDate(post.time) else { return post.time }
        return label(created: created, now: now, compact: compact, calendar: calendar, locale: locale)
    }

    /// The same label for a bare time (a shared post's snapshot, docs/specs/chat-shared-items.md).
    public static func label(created: Date, now: Date, compact: Bool = false, calendar: Calendar = .current,
                             locale: Locale = L10n.locale) -> String {
        let elapsed = max(0, now.timeIntervalSince(created))
        let minutes = Int(elapsed / 60)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: created),
                                           to: calendar.startOfDay(for: now)).day ?? 0
        let english = locale.language.languageCode?.identifier == "en"
        #if canImport(Darwin)
        // Only other languages need Foundation's relative wording; built once per locale and width.
        func relative(short: Bool = false) -> RelativeDateTimeFormatter { Self.relativeCache.formatter(locale, short: short) }
        #endif
        if minutes == 0 {
            #if canImport(Darwin)
            if !english { return relative().localizedString(from: DateComponents(second: 0)) }
            #endif
            return "just now" // i18n-ignore: English variant of the locale formatter above
        }
        if minutes < 60 {
            #if canImport(Darwin)
            if !english {
                return relative(short: true).localizedString(from: DateComponents(minute: -minutes))
            }
            #endif
            return "\(minutes) min ago" // i18n-ignore: English variant of the locale formatter above
        }
        if days == 0 && minutes < 240 {
            let hours = minutes / 60
            if compact {
                #if canImport(Darwin)
                if !english {
                    let measurement = MeasurementFormatter()
                    measurement.locale = locale
                    measurement.unitOptions = .providedUnit
                    measurement.unitStyle = .short
                    return measurement.string(from: Measurement(value: Double(hours), unit: UnitDuration.hours))
                }
                #endif
                return "\(hours) h"
            }
            #if canImport(Darwin)
            if !english { return relative().localizedString(from: DateComponents(hour: -hours)) }
            #endif
            return hours == 1 ? "1 hour ago" : "\(hours) hours ago" // i18n-ignore: English variant of the locale formatter above
        }
        func text(_ style: SharedFormatters.Style) -> String {
            SharedFormatters.string(created, style, locale: locale, timeZone: calendar.timeZone, calendar: calendar)
        }
        if days == 0 || days == 1 {
            var day = days == 0 ? "today" : "yesterday"
            #if canImport(Darwin)
            if !english { day = relative().localizedString(from: DateComponents(day: -days)) }
            #endif
            if compact { return day }
            return "\(day), \(text(.shortTime))"
        }
        return text(.template(
            calendar.component(.year, from: created) == calendar.component(.year, from: now) ? "MMMd" : "yMMMd"
        ))
    }
}
