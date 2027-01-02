// Catch-up nudges (docs/specs/catch-up-nudges.md): at most two local notifications a week, one
// person each, on an evening, so people you met stay in touch. Everything is computed on this
// device from the local chats, people and contacts; the server learns nothing about who talks to
// whom. Pure logic; the app books the result as local notifications (CatchUpScheduler.swift).
//
//   Slot 1 (Tuesday evening): a SocialHub contact, by priority
//     a) a 1:1 chat where they wrote last and you never replied (after 3 days),
//     b) someone you met in person whose chat has been quiet for 2+ weeks,
//     c) any other contact quiet for 2+ weeks.
//   Slot 2 (Saturday evening): an imported contact (not on SocialHub) not nudged for 60 days.
//
// Forgotten replies come first, then Home's order: close friends, people met, others, the longest
// quiet first; every device computes the same pick. Any new message with a
// person changes the chat's data, so the next plan drops them and the next candidate takes the
// slot ("cancel and re-pick"). One device books (a lease in the synced state); the choices
// (nudged, "we're in touch", "don't suggest") sync through the encrypted `preferences` record.
//
// Web counterpart: frontend/src/lib/catch-up.ts (tests: frontend/tests/unit/catch-up.spec.ts)
import Foundation

public enum CatchUp {
    /// The account's synced private setting (core `preferences` / `preference_set`).
    public static let preferenceKey = "catch_up"
    public static let maxPerWeek = 2
    public static let unansweredAfterDays = 3
    public static let quietAfterDays = 14
    /// "We're in touch": no suggestion for this person for about a month.
    public static let inTouchDays = 30
    /// "Not now": the same person is not suggested again for two weeks.
    public static let notNowDays = 14
    /// A nudged SocialHub contact is not picked again for four weeks.
    public static let contactCooldownDays = 28
    /// An imported contact is not picked again for two months.
    public static let importedCooldownDays = 60
    /// Another device may take over booking when the booker was not seen for a week.
    public static let leaseDays = 7
    static let maxMarks = 500

    public enum Slot: String, Codable, Sendable, CaseIterable { case contact, imported }
    public enum Level: Int, Codable, Sendable { case unanswered = 0, metQuiet, quiet }

    /// Local evening times (never at night): Tuesday 18:30 and Saturday 17:30.
    public static func slotTime(_ slot: Slot) -> (weekday: Int, hour: Int, minute: Int) {
        switch slot {
        case .contact: (3, 18, 30)
        case .imported: (7, 17, 30)
        }
    }

    // MARK: Synced state

    public struct Mark: Codable, Equatable, Sendable {
        public var nudgedAt: Date?
        public var skipUntil: Date?
        public var never: Bool?
        /// When this mark was last written (the newer mark wins in a merge).
        public var markedAt: Date
        public init(nudgedAt: Date? = nil, skipUntil: Date? = nil, never: Bool? = nil, markedAt: Date) {
            self.nudgedAt = nudgedAt; self.skipUntil = skipUntil; self.never = never; self.markedAt = markedAt
        }
    }

    public struct State: Codable, Equatable, Sendable {
        public var enabled: Bool
        public var enabledAt: Date
        /// The device that books the notifications and when it was last seen.
        public var booker: String?
        public var bookerSeen: Date?
        /// By key: a person id, or `contactKey(id)` for an imported contact.
        public var marks: [String: Mark]

        public init(enabled: Bool = true, enabledAt: Date = .distantPast, booker: String? = nil, bookerSeen: Date? = nil, marks: [String: Mark] = [:]) {
            self.enabled = enabled; self.enabledAt = enabledAt; self.booker = booker; self.bookerSeen = bookerSeen; self.marks = marks
        }

        public mutating func setEnabled(_ on: Bool, now: Date) { enabled = on; enabledAt = now }

