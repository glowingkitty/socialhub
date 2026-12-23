// "Your scheduled post" (owner, 23 Dec 2026). Web counterparts: frontend/src/lib/scheduled-posts.ts
// and ScheduledOwnPosts.tsx (`scheduledWhen`).
import Foundation

public enum ScheduledPosts {
    /// Your posts still waiting, soonest first (messages and past or failed ones left out).
    public static func upcoming(_ items: [ScheduledItem], now: Date) -> [ScheduledItem] {
        items.filter { $0.chatId == nil && $0.status == .scheduled && $0.due > now }
            .sorted { $0.due == $1.due ? $0.id < $1.id : $0.due < $1.due }
    }

    /// "Today at 19:30", "Tomorrow at 09:00", "Fri, 27 Dec at 15:00" in the calendar's time zone.
    public static func when(_ at: Date, now: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        let time = DateFormatter()
        time.locale = locale
        time.timeZone = calendar.timeZone
        time.dateStyle = .none
        time.timeStyle = .short
        let clock = time.string(from: at)
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: at)).day ?? 0
        if days == 0 { return L10n.Schedule.whenToday(time: clock) }
        if days == 1 { return L10n.Schedule.whenTomorrow(time: clock) }
        let day = DateFormatter()
        day.locale = locale
        day.timeZone = calendar.timeZone
        day.setLocalizedDateFormatFromTemplate("EEEdMMM")
        return L10n.Schedule.whenDay(day: day.string(from: at), time: clock)
    }
}
