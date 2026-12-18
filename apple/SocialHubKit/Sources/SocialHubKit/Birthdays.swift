import Foundation

// Birthdays (docs/specs/birthdays.md). Pure rules, the same as the web's `lib/birthdays.ts`:
// validation, the 29 Feb rule, who has a birthday today and the morning reminder plan.
// Sharing is decided by the Rust core (`birthday.rs`): the own birthday travels only inside the
// encrypted peer card to the chosen audience; a birthday of an imported contact is a private
// contact field.

/// A day and month with an optional year.
public struct BirthdayDay: Codable, Hashable, Sendable {
    public var m: Int
    public var d: Int
    public var y: Int?
    public init(m: Int, d: Int, y: Int? = nil) { self.m = m; self.d = d; self.y = y }

    public init?(_ json: JSONValue) {
        guard let m = json["m"].int, let d = json["d"].int else { return nil }
        self.init(m: m, d: d, y: json["y"].int)
        guard Birthdays.valid(self) else { return nil }
    }

    public var json: JSONValue {
        var out: JSONValue = ["m": .number(Double(m)), "d": .number(Double(d))]
        if let y { out["y"] = .number(Double(y)) }
        return out
    }
}

public enum Birthdays {
    /// Who may see the own birthday (the core's `audience`).
    public enum Audience: String, CaseIterable, Codable, Sendable, Identifiable {
        case nobody, close, met
        public var id: String { rawValue }
        public var label: String {
            switch self {
            case .nobody: return L10n.Profile.birthdayAudienceNobody
            case .close: return L10n.Profile.birthdayAudienceClose
            case .met: return L10n.Profile.birthdayAudienceMet
            }
        }
    }

    /// The own settings record (`birthday` / `birthday_set` ops).
    public struct Own: Equatable, Sendable {
        public var day: BirthdayDay?
        /// "Show my age / year": the year is shared only when this is on.
        public var showYear = false
        public var audience = Audience.close
        /// The "Birthday reminders" switch, on by default.
        public var reminders = true
        public init(day: BirthdayDay? = nil, showYear: Bool = false, audience: Audience = .close, reminders: Bool = true) {
            self.day = day; self.showYear = showYear; self.audience = audience; self.reminders = reminders
        }
        public init(json: JSONValue) {
            day = BirthdayDay(json["day"])
            showYear = json["show_year"].bool ?? false
            audience = json["audience"].string.flatMap(Audience.init(rawValue:)) ?? .close
            reminders = json["reminders"].bool ?? true
        }
    }

    private static let daysInMonth = [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]

    public static func isLeap(_ year: Int) -> Bool { (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 }

    /// The core's rule: a real date, a year 1900–2200, 29 Feb only in a leap year.
    public static func valid(_ day: BirthdayDay) -> Bool {
        guard (1...12).contains(day.m), day.d >= 1, day.d <= daysInMonth[day.m - 1] else { return false }
        guard let y = day.y else { return true }
        guard (1900...2200).contains(y) else { return false }
        return !(day.m == 2 && day.d == 29) || isLeap(y)
    }

    /// The day it is celebrated in `year`: 29 Feb becomes 28 Feb in a year without a 29 Feb.
    public static func dayIn(_ day: BirthdayDay, year: Int) -> (m: Int, d: Int) {
        day.m == 2 && day.d == 29 && !isLeap(year) ? (2, 28) : (day.m, day.d)
    }

    public static func isBirthday(_ day: BirthdayDay, on date: Date, calendar: Calendar = .current) -> Bool {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        guard let y = parts.year, let m = parts.month, let d = parts.day else { return false }
        let on = dayIn(day, year: y)
        return on.m == m && on.d == d
    }

    /// The age they turn, when the year is known.
    public static func turning(_ day: BirthdayDay, on date: Date, calendar: Calendar = .current) -> Int? {
        guard let y = day.y else { return nil }
        return calendar.component(.year, from: date) - y
    }

    /// Local morning time of the reminder.
    public static let reminderHour = 9

    public struct Person: Equatable, Sendable {
        /// A person's app id, or `CatchUp`'s `contact:<id>` key for an imported contact.
        public var key: String
        public var name: String
        public var day: BirthdayDay
        /// Set for a SocialHub person (opens the chat); an imported contact has `contactId`.
        public var chatPersonId: String?
        public var contactId: String?
        public init(key: String, name: String, day: BirthdayDay, chatPersonId: String? = nil, contactId: String? = nil) {
            self.key = key; self.name = name; self.day = day; self.chatPersonId = chatPersonId; self.contactId = contactId
        }
    }

    public struct Reminder: Codable, Equatable, Sendable {
        /// One per person and year, the same on every device: a booked reminder is replaced, never doubled.
        public var id: String
        public var key: String
        public var title: String
        public var date: Date
        public var personId: String?
        public var contactId: String?
    }

    public static func title(for name: String) -> String { L10n.Notifications.birthdayToday(name: name) }

    /// The birthdays on `days` consecutive days from today (1 = only today) as 09:00 reminders, each
    /// person once per day; none when the switch is off. Today's reminder is returned even when
    /// 09:00 has passed (the booking layer decides whether it is still worth showing).
    public static func reminders(_ people: [Person], now: Date, on: Bool, days: Int = 1, calendar: Calendar = .current) -> [Reminder] {
        guard on else { return [] }
        var out: [Reminder] = []
        let today = calendar.startOfDay(for: now)
        for offset in 0..<max(1, days) {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            let year = calendar.component(.year, from: day)
            let morning = calendar.date(bySettingHour: reminderHour, minute: 0, second: 0, of: day) ?? day
            var seen = Set<String>()
            for person in people where valid(person.day) && isBirthday(person.day, on: day, calendar: calendar) {
                guard seen.insert(person.key).inserted else { continue }
                out.append(Reminder(id: "birthday.\(person.key).\(year)", key: person.key, title: title(for: person.name),
                                    date: morning, personId: person.chatPersonId, contactId: person.contactId))
            }
        }
        return out.sorted { ($0.date, $0.key) < ($1.date, $1.key) }
    }

    /// Days on which a person already gets a birthday reminder: the catch-up nudge for the same
    /// person that day is dropped (`CatchUp.Input.occasions`; one reminder, never stacked).
    public static func occasions(_ people: [Person], now: Date, on: Bool, days: Int = 1, calendar: Calendar = .current) -> [(key: String, day: Date)] {
        reminders(people, now: now, on: on, days: days, calendar: calendar).map { ($0.key, calendar.startOfDay(for: $0.date)) }
    }

    /// One device books (the catch-up lease holder); the others stay silent, so a person gets one notification.
    public static func shouldBook(isBooker: Bool, on: Bool) -> Bool { isBooker && on }
}
