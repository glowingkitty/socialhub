// Home for someone without an account (docs/specs/home.md): what is on nearby, and eight pictures that set
// the app's interest filter. Nothing below changes before "Apply filters". What was chosen is seen and
// changed in the filter menu only.
//
// Web counterparts: frontend/src/lib/components/HomeStart.tsx and HomeStart.css, HomeFilterSheet.tsx
import SwiftUI
import SocialHubKit

struct HomePicker: View {
    @Environment(AppModel.self) private var model
    @Environment(\.homeLook) private var look
    @Environment(\.reducedMotion) private var reduced
    /// Knows the topics near the city.
    let near: HomeVisitorPlan?
    /// In the order they were tapped: the last two show their finer topics.
    @State private var chosen: [PictureType] = []
    @State private var topics: [PictureType: [String]] = [:]

    private var opened: [PictureType] { chosen.suffix(2).filter { near?.near($0).isEmpty == false } }

    var body: some View {
        VStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.Home.pickTitle).font(.lexend(22, .bold)).foregroundStyle(HomeLook.onBrown).accessibilityAddTraits(.isHeader)
                Text(L10n.Home.pickNote).font(.lexend(15)).foregroundStyle(HomeLook.onBrownSoft)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: look.wide ? 8 : 4), spacing: 14) {
                ForEach(HomePicks.tiles, id: \.self) { tile($0) }
            }
            // They open below the grid, which stays where it is.
            if !opened.isEmpty {
                let rows = look.columns == 3 ? AnyLayout(HStackLayout(alignment: .top, spacing: 28)) : AnyLayout(VStackLayout(spacing: 16))
                rows { ForEach(opened, id: \.self) { row($0) } }
                    .transition(.opacity)
            }
            HStack(spacing: 10) {
                if look.wide { Spacer(minLength: 0) }
                Button {
                    model.home.setPicks(chosen, topics: topics)
                    model.sectionTopRequests[.home, default: 0] += 1
                } label: {
                    Text(L10n.Home.pickApply).font(.lexend(16, .bold))
                        .foregroundStyle(chosen.isEmpty ? Color.hex(0xd4bfb0) : HomeLook.onPeach)
                        .frame(maxWidth: look.wide ? 320 : .infinity, minHeight: 54)
                        .background(chosen.isEmpty ? HomeLook.onBrown.opacity(0.13) : HomeLook.peach, in: Capsule())
                }
                .disabled(chosen.isEmpty)
                .accessibilityIdentifier("home-apply")
                Button { model.peopleWhereOpen = true } label: {
                    HStack(spacing: 7) {
                        RefinedIcon(.mapPin, size: 20)
                        Text(model.homeCity).font(.lexend(16, .semibold)).lineLimit(1)
                    }
                    .foregroundStyle(HomeLook.onBrown)
                    .padding(.leading, 13).padding(.trailing, 17)
                    .frame(minHeight: 54)
                    .background(Color.hex(0x15100d).opacity(0.42), in: Capsule())
                }
                .accessibilityIdentifier("home-place")
                if look.wide { Spacer(minLength: 0) }
            }
            .buttonStyle(.pressableFlat)
            Text(L10n.Home.pickPrivate).font(.lexend(14)).foregroundStyle(HomeLook.onBrownSoft).multilineTextAlignment(.center)
        }
        .padding(look.wide ? 28 : 16)
        .padding(.top, look.wide ? 0 : 4)
        .background(HomeLook.shade(HomeLook.deep), in: RoundedRectangle(cornerRadius: 32, style: .continuous))
        .animation(reduced ? nil : .easeOut(duration: 0.25), value: opened)
        .accessibilityElement(children: .contain)
    }

    private func tile(_ type: PictureType) -> some View {
        let on = chosen.contains(type)
        return Button {
            Haptics.tap()
            if on { topics[type] = nil; chosen.removeAll { $0 == type } } else {
                chosen.append(type)
                if near?.near(type).isEmpty == false { AccessibilityNotification.Announcement(L10n.Home.topicsOf(name: HomeTexts.tile(type))).post() }
            }
        } label: {
            VStack(spacing: 6) {
                Color.clear.aspectRatio(1, contentMode: .fit)
                    .overlay { Image(type.asset).resizable().scaledToFill() }
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .modifier(HomeChosen(on: on))
                Text(HomeTexts.tile(type)).font(.lexend(13, .semibold)).foregroundStyle(HomeLook.onBrown).lineLimit(2).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(HomeTexts.tile(type))
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("home-tile-\(type.rawValue)")
    }

    /// "Crafts: what exactly?": finer topics of one picture, those that exist near the city.
    private func row(_ type: PictureType) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.Home.topicsOf(name: HomeTexts.tile(type))).font(.lexend(15, .semibold)).foregroundStyle(HomeLook.onBrown).accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                ForEach(near?.near(type) ?? [], id: \.self) { topic($0, of: type) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func topic(_ id: String, of type: PictureType) -> some View {
        let on = topics[type]?.contains(id) == true
        let colour = Color.rgba(type.topicColour)
        return Button {
            Haptics.tap()
            if on { topics[type]?.removeAll { $0 == id } } else { topics[type, default: []].append(id) }
        } label: {
            VStack(spacing: 2) {
                RefinedIcon(RefinedIcons.interestIcon(key: id, category: Interests.curatedEntry(id)?.category), size: 22)
                    .foregroundStyle(Color.white.mix(with: colour, by: 0.3))
                Text(Interests.label(id)).font(.lexend(look.wide ? 15 : 12, .semibold)).foregroundStyle(.white)
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
            }
            .padding(.vertical, 5).padding(.horizontal, 4)
            .frame(maxWidth: .infinity, minHeight: look.wide ? 76 : 58, maxHeight: .infinity)
            .background(colour, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .modifier(HomeChosen(on: on))
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(Interests.label(id))
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("home-topic-\(id)")
    }
}

/// The ring and the check on a chosen picture or topic.
private struct HomeChosen: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        content
            .overlay { if on { RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(HomeLook.peach, lineWidth: 3).padding(-3) } }
            .overlay(alignment: .topTrailing) {
                if on {
                    RefinedIcon(.check, size: 18, lineWidth: 3).foregroundStyle(HomeLook.onPeach)
                        .frame(width: 28, height: 28).background(HomeLook.peach, in: Circle())
                        .offset(x: 6, y: -6)
                }
            }
    }
}

/// What stands below the pictures, and after "Apply filters" below the greeting.
struct HomeStart: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.homeLook) private var look
    @Environment(\.homeNow) private var now
    let open: HomeOpen

    private var picks: [HomePick] { model.home.picks }

    var body: some View {
        let plan = model.home.visitor
        let week = (plan?.week ?? []).compactMap(model.event)
        let next = (plan?.nextWeek ?? []).compactMap(model.event)
        let listed = Dictionary(model.homePublicPeople.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let people = (plan?.people ?? []).compactMap { listed[$0] ?? model.person($0) }
        let spaces = (plan?.spaces ?? []).compactMap(model.space)
        if picks.isEmpty {
            HomeGrid(columns: look.columns, rowGap: look.columns == 3 ? 32 : 28) {
                weekPart(week)
                peoplePart(people)
                spacePart(spaces)
                HomeSection(icon: .shieldCheck, title: L10n.Home.privateTitle) {
                    HomeActionCard(ground: HomeLook.calm, title: L10n.Home.privateHeading, note: L10n.Home.privateNote, button: (.lock, L10n.Home.privateMore),
                                   identifier: "home-private", action: { model.guest.openLegal(.privacy) }) { HomeActionIcon(icon: .lock) }
                }
            }
            tryCard
        } else {
            if plan != nil && week.isEmpty && next.isEmpty && people.isEmpty && spaces.isEmpty {
                Text(L10n.Home.nothingFits).font(.lexend(16)).foregroundStyle(theme.muted).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity).accessibilityIdentifier("home-nothing-fits")
            }
            HomeGrid(columns: look.columns, rowGap: look.columns == 3 ? 32 : 28) {
                weekPart(week)
                spacePart(spaces)
                HomeSection(icon: .bookUser, title: L10n.Home.bringPeople) { HomeBringPeople() }
                peoplePart(people)
                if !next.isEmpty {
                    HomeSection(icon: .calendar, title: L10n.Home.nextWeek) { ForEach(next) { HomeEventCard(event: $0, open: open) } }
                }
            }
            HomeMore(more: .init(people: [], events: (week + next).map(\.id), spaces: spaces.map(\.id), posts: []), showsPeople: false)
        }
    }

    @ViewBuilder private func weekPart(_ week: [EventItem]) -> some View {
        if !week.isEmpty {
            HomeSection(icon: .calendar, title: picks.isEmpty ? L10n.Home.weekIn(city: model.homeCity) : L10n.Home.weekForYou,
                        span: look.wide ? week.count : 1, rows: !look.wide, identifier: "home-start-week") {
                ForEach(week) { event in
                    if look.wide { HomeEventCard(event: event, open: open) }
                    else {
                        HomeItemRow(pictures: model.gatheringPictures(event), title: event.title, line: HomeTexts.event(event, day: true), route: .event(event.id), open: open)
                    }
                }
            }
        }
    }

    @ViewBuilder private func spacePart(_ spaces: [SpaceItem]) -> some View {
        if !spaces.isEmpty {
            HomeSection(icon: .mapPin, title: picks.isEmpty ? L10n.Home.openToEveryone : L10n.Home.placesForYou,
                        span: look.wide ? spaces.count : 1, rows: !look.wide, identifier: "home-start-spaces") {
                ForEach(spaces) { space in
                    if look.wide { HomeSpaceCard(space: space, open: open) }
                    else {
                        HomeItemRow(pictures: model.gatheringPictures(space), title: space.title, line: HomeTexts.space(space, now: now), route: .space(space.id), open: open)
                    }
                }
            }
        }
    }

    @ViewBuilder private func peoplePart(_ people: [Person]) -> some View {
        if !people.isEmpty {
            let liked = L10nFormat.list(HomeTexts.names(picks).prefix(2).map { $0.lowercased(with: L10n.locale) })
            HomeSection(icon: .users, title: picks.isEmpty ? L10n.Home.peopleIn(city: model.homeCity) : L10n.Home.theyLike(interests: liked),
                        span: look.wide ? people.count : 1, pair: true, identifier: "home-start-people") {
                ForEach(people) { HomePersonTile(person: $0, line: line($0), open: open) }
            }
        }
    }

    /// What they like, the picked interests first.
    private func line(_ person: Person) -> String {
        let mine = Set(picks.flatMap(\.interests))
        let keys = Interests.keys(of: person, met: false)
        let shown = (keys.filter(mine.contains) + keys.filter { !mine.contains($0) }).prefix(2)
        return shown.isEmpty ? person.homeCity ?? "" : shown.map(Interests.label).joined(separator: ", ")
    }

    private var tryCard: some View {
        VStack(spacing: 10) {
            Text(L10n.Home.tryTitle).font(.lexend(26, .bold)).accessibilityAddTraits(.isHeader)
            Text(L10n.Home.tryNote).font(.lexend(16)).foregroundStyle(HomeLook.onBrownSoft).padding(.bottom, 10)
            let buttons = look.wide ? AnyLayout(HStackLayout(spacing: 10)) : AnyLayout(VStackLayout(spacing: 10))
            buttons {
                tryButton(L10n.Home.tryStart, peach: true, identifier: "home-try-start") { model.startWithoutAccount() }
                tryButton(L10n.Home.tryPlus, peach: false, identifier: "home-try-plus") { model.guest.signupOpen = true }
            }
        }
        .foregroundStyle(HomeLook.onBrown)
        .multilineTextAlignment(.center)
        .padding(.top, 30).padding([.horizontal, .bottom], 20)
        .frame(maxWidth: .infinity)
        .background(HomeLook.shade(HomeLook.warm), in: RoundedRectangle(cornerRadius: 32, style: .continuous))
    }

    private func tryButton(_ title: String, peach: Bool, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.lexend(16, .semibold)).foregroundStyle(peach ? HomeLook.onPeach : HomeLook.onBrown)
                .padding(.horizontal, 20).padding(.vertical, 8)
                .frame(maxWidth: look.wide ? 300 : .infinity, minHeight: 52)
                .background(peach ? HomeLook.peach : Color.hex(0x15100d).opacity(0.42), in: Capsule())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityIdentifier(identifier)
    }
}

