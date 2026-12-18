import Foundation

extension LiveSession {
    /// The own birthday, its audience and the reminder switch (web `birthdays.get`); defaults for
    /// guests, who have no account record.
    public func loadOwnBirthday() async throws -> Birthdays.Own {
        guard phase == .signedIn else { return Birthdays.Own() }
        return Birthdays.Own(json: try await call("birthday"))
    }

    /// Change some of the settings (`day`, `show_year`, `audience`, `reminders`); every device gets
    /// them, and the people in the audience get the new card.
    public func setOwnBirthday(day: BirthdayDay?? = nil, showYear: Bool? = nil, audience: Birthdays.Audience? = nil,
                               reminders: Bool? = nil) async throws -> Birthdays.Own {
        guard phase == .signedIn else { return Birthdays.Own() }
        var change: JSONValue = [:]
        if let day { change["day"] = day?.json ?? .null }
        if let showYear { change["show_year"] = .bool(showYear) }
        if let audience { change["audience"] = .string(audience.rawValue) }
        if let reminders { change["reminders"] = .bool(reminders) }
        return Birthdays.Own(json: try await call("birthday_set", ["change": change]))
    }
}
