// Home's words (docs/specs/home.md): the logic names reasons, this turns them into sentences.
//
// Web counterpart: frontend/src/lib/home/texts.ts
import Foundation

public enum HomeTexts {
    public static func firstName(_ person: Person) -> String {
        DisplayName.privateName(person).split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
    }

    static func daysAgo(_ date: Date, _ now: Date) -> Int {
        let calendar = Calendar.current
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
    }

    /// "2 hours ago", "yesterday", "5 weeks ago".
    public static func ago(_ date: Date, now: Date) -> String {
        let shown = daysAgo(date, now) == 1 ? now.addingTimeInterval(-86_400) : date
        return L10nFormat.relative(shown, to: now, short: false)
    }

    public static func greeting(_ value: HomePlan.Greeting, name: String, city: String, event: String) -> (kicker: String, title: String) {
        let me = name.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
        let day = value.weekday.map { OpeningWeek.dayName($0) } ?? ""
        switch value.kind {
        case .goodMorning: return (L10n.Home.goodMorning, me)
        case .goodToSeeYou: return (L10n.Home.goodToSeeYou, me)
        case .partOfDay: return (value.slot == "evening" ? L10n.Home.eveningIn(day: day) : L10n.Home.afternoonIn(day: day), city)
        case .day: return (L10n.Home.dayIn(day: day), city)
        case .atEvent: return (L10n.Home.youreAt, event)
        case .metYesterday: return (L10n.Home.yesterdayAt(event: event), L10n.Home.youMet(count: value.count ?? 0))
        }
    }

    /// `start`: when the first card's event begins.
    public static func section(_ section: HomePlan.Section, firstDay: Bool, start: Date?, now: Date) -> (icon: LucideIcon, title: String) {
        func by(_ today: String, _ tonight: String, _ tomorrow: String) -> String? {
            switch section.when {
            case .today: today
            case .tonight: tonight
            case .tomorrow: tomorrow
            default: nil
            }
        }
        switch section.kind {
        case .going:
            let at = start ?? now
            let day = L10nFormat.date(at, template: -daysAgo(at, now) < 7 ? "EEEE" : "dMMMM")
            return (.calendar, by(L10n.Home.goingToday, L10n.Home.goingTonight, L10n.Home.goingTomorrow) ?? L10n.Home.goingOn(day: day))
        case .onNow: return (.mapPin, L10n.Home.onNow)
        case .alsoGoing:
            return (.users, by(L10n.Home.alsoGoingToday, L10n.Home.alsoGoingTonight, L10n.Home.alsoGoingTomorrow) ?? L10n.Home.alsoGoing)
        case .hereNow: return (.users, L10n.Home.hereNow)
        case .myCode: return (.qrCode, firstDay ? L10n.Home.startHere : L10n.Home.metSomeone)
        case .afterThis: return (.clock, L10n.Home.afterThis)
        case .chats: return (.messageCircle, L10n.Home.recentChats)
        case .inTown:
            return (.planeLanding, section.when == .today ? L10n.Home.inTownToday : section.when == .yesterday ? L10n.Home.inTownYesterday : L10n.Home.inTown)
        case .catchUp: return (.phone, L10n.Home.catchUp)
        case .week: return (.calendar, L10n.Home.thisWeek)
        case .tomorrow: return (.calendar, L10n.Home.tomorrow)
        case .friends: return (.users, L10n.Home.fromFriends)
        case .closeFriends: return (.users, L10n.Home.fromCloseFriends)
        case .sayMore: return (.hand, L10n.Home.sayMore)
        case .stayInTouch: return (.sparkles, L10n.Home.stayInTouch)
        case .seeAgain: return (.calendar, L10n.Home.seeAgain)
        case .bringPeople: return (.bookUser, L10n.Home.bringPeople)
        }
    }

    /// The line under someone's name, by why they are here.
    public static func person(_ person: Person, kind: HomePlan.Kind, card: HomePlan.Card, event: EventItem?, chat: Conversation?,
                              city: String, now: Date) -> String {
        func met() -> String? {
            guard let place = person.meetingPlace?.name, !place.isEmpty else { return nil }
            return L10n.Home.metAt(place: event?.title ?? place)
        }
        func likes() -> String? {
            let keys = Interests.keys(of: person, met: person.connected).prefix(2)
            return keys.isEmpty ? nil : L10n.Home.likes(interests: L10nFormat.list(keys.map(Interests.label)))
        }
        if card.birthday == true { return L10n.Home.birthdayToday }
        switch kind {
        case .alsoGoing:
            guard let event else { return "" }
            guard let start = HomeInput.start(event), start > now else { return event.title }
            return "\(event.title), \(L10nFormat.time(start))"
        case .hereNow: return event.map { L10n.Home.hereNowNote(event: $0.title) } ?? ""
        case .inTown:
            guard let home = PeopleOrder.home(of: person) else { return "" }
            return home == city ? L10n.Home.backIn(city: home) : L10n.Home.fromCity(city: home)
        case .sayMore: return met() ?? likes() ?? ""
        case .stayInTouch: return likes() ?? met() ?? ""
        default:
            if card.chatButton == .reply { return L10n.Home.waitingForYou }
            if let last = chat.flatMap(HomeInput.lastMessageAt) { return L10n.Home.lastTalked(when: ago(last, now: now)) }
            return met() ?? likes() ?? ""
        }
    }

    /// Who wrote and when; never what.
    public static func chat(_ chat: Conversation, me: String, now: Date) -> String {
        let at = HomeInput.lastMessageAt(chat) ?? now
        let author = HomeInput.wroteLast(chat)
        let mine = author == "me" || author == me
        let days = daysAgo(at, now)
        if days < 2 { return mine ? L10n.Home.youWrote(when: ago(at, now: now)) : L10n.Home.wrote(when: ago(at, now: now)) }
        let day = L10nFormat.date(at, template: days < 7 ? "EEEE" : "dMMM")
        return mine ? L10n.Home.youWroteOn(day: day) : L10n.Home.wroteOn(day: day)
    }

    public static func day(_ event: EventItem) -> String {
        HomeInput.start(event).map { L10nFormat.date($0, template: "dMMM") } ?? ""
    }

    public static func event(_ event: EventItem, day showsDay: Bool) -> String {
        [showsDay ? day(event) : "", HomeInput.start(event).map(L10nFormat.time) ?? "", event.venue]
            .filter { !$0.isEmpty }.joined(separator: " · ")
    }

    public static func space(_ space: SpaceItem, now: Date) -> String {
        guard let hours = HomeInput.opensNow(space, now: now) else { return SpaceType.label(space.category) }
        let end = Calendar.current.startOfDay(for: now).addingTimeInterval(Double(hours.end) * 60)
        return L10n.Home.openUntil(time: L10nFormat.time(end))
    }

    public static func tile(_ type: PictureType) -> String {
        switch type {
        case .games: L10n.Home.tileGames
        case .crafts: L10n.Home.tileCrafts
        case .outdoors: L10n.Home.tileOutdoors
        case .music: L10n.Home.tileMusic
        case .food: L10n.Home.tileFood
        case .tech: L10n.Home.tileTech
        case .learning: L10n.Home.tileLearning
        case .community: L10n.Home.tileCommunity
        }
    }

    /// What was chosen, as words: the finer topics, or the picture's name.
    public static func names(_ picks: [HomePick]) -> [String] {
        picks.flatMap { pick -> [String] in
            if let topics = pick.topics, !topics.isEmpty { return topics.map(Interests.label) }
            return pick.tile.map { [tile($0)] } ?? []
        }
    }
}
