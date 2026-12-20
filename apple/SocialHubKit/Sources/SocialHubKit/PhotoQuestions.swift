// Routine photo questions ("Does this photo look like them?"; owner rules, 19 Dec 2026).
//
// The server picks, at random and only among people you met in person (QR), whose private photo
// you are asked about, and offers at most one question a week (crates/socialhub-server
// photo_confirmation.rs). Its wake push carries nothing: this device loads the offered questions,
// words them from its own end-to-end encrypted contacts ("You met Alex at xHain last week") and
// books a local notification at a daytime moment (never 21:00–08:00 local time) within the
// catch-up cap: it counts as one of the week's two nudges (a `photo:<person>` mark in the synced
// catch-up state) and never lands on a day with another nudge or a birthday reminder.
// Pure logic; the app books it (PhotoQuestionScheduler.swift).
//
// Web counterpart: frontend/src/lib/photo-questions.ts (tests: frontend/tests/unit/photo-questions.spec.ts)
import Foundation

public enum PhotoQuestions {
    public static let quietFromHour = 21
    public static let quietUntilHour = 8
    /// Booked between 11:00 and 18:00, spread by a hash of the person and the day.
    static let slotStartHour = 11
    static let slotMinutes = 7 * 60
    /// The privacy policy section "Learn more" opens (heading "Private profile photo checks").
    public static let learnMoreSection = "private-profile-photo-checks"
    public static let notificationId = "photo-question"
    public static let categoryId = "photo-question"
    public static let personKey = "photo_question_person"
    public static let checkKey = "photo_question_check"

    public enum Answer: String, Sendable, CaseIterable {
        case yes, no, unsure
        public var actionId: String { "photo-question.\(rawValue)" }
        public init?(actionId: String) {
            guard let answer = Answer.allCases.first(where: { $0.actionId == actionId }) else { return nil }
            self = answer
        }
        public var title: String {
            switch self {
            case .yes: L10n.Notifications.photoQuestionYes
            case .no: L10n.Notifications.photoQuestionNo
            case .unsure: L10n.Notifications.photoQuestionUnsure
            }
        }
    }

    public struct Offered: Equatable, Sendable {
        public let person: String
        public let check: String
        public init(person: String, check: String) { self.person = person; self.check = check }

        public static func list(_ value: JSONValue) -> [Offered] {
            (value["questions"].array ?? []).compactMap { item in
                guard let person = item["person"].string, let check = item["check_id"].string else { return nil }
                return Offered(person: person, check: check)
            }
        }
    }

    public static func markKey(_ person: String) -> String {
        "photo:" + (person.hasPrefix("acct:") ? String(person.dropFirst(5)) : person)
    }

    /// Local night: 21:00 to 08:00.
    public static func isQuiet(_ date: Date, calendar: Calendar) -> Bool {
        let hour = calendar.component(.hour, from: date)
        return hour >= quietFromHour || hour < quietUntilHour
    }

    /// May the question about `person` show at `date`? Not at night; a question already shown
    /// this week stays; a new one needs room in the week's cap and a day without another nudge
    /// (`busy`: booked catch-up nudges and birthday reminders).
    public static func mayShow(_ person: String, at date: Date, state: CatchUp.State, busy: [Date] = [], calendar: Calendar) -> Bool {
        if isQuiet(date, calendar: calendar) { return false }
        let key = markKey(person)
        if let own = state.marks[key]?.nudgedAt, date.timeIntervalSince(own) < 7 * 86_400, date >= own { return true }
        let booked = busy.filter { calendar.isDate($0, equalTo: date, toGranularity: .weekOfYear) }.count
        if CatchUp.nudges(inWeekOf: date, state: state, calendar: calendar) + booked >= CatchUp.maxPerWeek { return false }
        if busy.contains(where: { calendar.isDate($0, inSameDayAs: date) }) { return false }
        return !state.marks.contains { other, mark in
            other != key && mark.nudgedAt.map { calendar.isDate($0, inSameDayAs: date) } == true
        }
    }

