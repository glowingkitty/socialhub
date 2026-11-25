// Web counterpart: frontend/src/lib/post-time.ts.
import Foundation

public enum PostTime {
    public static func label(_ post: Post, now: Date, compact: Bool = false, calendar: Calendar = .current,
                             locale: Locale = .current) -> String {
        guard let created = post.createdAt ?? ListGrouper.postDate(post.time) else { return post.time }
        let elapsed = max(0, now.timeIntervalSince(created))
        let minutes = Int(elapsed / 60)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: created),
                                           to: calendar.startOfDay(for: now)).day ?? 0
        let english = locale.language.languageCode?.identifier == "en"
        #if canImport(Darwin)
        let relative = RelativeDateTimeFormatter()
        relative.locale = locale
        relative.dateTimeStyle = .named
        #endif
        if minutes == 0 {
            #if canImport(Darwin)
            if !english { return relative.localizedString(from: DateComponents(second: 0)) }
            #endif
            return "just now"
        }
        if minutes < 60 {
            #if canImport(Darwin)
            if !english {
                relative.unitsStyle = .short
                return relative.localizedString(from: DateComponents(minute: -minutes))
            }
            #endif
            return "\(minutes) min ago"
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
            if !english { return relative.localizedString(from: DateComponents(hour: -hours)) }
            #endif
            return hours == 1 ? "1 hour ago" : "\(hours) hours ago"
        }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        if days == 0 || days == 1 {
            var day = days == 0 ? "today" : "yesterday"
            #if canImport(Darwin)
            if !english { day = relative.localizedString(from: DateComponents(day: -days)) }
            #endif
            if compact { return day }
            formatter.timeStyle = .short
            return "\(day), \(formatter.string(from: created))"
        }
        formatter.setLocalizedDateFormatFromTemplate(
            calendar.component(.year, from: created) == calendar.component(.year, from: now) ? "MMMd" : "yMMMd"
        )
        return formatter.string(from: created)
    }
}