        private mutating func update(_ key: String, now: Date, _ change: (inout Mark) -> Void) {
            var mark = marks[key] ?? Mark(markedAt: now)
            change(&mark)
            mark.markedAt = now
            marks[key] = mark
        }

        /// A nudge for this person was shown (or replaced by a birthday reminder).
        public mutating func noteNudged(_ key: String, at date: Date, now: Date) {
            update(key, now: now) { $0.nudgedAt = max($0.nudgedAt ?? .distantPast, date) }
        }
        public mutating func inTouch(_ key: String, now: Date) {
            update(key, now: now) { $0.skipUntil = now.addingTimeInterval(Double(inTouchDays) * 86_400); $0.nudgedAt = now }
        }
        public mutating func notNow(_ key: String, now: Date) {
            update(key, now: now) { $0.skipUntil = now.addingTimeInterval(Double(notNowDays) * 86_400); $0.nudgedAt = now }
        }
        public mutating func setNever(_ key: String, _ never: Bool, now: Date) {
            update(key, now: now) { $0.never = never ? true : nil }
        }
        public func isNever(_ key: String) -> Bool { marks[key]?.never == true }

        /// Marks that no longer matter are dropped, so the record stays small.
        public func pruned(now: Date) -> State {
            var copy = self
            let old = now.addingTimeInterval(-120 * 86_400)
            copy.marks = marks.filter { _, mark in
                mark.never == true || (mark.skipUntil ?? .distantPast) > now || (mark.nudgedAt ?? .distantPast) > old
            }
            if copy.marks.count > maxMarks {
                let keep = copy.marks.sorted { ($0.value.markedAt, $0.key) > ($1.value.markedAt, $1.key) }.prefix(maxMarks)
                copy.marks = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
            }
            return copy
        }

        /// What two devices wrote, merged: newest mark per person (nudge times keep the later
        /// one), newest setting, newest booker lease (the smaller device id on a tie).
        public static func merged(_ a: State, _ b: State) -> State {
            var out = a.enabledAt >= b.enabledAt ? a : b
            out.enabled = (a.enabledAt >= b.enabledAt ? a : b).enabled
            out.enabledAt = max(a.enabledAt, b.enabledAt)
            let aSeen = a.bookerSeen ?? .distantPast, bSeen = b.bookerSeen ?? .distantPast
            let first: State = aSeen != bSeen ? (aSeen > bSeen ? a : b) : ((a.booker ?? "~") <= (b.booker ?? "~") ? a : b)
            out.booker = first.booker; out.bookerSeen = first.bookerSeen
            var marks: [String: Mark] = [:]
            for key in Set(a.marks.keys).union(b.marks.keys) {
                switch (a.marks[key], b.marks[key]) {
                case let (x?, y?):
                    var winner = x.markedAt >= y.markedAt ? x : y
                    winner.nudgedAt = [x.nudgedAt, y.nudgedAt].compactMap { $0 }.max()
                    marks[key] = winner
                case let (x?, nil): marks[key] = x
                case let (nil, y?): marks[key] = y
                default: break
                }
            }
            out.marks = marks
            return out
        }

        // The synced JSON: dates as whole seconds since 1970.
        public func json() -> JSONValue {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .secondsSince1970
            guard let data = try? encoder.encode(self), let value = try? JSONDecoder().decode(JSONValue.self, from: data) else { return .null }
            return value
        }

        public static func from(_ preferences: JSONValue?) -> State? {
            guard let value = preferences?[preferenceKey], value != .null,
                  let data = try? JSONEncoder().encode(value) else { return nil }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .secondsSince1970
            return try? decoder.decode(State.self, from: data)
        }
    }

    public static func contactKey(_ contactId: String) -> String { "contact:\(contactId)" }

    // MARK: Device lease (only one device books)

