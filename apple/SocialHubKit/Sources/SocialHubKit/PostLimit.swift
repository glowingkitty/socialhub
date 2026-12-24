// A posting limit in words: which one was reached and when posting works again (web
// `lib/post-limit.ts`). The core keeps what the server says about it behind the code
// (`429: scheduled_day_full {"day":"2026-12-26","limit":10}`); without a time in it no time is claimed.
import Foundation

public enum PostLimitCopy {
    private struct Facts: Decodable {
        var day: String?
        var limit: Int?
        var period: String?
        var quota: String?
        var resets_at: String?
        var retry_after: Double?
    }

    /// The sentence for a refused post, or nil when the error is no posting limit.
    public static func message(_ error: Error, now: Date = Date(), timeZone: TimeZone = .current) -> String? {
        let raw = (error as? CoreError)?.raw ?? String(describing: error)
        let facts = parse(raw)
        let again = facts?.retry_after.map { when(now.addingTimeInterval($0), now: now, timeZone: timeZone) }
        switch CoreErrors.code(error) {
        case "scheduled_day_full":
            if facts?.period == "month", let next = facts?.resets_at.flatMap(dayText) { return L10n.Errors.limitMonthUsed(day: next) }
            guard let day = facts?.day.flatMap(dayText) else { return L10n.Schedule.dayFullError }
            if let limit = facts?.limit, ["posts", "public_posts", "private_posts"].contains(facts?.quota ?? "") {
                return L10n.Errors.limitDayFull(day: day, limit: limit)
            }
            return L10n.Errors.limitDayUsed(day: day)
        case "scheduled_waiting_full":
            return facts?.limit.map { L10n.Errors.limitWaiting(limit: $0) } ?? L10n.Schedule.waitingFull
        case "scheduled_too_fast":
            return again.map { L10n.Errors.limitScheduleSoon(when: $0) } ?? L10n.Schedule.tooFast
        case "post_rate_limited":
            return again.map { L10n.Errors.limitPostsSoon(when: $0) } ?? L10n.Composer.errorRateLimited
        case "quota_posts":
            // New posts a day (Plus 10, Pro 15, Max 20); the server's day ends at midnight UTC.
            return facts?.limit.map {
                L10n.Composer.quotaLimitPosts(limit: $0, period: L10n.Composer.quotaToday, reset: L10n.Composer.quotaTomorrow)
            } ?? L10n.Composer.quotaLimit
        case "daily_upload_limit":
            return again.map { L10n.Errors.limitUploadsUntil(when: $0) } ?? L10n.Composer.quotaLimit
        default:
            // Another limit: say so without promising a time.
            return raw.hasPrefix("429") ? L10n.Composer.quotaLimit : nil
        }
    }

    private static func parse(_ raw: String) -> Facts? {
        guard let start = raw.firstIndex(of: "{") else { return nil }
        return try? JSONDecoder().decode(Facts.self, from: Data(raw[start...].utf8))
    }

    /// The clock time today, or the date with it on another day.
    private static func when(_ at: Date, now: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return L10nFormat.date(at, template: calendar.isDate(at, inSameDayAs: now) ? "jmm" : "dMMMMjmm", timeZone: timeZone)
    }

    /// "26 December" from `2026-12-26` or an ISO time; the server's quota days are UTC days.
    private static func dayText(_ value: String) -> String? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate]
        return formatter.date(from: String(value.prefix(10))).map(QuotaCopy.dayMonth)
    }
}