/// Home's filters in the one filter menu: the interests picked as pictures, with their finer topics.
struct HomeFilterSheet: View {
    @Environment(AppModel.self) private var model

    private var picked: [PictureType] { model.home.picks.compactMap(\.tile) }
    private var topics: [PictureType: [String]] { HomePicks.topics(model.home.picks) }

    private static func icon(_ type: PictureType) -> LucideIcon {
        switch type {
        case .games: .dices
        case .crafts: .scissors
        case .outdoors: .trees
        case .music: .music
        case .food: .utensils
        case .tech: .cpu
        case .learning: .bookOpen
        case .community: .users
        }
    }

    var body: some View {
        RefinedFilterSheet(label: L10n.Home.filter, showLabel: L10n.Shell.showResults, reset: { model.home.setPicks([]) }, close: { model.overlay = .none }) {
            RefinedFilterSearch(label: L10n.Home.search, text: model.searchBinding(for: .home), identifier: "filter-search")
            RefinedFilterRow(icon: .sparkles, title: L10n.Home.filterInterests, value: picked.isEmpty ? L10n.People.filterAny : nil) {
                RefinedChoicePills(label: L10n.Home.filterInterests, choices: HomePicks.tiles.map {
                    RefinedChoice(value: $0, title: HomeTexts.tile($0), icon: Self.icon($0), identifier: "home-filter-\($0.rawValue)")
                }, selections: Binding(get: { Set(picked) }, set: { model.home.setPicks(Array($0), topics: topics) }))
            }
            ForEach(picked, id: \.self) { type in
                let chosen = topics[type] ?? []
                let ids = chosen + (model.home.visitor?.near(type) ?? []).filter { !chosen.contains($0) }
                if !ids.isEmpty {
                    let title = L10n.Home.topicsOf(name: HomeTexts.tile(type))
                    RefinedFilterRow(icon: Self.icon(type), title: title, value: chosen.isEmpty ? L10n.Home.topicsAll : L10nFormat.number(chosen.count)) {
                        RefinedChoicePills(label: title, choices: ids.map {
                            RefinedChoice(value: $0, title: Interests.label($0), icon: RefinedIcons.interestIcon(key: $0, category: Interests.curatedEntry($0)?.category), identifier: "home-filter-topic-\($0)")
                        }, selections: Binding(get: { Set(chosen) }, set: { next in
                            model.home.setPicks(picked, topics: topics.merging([type: ids.filter(next.contains)]) { $1 })
                        }))
                    }
                }
            }
        }
    }
}