    /// Whether this device books the nudges, and the state with its lease. The lease is refreshed
    /// at most once a day, so the settings record is not rewritten on every run.
    public static func claim(_ state: State, device: String, now: Date) -> (isBooker: Bool, state: State, changed: Bool) {
        var next = state
        let seen = state.bookerSeen ?? .distantPast
        let expired = now.timeIntervalSince(seen) > Double(leaseDays) * 86_400
        if state.booker == nil || expired {
            next.booker = device; next.bookerSeen = now
            return (true, next, true)
        }
        if state.booker == device {
            if now.timeIntervalSince(seen) > 86_400 { next.bookerSeen = now; return (true, next, true) }
            return (true, state, false)
        }
        return (false, state, false)
    }

    // MARK: Candidates

    public struct Candidate: Equatable, Sendable {
        public var slot: Slot
        public var level: Level?
        /// The state key (person id, or `contactKey`).
        public var key: String
        public var name: String
        public var personId: String?
        public var chatId: String?
        public var contactId: String?
        public var place: String?
        public var metAt: Date?
        /// Since when they wait for a reply (level a), or the last activity (levels b and c).
        public var since: Date?
    }

    /// A day on which this person already gets another reminder (a birthday): the nudge for the
    /// same person that day is dropped and the next candidate takes the slot.
    public struct Occasion: Equatable, Sendable {
        public var key: String
        public var day: Date
        public init(key: String, day: Date) { self.key = key; self.day = day }
    }

    public struct Input {
        public var conversations: [Conversation]
        public var people: [Person]
        public var contacts: [SavedContact]
        public var state: State
        public var now: Date
        public var calendar: Calendar
        public var meId: String
        public var occasions: [Occasion]
        public init(conversations: [Conversation], people: [Person], contacts: [SavedContact], state: State, now: Date,
                    calendar: Calendar = .current, meId: String = "me", occasions: [Occasion] = []) {
            self.conversations = conversations; self.people = people; self.contacts = contacts; self.state = state
            self.now = now; self.calendar = calendar; self.meId = meId; self.occasions = occasions
        }
    }