    /// When to show the question: the first day (from today, two weeks ahead) that may take it, at
    /// a daytime minute spread by the person and the day; nil when none qualifies.
    public static func slot(_ person: String, after now: Date, state: CatchUp.State, busy: [Date] = [], calendar: Calendar) -> Date? {
        let today = calendar.startOfDay(for: now)
        for offset in 0..<14 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            let minutes = Int(CatchUp.spread("\(markKey(person))|\(CatchUp.weekKey(day, calendar: calendar))|\(offset)") % UInt64(slotMinutes))
            guard let at = calendar.date(bySettingHour: slotStartHour, minute: 0, second: 0, of: day)?
                    .addingTimeInterval(Double(minutes) * 60) else { continue }
            var when = at
            if when <= now.addingTimeInterval(60) {
                // Today, later than planned: soon, if it is still daytime.
                guard offset == 0 else { continue }
                when = now.addingTimeInterval(5 * 60)
            }
            if mayShow(person, at: when, state: state, busy: busy, calendar: calendar) { return when }
        }
        return nil
    }

    /// The context from this device's own data: the name you know them by, where and when you met.
    public struct Context: Equatable, Sendable {
        public var name: String
        public var place: String?
        public var metAt: Date?
        public init(name: String, place: String? = nil, metAt: Date? = nil) { self.name = name; self.place = place; self.metAt = metAt }

        public init(person: Person?, contacts: [SavedContact]) {
            guard let person else { self.init(name: ""); return }
            let meeting = PrivateMessengers.record(for: person.id, in: contacts)?.meetingPlace ?? person.meetingPlace
            let named = (person.privateName?.isEmpty == false ? person.privateName : nil) ?? person.name
            self.init(name: ProfileInfo.firstName(named), place: ChatMet.label(meeting),
                      metAt: MeetingDate.parse(meeting?.date))
        }
    }

    /// "Just a routine check, nothing's wrong. You met Alex at xHain last week. Does this photo look like them?"
    public static func question(_ context: Context, now: Date) -> String {
        let name = context.name
        guard !name.isEmpty else { return L10n.Notifications.photoQuestionAnon }
        switch (context.place, context.metAt) {
        case let (place?, met?): return L10n.Notifications.photoQuestionMetAt(name: name, place: place, when: CatchUp.ago(met, now: now))
        case let (nil, met?): return L10n.Notifications.photoQuestionMet(name: name, when: CatchUp.ago(met, now: now))
        case let (place?, nil): return L10n.Notifications.photoQuestionAt(name: name, place: place)
        default: return L10n.Notifications.photoQuestionNamed(name: name)
        }
    }

    public static func explainer(_ context: Context) -> String {
        context.name.isEmpty ? L10n.Notifications.photoQuestionExplainerAnon : L10n.Notifications.photoQuestionExplainer(name: context.name)
    }

    public static func photoLabel(_ context: Context) -> String {
        context.name.isEmpty ? L10n.Notifications.photoQuestionPhotoAltAnon : L10n.Notifications.photoQuestionPhotoAlt(name: context.name)
    }
}

extension LiveSession {
    /// The routine photo questions the server offered this account (no context; see PhotoQuestions).
    public func photoQuestions() async throws -> [PhotoQuestions.Offered] {
        PhotoQuestions.Offered.list(try await call("photo_questions"))
    }

    public func answerPhotoQuestion(person: String, check: String, answer: PhotoQuestions.Answer) async throws {
        _ = try await call("profile_photo_confirm", [
            "person": .string(person), "check_id": .string(check), "answer": .string(answer.rawValue),
        ])
    }
}

#if canImport(UserNotifications)
import UserNotifications

extension PhotoQuestions {
    /// Yes / No / Not sure without opening the app; a tap opens the sheet.
    public static var category: UNNotificationCategory {
        UNNotificationCategory(identifier: categoryId, actions: Answer.allCases.map {
            UNNotificationAction(identifier: $0.actionId, title: $0.title, options: [.authenticationRequired])
        }, intentIdentifiers: [], options: [])
    }

    /// The local notification: the words from this device, the photo attached when given.
    public static func request(_ offered: Offered, context: Context, at date: Date, photo: URL?, calendar: Calendar = .current) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = L10n.Notifications.photoQuestionTitle
        content.body = question(context, now: date)
        content.sound = .default
        content.categoryIdentifier = categoryId
        content.threadIdentifier = notificationId
        content.userInfo = [personKey: offered.person, checkKey: offered.check]
        if let photo, let attachment = try? UNNotificationAttachment(identifier: "photo", url: photo, options: nil) {
            content.attachments = [attachment]
        }
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return UNNotificationRequest(identifier: notificationId, content: content,
                                     trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
    }
}
#endif
