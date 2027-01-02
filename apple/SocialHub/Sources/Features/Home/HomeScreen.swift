// Home (docs/specs/home.md): who and what matters in this part of the day, picked on this device from what
// it already holds. It ends after "What would you like more of?"; there is no endless feed.
//
// Web counterpart: frontend/src/lib/pages/HomePage.tsx
import SwiftUI
import SocialHubKit

struct HomeScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.shellMetrics) private var metrics
    @Environment(\.reducedMotion) private var reduced

    private var look: HomeLook { HomeLook(width: metrics.contentWidth) }
    private var query: String { (model.searches[.home] ?? "").trimmingCharacters(in: .whitespaces) }
    private var open: HomeOpen { HomeOpen(model: model, pane: metrics.wide || metrics.split, reduced: reduced) }

    var body: some View {
        TimelineView(.everyMinute) { _ in page(Date()) }
            .task { await model.keepHome() }
            .task(id: "\(model.guest.active):\(model.directoryNear ?? "")") { await model.loadHome() } // i18n-ignore: key
    }

    private func page(_ now: Date) -> some View {
        let visitor = model.isVisitor
        return ScrollViewReader { reader in
            SectionScroll(identifier: "home-page", topGap: 0, collectionMaxWidth: .infinity, fullWidthHeader: header(visitor: visitor, reader), gutter: look.gutter) {
                VStack(alignment: .leading, spacing: 32) {
                    if !query.isEmpty {
                        HomeResults(query: query, open: open).padding(.top, metrics.topInset + 12)
                    } else if visitor {
                        HomeStart(open: open)
                    } else if let plan = model.home.plan {
                        HomeGrid(columns: look.columns, rowGap: look.columns == 3 ? 32 : 28) {
                            ForEach(plan.sections) { HomePart(part: $0, firstDay: plan.greeting.kind == .goodToSeeYou, open: open) }
                        }
                        HomeMore(more: plan.more)
                    } else if model.home.failed {
                        HomeMore(more: .init())
                    }
                }
                .padding(.bottom, 24)
            }
            .onScrollPhaseChange { _, phase in model.home.stir(phase != .idle) }
        }
        .environment(\.homeLook, look)
        .environment(\.homeNow, now)
    }

    /// Reaches up behind the top bar.
    private func header(visitor: Bool, _ reader: ScrollViewProxy) -> AnyView? {
        guard query.isEmpty else { return nil }
        if visitor && model.home.picks.isEmpty {
            return AnyView(VStack(spacing: 12) {
                GuestIntro { model.guest.signupOpen = true }
                HomePicker(near: model.home.visitor).id("home-picker") // i18n-ignore: id
                    .padding(.horizontal, look.columns == 3 ? 80 : look.wide ? 24 : 8)
                    .padding(.bottom, 28)
            })
        }
        if visitor { return AnyView(HomeGreeting(kicker: L10n.Home.forYouIn, title: model.homeCity)) }
        guard let greeting = model.home.plan?.greeting else { return AnyView(HomeGreeting(kicker: "", title: "")) }
        let words = HomeTexts.greeting(greeting, name: model.ownPerson.name, city: model.homeCity,
                                       event: greeting.event.flatMap(model.event)?.title ?? "")
        return AnyView(HomeGreeting(kicker: words.kicker, title: words.title))
    }
}

struct HomeGreeting: View {
    @Environment(\.theme) private var theme
    @Environment(\.homeLook) private var look
    @Environment(\.shellMetrics) private var metrics
    let kicker: String
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(kicker).font(.lexend(16)).foregroundStyle(theme.isDark ? HomeLook.onBrownSoft : theme.muted)
            Text(title).font(.lexend(34, .bold)).foregroundStyle(theme.ink).lineLimit(3)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("home-greeting")
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .padding(.top, metrics.topInset + 8).padding(.bottom, 24).padding(.horizontal, look.gutter)
        .background {
            LinearGradient(stops: theme.isDark
                ? [.init(color: HomeLook.deep[0], location: 0), .init(color: HomeLook.deep[1], location: 0.55), .init(color: theme.page, location: 1)]
                : [.init(color: theme.accentSoft, location: 0), .init(color: theme.accentSoft.mix(with: theme.page, by: 0.45), location: 0.55), .init(color: theme.page, location: 1)],
                startPoint: .top, endPoint: .bottom)
        }
    }
}

/// One part of the plan with its cards. What is gone meanwhile is left out.
private struct HomePart: View {
    @Environment(AppModel.self) private var model
    @Environment(\.homeLook) private var look
    @Environment(\.homeNow) private var now
    let part: HomePlan.Section
    let firstDay: Bool
    let open: HomeOpen

    private var span: Int { look.wide ? part.cards.count : 1 }

