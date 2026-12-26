// Birthday reminders (docs/specs/birthdays.md): LOCAL notifications, worked out on this device
// from the birthdays the people you've met shared with you (peer cards), the birthdays you
// entered for imported contacts, or read from the phone's contact card. Nothing goes to the server.
//
// - One notification per person and year (`birthday.<key>.<year>`), at 09:00 local, booked up to
//   two weeks ahead so a closed app still shows it.
// - One device books: the catch-up lease holder (`CatchUp.claim`); the others stay silent, so a
//   person gets a single notification across the user's devices.
// - A birthday reminder replaces that day's catch-up nudge for the same person
//   (`CatchUp.Input.occasions`) and counts toward the two a week (`noteNudged`).
// - "Message" (and the tap) opens the SocialHub chat, or for an imported contact the messenger
//   chosen by the same rules as the profile icons and Spotlight (`performContactAction`).
//
// Called from `CatchUpScheduler.run`. Web counterpart: none (no local notifications in a browser;
// the rules are shared in frontend/src/lib/birthdays.ts).
import Foundation
import UserNotifications
import SocialHubKit

@MainActor
final class BirthdayScheduler {
    static let shared = BirthdayScheduler()

    /// How far ahead reminders are booked.
    static let horizonDays = 14
    static let category = "birthday"
    /// A reminder whose morning passed is still shown, until this hour.
    private static let lateUntilHour = 21

    struct Booked: Codable, Equatable {
        var id: String
        var key: String
        var date: Date
    }

    struct Outcome {
        /// Days on which these people get a birthday reminder (the catch-up nudge steps aside).
        var occasions: [CatchUp.Occasion] = []
        /// Reminders that were shown: they count toward the week's nudges.
        var shown: [Booked] = []
    }

    private static let bookedKey = "socialhub-birthday-booked"
    private static let doneKey = "socialhub-birthday-done"
    @ObservationIgnored private var own = Birthdays.Own()
    @ObservationIgnored private var ownLoaded = Date.distantPast

    private var booked: [Booked] {
        get { (PrivatePrefs.shared.data(forKey: Self.bookedKey).flatMap { try? JSONDecoder().decode([Booked].self, from: $0) }) ?? [] }
        set { PrivatePrefs.shared.set(try? JSONEncoder().encode(newValue), forKey: Self.bookedKey) }
    }
    /// Reminder ids already shown on this device (a re-plan the same day does not show them again).
    private var done: Set<String> {
        get { Set(PrivatePrefs.shared.stringArray(forKey: Self.doneKey) ?? []) }
        set { PrivatePrefs.shared.set(Array(newValue.suffix(200)), forKey: Self.doneKey) }
    }

    /// The switch or the own birthday changed: plan again now.
    func settingsChanged() {
        ownLoaded = .distantPast
        Task { await CatchUpScheduler.shared.run(force: true) }
    }

    // MARK: People

    /// Everyone with a known birthday: connections who shared theirs, and saved contacts with one.
    func people(_ model: AppModel) -> [Birthdays.Person] {
        var out: [Birthdays.Person] = []
        if let live = model.guest.live, live.isSignedIn {
            for person in model.allPeople where person.id.hasPrefix("acct:") && !model.isBlocked(person.id) {
                guard let day = live.peerBirthdays[String(person.id.dropFirst(5))] else { continue }
                out.append(Birthdays.Person(key: person.id, name: ProfileInfo.firstName(person.privateName?.isEmpty == false ? person.privateName! : person.name),
                                            day: day, chatPersonId: person.id))
            }
        }
        for contact in model.state.contacts {
            guard let day = contact.birthday else { continue }
            out.append(Birthdays.Person(key: CatchUp.contactKey(contact.id), name: ProfileInfo.firstName(ContactBook.displayName(contact)),
                                        day: day, contactId: contact.id))
        }
        return out
    }