    /// FNV-1a: the same on every device and run (Swift's own hash is seeded per launch).
    static func spread(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in text.utf8 { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return hash
    }

    static func weekKey(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return "\(parts.yearForWeekOfYear ?? 0)-\(parts.weekOfYear ?? 0)"
    }

    static func allowed(_ key: String, state: State, now: Date, cooldownDays: Int) -> Bool {
        guard let mark = state.marks[key] else { return true }
        if mark.never == true { return false }
        if let skip = mark.skipUntil, skip > now { return false }
        if let nudged = mark.nudgedAt, now.timeIntervalSince(nudged) < Double(cooldownDays) * 86_400 { return false }
        return true
    }

    static func activity(_ chat: Conversation) -> Date? {
        chat.messages.last(where: { $0.system == nil && $0.sentAt != nil })?.sentAt
    }

    /// Eligible SocialHub contacts for slot 1, best first.
    public static func contactCandidates(_ input: Input, at slotDate: Date) -> [Candidate] {
        let byId = Dictionary(input.people.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var best: [String: Candidate] = [:]
        for chat in input.conversations {
            guard chat.group == nil, chat.request == nil, chat.personIds.count == 1, chat.archived != true,
                  !ChatActions.isMuted(chat, now: input.now),
                  let personId = chat.personIds.first, personId != input.meId,
                  let person = byId[personId], person.dummy != true,
                  allowed(personId, state: input.state, now: input.now, cooldownDays: contactCooldownDays),
                  !input.occasions.contains(where: { $0.key == personId && input.calendar.isDate($0.day, inSameDayAs: slotDate) })
            else { continue }
            var level: Level?
            var since: Date?
            if ReplyReminders.isUnanswered(chat), let iso = ReplyReminders.waitingSince(chat), let date = ChatActions.date(iso) {
                since = date
                if input.now.timeIntervalSince(date) >= Double(unansweredAfterDays) * 86_400 { level = .unanswered }
            }
            if level == nil {
                let last = activity(chat) ?? since
                if let last, input.now.timeIntervalSince(last) >= Double(quietAfterDays) * 86_400 {
                    level = person.connected ? .metQuiet : .quiet
                    since = last
                }
            }
            guard let level else { continue }
            let met = person.meetingPlace?.date.flatMap { MeetingDate.parse($0) }
            let candidate = Candidate(slot: .contact, level: level, key: personId, name: displayName(person), personId: personId, chatId: chat.id,
                                      contactId: nil, place: person.connected ? ChatMet.place(chat, people: input.people, contacts: input.contacts) : nil,
                                      metAt: person.connected ? met : nil, since: since)
            if let old = best[personId], let oldLevel = old.level, oldLevel.rawValue <= level.rawValue { continue }
            best[personId] = candidate
        }
        // Home's order (crates/socialhub-home/src/catch_up.rs; Marco, 1 Jan 2027): a forgotten reply, then
        // close friends, people met in person, other contacts; the longest quiet first.
        func order(_ c: Candidate) -> (Int, Int, Date, String) {
            let person = byId[c.key]
            return (c.level == .unanswered ? 0 : 1, person?.isCloseFriend == true ? 0 : person?.connected == true ? 1 : 2, c.since ?? .distantPast, c.key)
        }
        return best.values.sorted { order($0) < order($1) }
    }

    /// Eligible imported contacts for slot 2: never nudged first, then the longest ago.
    public static func importedCandidates(_ input: Input, at slotDate: Date) -> [Candidate] {
        let week = weekKey(slotDate, calendar: input.calendar)
        return input.contacts.compactMap { contact -> Candidate? in
            let key = contactKey(contact.id)
            guard ContactBook.wasImported(contact) || contact.notMet == true,
                  !(contact.accounts ?? []).contains(where: { $0.kind == "socialhub-profile" || $0.kind == "socialhub-peer" }),
                  ContactInvite.messageTarget(contact) != nil,
                  allowed(key, state: input.state, now: input.now, cooldownDays: importedCooldownDays),
                  !input.occasions.contains(where: { $0.key == key && input.calendar.isDate($0.day, inSameDayAs: slotDate) })
            else { return nil }
            return Candidate(slot: .imported, level: nil, key: key, name: ProfileInfo.firstName(ContactBook.displayName(contact)),
                             personId: nil, chatId: nil, contactId: contact.id, place: nil, metAt: nil, since: nil)
        }
        .sorted {
            let a = (input.state.marks[$0.key]?.nudgedAt ?? .distantPast, spread("\(week)|\($0.key)"))
            let b = (input.state.marks[$1.key]?.nudgedAt ?? .distantPast, spread("\(week)|\($1.key)"))
            return a < b
        }
    }

    static func displayName(_ person: Person) -> String {
        let name = (person.privateName?.isEmpty == false ? person.privateName : nil) ?? person.name
        return ProfileInfo.firstName(name)
    }

    // MARK: Plan

    public struct Planned: Codable, Equatable, Sendable {
        public var id: String
        public var slot: Slot
        public var date: Date
        public var key: String
        public var title: String
        public var body: String
        public var chatId: String?
        public var personId: String?
        public var contactId: String?
    }

    public static func id(_ slot: Slot) -> String { "catchup.\(slot.rawValue)" }

    /// The next time a slot fires after `now` (strictly later than a minute from now).
    public static func nextSlotDate(_ slot: Slot, after now: Date, calendar: Calendar) -> Date? {
        let time = slotTime(slot)
        var parts = DateComponents()
        parts.weekday = time.weekday; parts.hour = time.hour; parts.minute = time.minute
        return calendar.nextDate(after: now.addingTimeInterval(60), matching: parts, matchingPolicy: .nextTime)
    }

    /// How many nudges were shown in the calendar week of `date`.
    public static func nudges(inWeekOf date: Date, state: State, calendar: Calendar) -> Int {
        state.marks.values.filter { mark in
            guard let nudged = mark.nudgedAt else { return false }
            return calendar.isDate(nudged, equalTo: date, toGranularity: .weekOfYear)
        }.count
    }

    private static func planned(_ pick: Candidate, date: Date) -> Planned {
        let words = copy(pick, now: date)
        return Planned(id: id(pick.slot), slot: pick.slot, date: date, key: pick.key, title: words.title, body: words.body,
                       chatId: pick.chatId, personId: pick.personId, contactId: pick.contactId)
    }

    /// The ranked candidates of the next slot of each kind (`Slot.allCases` order), if the setting
    /// is on and the week still has room.
    private static func ranked(_ input: Input) -> [(slot: Slot, date: Date, candidates: [Candidate])] {
        guard input.state.enabled else { return [] }
        var out: [(slot: Slot, date: Date, candidates: [Candidate])] = []
        var week: [String: Int] = [:]
        for slot in Slot.allCases {
            guard let date = nextSlotDate(slot, after: input.now, calendar: input.calendar) else { continue }
            let weekId = weekKey(date, calendar: input.calendar)
            let shown = nudges(inWeekOf: date, state: input.state, calendar: input.calendar) + (week[weekId] ?? 0)
            guard shown < maxPerWeek else { continue }
            let candidates = slot == .contact ? contactCandidates(input, at: date) : importedCandidates(input, at: date)
            guard !candidates.isEmpty else { continue }
            week[weekId, default: 0] += 1
            out.append((slot, date, candidates))
        }
        return out
    }

    /// The notifications to book: the next Tuesday and Saturday slots, each with its pick, at most
    /// two per week; a slot without candidate stays empty.
    public static func plan(_ input: Input) -> [Planned] {
        ranked(input).compactMap { entry in entry.candidates.first.map { planned($0, date: entry.date) } }
    }

    /// The next few alternates per slot, kept for the notification extension: when a message
    /// cancels the booked person while the app is closed, the next one takes the slot.
    public static func spares(_ input: Input, perSlot: Int = 4) -> [Planned] {
        ranked(input).flatMap { entry in entry.candidates.dropFirst().prefix(perSlot).map { planned($0, date: entry.date) } }
    }

    /// What is booked on this device and the alternates, shared with the notification extension
    /// (a file in the app group).
    public struct Queue: Codable, Equatable, Sendable {
        public var booked: [Planned]
        public var spare: [Planned]
        public init(booked: [Planned] = [], spare: [Planned] = []) { self.booked = booked; self.spare = spare }

        /// A message in this chat arrived or was sent (on any device, seen as a push): its booked
        /// nudge is cancelled and the next alternate for that slot takes over. Returns the ids to
        /// cancel and the plans to book (an added id replaces the booked one).
        public mutating func chatTouched(_ chatId: String) -> (cancel: [String], add: [Planned]) {
            let same: (Planned) -> Bool = { $0.chatId?.lowercased() == chatId.lowercased() }
            spare.removeAll(where: same)
            var cancel: [String] = [], add: [Planned] = []
            for hit in booked.filter(same) {
                booked.removeAll { $0.id == hit.id }
                if let index = spare.firstIndex(where: { $0.slot == hit.slot && $0.date == hit.date }) {
                    let next = spare.remove(at: index)
                    booked.append(next)
                    add.append(next)
                } else {
                    cancel.append(hit.id)
                }
            }
            return (cancel, add)
        }
    }

    /// What to change at the notification centre: ids to remove and the plans to add (an id that
    /// is added again replaces the booked one).
    public static func reconcile(booked: [Planned], plan: [Planned]) -> (cancel: [String], add: [Planned]) {
        let planned = Set(plan.map(\.id))
        let cancel = booked.map(\.id).filter { !planned.contains($0) }
        let add = plan.filter { new in booked.first(where: { $0.id == new.id }) != new }
        return (cancel, add)
    }

    /// Booked nudges whose time has passed: they were shown, so they count as nudged.
    public static func delivered(_ booked: [Planned], now: Date) -> [Planned] {
        booked.filter { now.timeIntervalSince($0.date) > 120 }
    }

    // MARK: Words

    public static func ago(_ date: Date, now: Date) -> String {
        let days = max(0, Int(now.timeIntervalSince(date) / 86_400))
        switch days {
        case 0: return L10n.Notifications.agoToday
        case 1: return L10n.Notifications.agoYesterday
        case 2..<7: return L10n.Notifications.agoDays(count: days)
        case 7..<14: return L10n.Notifications.agoLastWeek
        case 14..<30: return L10n.Notifications.agoWeeks(count: days / 7)
        case 30..<60: return L10n.Notifications.agoLastMonth
        case 60..<365: return L10n.Notifications.agoMonths(count: days / 30)
        default: return L10n.Notifications.agoOverYear
        }
    }

    public static func span(_ date: Date, now: Date) -> String {
        let days = max(0, Int(now.timeIntervalSince(date) / 86_400))
        switch days {
        case ..<14: return L10n.Notifications.spanDays(count: max(days, 1))
        case 14..<30: return L10n.Notifications.spanWeeks(count: days / 7)
        case 30..<60: return L10n.Notifications.spanMonth
        case 60..<365: return L10n.Notifications.spanMonths(count: days / 30)
        default: return L10n.Notifications.spanOverYear
        }
    }

    public static func copy(_ pick: Candidate, now: Date) -> (title: String, body: String) {
        let name = pick.name
        let title = name.isEmpty ? L10n.Notifications.catchUpNotifTitleAnon : L10n.Notifications.catchUpNotifTitle(name: name)
        let quiet = pick.since.map { span($0, now: now) } ?? span(now.addingTimeInterval(-Double(quietAfterDays) * 86_400), now: now)
        switch (pick.slot, pick.level) {
        case (.imported, _):
            return (title, L10n.Notifications.catchUpImported(name: name))
        case (_, .unanswered?):
            let when = pick.since.map { ago($0, now: now) } ?? L10n.Notifications.agoLastWeek
            return (title, name.isEmpty ? L10n.Notifications.catchUpReplyAnon(when: when) : L10n.Notifications.catchUpReply(name: name, when: when))
        case (_, .metQuiet?):
            if let met = pick.metAt {
                let when = ago(met, now: now)
                if let place = pick.place { return (title, L10n.Notifications.catchUpMetAt(name: name, place: place, when: when)) }
                return (title, L10n.Notifications.catchUpMet(name: name, when: when))
            }
            if let place = pick.place { return (title, L10n.Notifications.catchUpMetQuietAt(name: name, place: place, span: quiet)) }
            return (title, L10n.Notifications.catchUpMetQuiet(name: name, span: quiet))
        default:
            return (title, L10n.Notifications.catchUpQuiet(name: name, span: quiet))
        }
    }

    // MARK: Notification actions

    public static let categoryId = "catchup"
    public enum Action: String, Sendable {
        case message = "catchup.message", inTouch = "catchup.touch", notNow = "catchup.later"
        public var title: String {
            switch self {
            case .message: L10n.Notifications.catchUpActionMessage
            case .inTouch: L10n.Notifications.catchUpActionInTouch
            case .notNow: L10n.Notifications.catchUpActionNotNow
            }
        }
    }

    /// The state after a tap on an action (the notification's own tap counts as "Message").
    public static func apply(_ action: Action, key: String, to state: State, now: Date) -> State {
        var next = state
        switch action {
        case .message: next.noteNudged(key, at: now, now: now)
        case .inTouch: next.inTouch(key, now: now)
        case .notNow: next.notNow(key, now: now)
        }
        return next
    }
}