    var body: some View {
        switch part.kind {
        case .going, .afterThis:
            if let card = part.cards.first, let event = model.event(card.id) {
                section(start: HomeInput.start(event)) { HomeEventCard(event: event, people: card.people ?? [], card: card, open: open) }
            }
        case .week, .tomorrow, .seeAgain: events
        case .onNow:
            if let event = part.cards.first.flatMap({ model.event($0.id) }) {
                section {
                    HomeActionCard(title: L10n.Home.onNowTitle(event: event.title), note: L10n.Home.onNowNote, button: (.check, L10n.Home.imHere),
                                   identifier: "home-check-in", action: { Task { await model.checkIn(event: event) } }) { HomeActionIcon(icon: .mapPin) }
                }
            }
        case .myCode:
            section {
                HomeActionCard(title: L10n.Home.codeTitle, note: L10n.Home.codeNote, button: (.qrCode, L10n.Home.showCode), identifier: "home-code",
                               action: { model.guest.require(.share) { model.push(.shareProfile) } }) { HomeActionIcon(icon: .qrCode) }
            }
        case .bringPeople: section { HomeBringPeople() }
        case .chats:
            let chats = part.cards.compactMap { model.conversation($0.id) }
            if !chats.isEmpty { section { HomeChatsCard(chats: chats) } }
        case .friends, .closeFriends:
            if let card = part.cards.first, let post = model.postById(card.id), let author = model.person(post.authorId) {
                section { HomePostCard(post: post, author: author, card: card, open: open) }
            }
        case .alsoGoing, .hereNow, .inTown, .catchUp, .sayMore, .stayInTouch: people
        }
    }

    private func section(span: Int = 1, rows: Bool = false, pair: Bool = false, start: Date? = nil, @ViewBuilder _ content: @escaping () -> some View) -> some View {
        let words = HomeTexts.section(part, firstDay: firstDay, start: start, now: now)
        return HomeSection(icon: words.icon, title: words.title, span: span, rows: rows, pair: pair, identifier: "home-part-\(part.kind.rawValue)", content: content)
    }

    @ViewBuilder private var events: some View {
        let shown = part.cards.compactMap { card in model.event(card.id).map { (card: card, event: $0) } }
        if !shown.isEmpty {
            section(span: look.wide ? shown.count : 1, rows: !look.wide) {
                ForEach(shown, id: \.card.key) { one in
                    if look.wide {
                        HomeEventCard(event: one.event, people: one.card.people ?? [], card: one.card, open: open)
                    } else {
                        HomeItemRow(pictures: model.gatheringPictures(one.event), title: one.event.title, line: HomeTexts.event(one.event, day: true),
                                    card: one.card, route: .event(one.event.id), open: open)
                    }
                }
            }
        }
    }

    /// One is a large card, two and more are small ones side by side on a phone.
    @ViewBuilder private var people: some View {
        let shown = part.cards.compactMap { card in model.person(card.id).map { (card: card, person: $0) } }.prefix(look.wide ? look.columns : 4)
        let small = !look.wide && shown.count > 1
        if !shown.isEmpty {
            section(span: look.wide ? shown.count : 1, pair: small) {
                ForEach(Array(shown), id: \.card.key) { one in
                    let line = HomeTexts.person(one.person, kind: part.kind, card: one.card, event: one.card.event.flatMap(model.event),
                                                chat: model.directChat(with: one.person.id), city: model.homeCity, now: now)
                    if small { HomePersonTile(person: one.person, line: line, card: one.card, open: open) }
                    else { HomePersonCard(person: one.person, line: line, card: one.card, open: open) }
                }
            }
        }
    }
}

struct HomeBringPeople: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        HomeActionCard(title: L10n.Home.bringPeople, note: L10n.Home.bringPeopleNote, button: (.bookUser, L10n.Home.chooseApp), identifier: "home-bring-people",
                       action: { model.select(.addContact) }) { HomePeopleArt() }
    }
}