    private func ownSettings(_ model: AppModel, now: Date) async -> Birthdays.Own {
        if now.timeIntervalSince(ownLoaded) < 5 * 60 { return own }
        ownLoaded = now
        if let live = model.guest.live, live.isSignedIn, let fresh = try? await live.loadOwnBirthday() { own = fresh }
        else if model.guest.live?.isSignedIn != true { own = BirthdayStore.demo }
        return own
    }

    // MARK: Booking

    /// Records reminders that were shown, then (on the booking device only, with permission) books
    /// the next two weeks and drops what no longer applies. Returns the days to keep free of nudges.
    func run(model: AppModel, isBooker: Bool, permitted: Bool, now: Date, calendar: Calendar = .current) async -> Outcome {
        var outcome = Outcome()
        var current = booked
        let passed = current.filter { now.timeIntervalSince($0.date) > 120 }
        if !passed.isEmpty {
            outcome.shown = passed
            done.formUnion(passed.map(\.id))
            current.removeAll { item in passed.contains { $0.id == item.id } }
        }
        let settings = await ownSettings(model, now: now)
        let center = UNUserNotificationCenter.current()
        guard Birthdays.shouldBook(isBooker: isBooker, on: settings.reminders), permitted else {
            if !current.isEmpty { center.removePendingNotificationRequests(withIdentifiers: current.map(\.id)) }
            booked = []
            return outcome
        }
        let plan = Birthdays.reminders(people(model), now: now, on: true, days: Self.horizonDays, calendar: calendar)
            .filter { !done.contains($0.id) }
        let hour = calendar.component(.hour, from: now)
        var wanted: [Birthdays.Reminder] = []
        for reminder in plan {
            if reminder.date > now.addingTimeInterval(60) { wanted.append(reminder); continue }
            // Today's morning has passed: still show it (shortly), unless it is late in the evening.
            guard calendar.isDate(reminder.date, inSameDayAs: now), hour < Self.lateUntilHour else { continue }
            var late = reminder
            late.date = now.addingTimeInterval(10)
            wanted.append(late)
        }
        let wantedIds = Set(wanted.map(\.id))
        let stale = current.filter { !wantedIds.contains($0.id) }.map(\.id)
        if !stale.isEmpty { center.removePendingNotificationRequests(withIdentifiers: stale) }
        current.removeAll { !wantedIds.contains($0.id) }
        for reminder in wanted where !current.contains(where: { $0.id == reminder.id && $0.date == reminder.date }) {
            current.removeAll { $0.id == reminder.id }
            do {
                try await center.add(Self.request(reminder, calendar: calendar))
                current.append(Booked(id: reminder.id, key: reminder.key, date: reminder.date))
            } catch { continue }
        }
        booked = current
        outcome.occasions = plan.map { CatchUp.Occasion(key: $0.key, day: calendar.startOfDay(for: $0.date)) }
        return outcome
    }

    static func request(_ reminder: Birthdays.Reminder, calendar: Calendar) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        QuietNotifications.apply(content) // lockdown: "New message" only
        content.sound = .default
        content.categoryIdentifier = category
        content.threadIdentifier = reminder.id
        var info: [String: Any] = ["birthday": reminder.key]
        if let person = reminder.personId { info["person"] = person }
        if let contact = reminder.contactId { info["contact"] = contact }
        content.userInfo = info
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: reminder.date)
        return UNNotificationRequest(identifier: reminder.id, content: content,
                                     trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
    }

    static var notificationCategory: UNNotificationCategory {
        UNNotificationCategory(
            identifier: category,
            actions: [UNNotificationAction(identifier: "message", title: L10n.Notifications.birthdayMessage, options: [.foreground])],
            intentIdentifiers: [], options: [])
    }

    // MARK: Taps

    /// The tap or "Message": the SocialHub chat, or the imported contact's messenger.
    func open(person: String?, contact: String?, model: AppModel?) {
        guard let model else { return }
        if let person, model.person(person) != nil {
            model.performContactAction(.message(person))
        } else if let contact {
            model.performContactAction(.message(contact))
        }
    }
}