/// "What would you like more of?": what comes next behind each row, in one line.
struct HomeMore: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.homeLook) private var look
    @Environment(\.homeNow) private var now
    let more: HomePlan.More
    var showsPeople = true

    var body: some View {
        let people = Array(more.people.compactMap(model.person).prefix(3))
        let events = Array(more.events.compactMap(model.event).prefix(3))
        let spaces = Array(more.spaces.compactMap(model.space).prefix(3))
        let posts = Array(more.posts.compactMap(model.postById).prefix(3))
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.Home.moreTitle).font(RefinedText.groupTitle).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
            HomeGrid(columns: look.wide ? 2 : 1, rowGap: 8) {
                if showsPeople {
                    HomeMoreRow(title: L10n.Home.morePeople, line: Self.people(people), identifier: "home-more-people", open: { model.openHomeSection(.people) }) {
                        ForEach(people) { one in HomeMorePicture { PersonPhotoFill(person: one) } }
                    }
                }
                HomeMoreRow(title: L10n.Home.moreEvents, line: events.first.map { L10n.Home.nextEvent(event: $0.title, day: HomeTexts.day($0)) } ?? "",
                            identifier: "home-more-events", open: { model.openHomeSection(.events) }) {
                    ForEach(events) { one in HomeMorePicture { GatheringPicture(pictures: model.gatheringPictures(one)) } }
                }
                HomeMoreRow(title: L10n.Home.moreSpaces, line: spacesLine(spaces), identifier: "home-more-spaces", open: { model.openHomeSection(.spaces) }) {
                    ForEach(spaces) { one in HomeMorePicture { GatheringPicture(pictures: model.gatheringPictures(one)) } }
                }
                HomeMoreRow(title: L10n.Home.morePosts, line: postsLine(posts), identifier: "home-more-posts", open: { model.openHomeSection(.posts) }) {
                    ForEach(posts) { one in
                        HomeMorePicture {
                            if HomePostPicture.has(one) { HomePostPicture(post: one) }
                            else { Image(PictureType.of(category: one.text, interests: nil).asset).resizable().scaledToFill() }
                        }
                    }
                }
            }
        }
    }

    private static func people(_ people: [Person]) -> String {
        if people.count > 2 { return L10n.Home.andOthers(name: HomeTexts.firstName(people[0]), other: HomeTexts.firstName(people[1])) }
        return people.isEmpty ? L10n.Home.peoplePublic : L10nFormat.list(people.map(HomeTexts.firstName))
    }

    private func spacesLine(_ spaces: [SpaceItem]) -> String {
        if let space = spaces.first(where: { HomeInput.opensNow($0, now: now) != nil }) { return L10n.Home.isOpen(space: space.title) }
        return spaces.first?.title ?? ""
    }

    private func postsLine(_ posts: [Post]) -> String {
        var seen = Set<String>()
        let authors = posts.filter { seen.insert($0.authorId).inserted }.compactMap { model.person($0.authorId) }.prefix(2)
        return authors.isEmpty ? L10n.Home.postsPublic : L10n.Home.fromNames(names: L10nFormat.list(authors.map(HomeTexts.firstName)))
    }
}

/// The search of Home: people, chats, events and spaces this device knows.
private struct HomeResults: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.homeLook) private var look
    @Environment(\.homeNow) private var now
    let query: String
    let open: HomeOpen

    var body: some View {
        let people = model.state.people.filter { $0.connected && SearchText.matches(query, $0.name, $0.privateName, $0.handle) }.prefix(6)
        let chats = model.state.conversations.filter { $0.group != nil && HomeInput.lastMessageAt($0) != nil && SearchText.matches(query, $0.title) }.prefix(3)
        let events = model.catalogEvents.filter { SearchText.matches(query, $0.title, $0.venue) }.prefix(6)
        let spaces = model.catalogSpaces.filter { SearchText.matches(query, $0.title, $0.city) }.prefix(6)
        if people.isEmpty && chats.isEmpty && events.isEmpty && spaces.isEmpty {
            Text(L10n.Home.noResults).font(.lexend(16)).foregroundStyle(theme.muted).frame(maxWidth: .infinity).padding(.vertical, 24)
                .accessibilityIdentifier("home-no-results")
        } else {
            HomeGrid(columns: look.columns, rowGap: 28) {
                if !people.isEmpty {
                    HomeSection(icon: .users, title: L10n.Common.people, rows: true) {
                        ForEach(Array(people)) { one in
                            HomeMoreRow(title: HomeTexts.firstName(one), line: one.currentCity ?? one.homeCity ?? "", identifier: "home-result-\(one.id)",
                                        open: { open(HomePersonCard.route(one)) }) { HomeMorePicture { PersonPhotoFill(person: one) } }
                        }
                    }
                }
                if !chats.isEmpty {
                    HomeSection(icon: .messageCircle, title: L10n.Common.chats, rows: true) {
                        ForEach(Array(chats)) { chat in
                            HomeMoreRow(title: chat.title, line: HomeTexts.chat(chat, me: model.state.me.id, now: now), identifier: "home-result-\(chat.id)",
                                        open: { model.openChat(chat.id) }) { GroupAvatar(conversation: chat, size: 42) }
                        }
                    }
                }
                if !events.isEmpty {
                    HomeSection(icon: .calendar, title: L10n.Common.events, rows: true) {
                        ForEach(Array(events)) { one in
                            HomeItemRow(pictures: model.gatheringPictures(one), title: one.title, line: HomeTexts.event(one, day: true), route: .event(one.id), open: open)
                        }
                    }
                }
                if !spaces.isEmpty {
                    HomeSection(icon: .mapPin, title: L10n.Common.spaces, rows: true) {
                        ForEach(Array(spaces)) { one in
                            HomeItemRow(pictures: model.gatheringPictures(one), title: one.title, line: HomeTexts.space(one, now: now), route: .space(one.id), open: open)
                        }
                    }
                }
            }
        }
    }
}
