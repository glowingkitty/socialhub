// The cards of Home (docs/specs/home.md): every card in a row is as high as the others.
//
// Web counterparts: frontend/src/lib/components/HomeCards.tsx and HomeCards.css
import SwiftUI
import SocialHubKit

/// A suggestion's menu ("Not now", "Don't suggest again") behind a long press or the right button.
private struct HomeSuggestion: ViewModifier {
    @Environment(AppModel.self) private var model
    let card: HomePlan.Card?
    let name: String
    let radius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        #if os(iOS)
        let shown = content.clipShape(shape).contentShape(shape).contentShape(.contextMenuPreview, shape)
        #else
        let shown = content.clipShape(shape).contentShape(shape)
        #endif
        if let card {
            shown
                .contextMenu {
                    Button { model.hideFromHome(card.key, forGood: false) } label: { Label(L10n.Home.notNow, systemImage: "clock") }
                    Button { model.hideFromHome(card.key, forGood: true) } label: { Label(L10n.Home.neverSuggest, systemImage: "hand.raised") }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("home-card-\(card.key)")
        } else {
            shown.accessibilityElement(children: .contain)
        }
    }
}

/// A name and one line under it; opens what the card is about.
struct HomeWords: View {
    @Environment(\.theme) private var theme
    let title: String
    let line: String
    var size: CGFloat = 17
    var lineSize: CGFloat = 14
    var onPicture = false
    /// Said by VoiceOver in place of the line.
    var spoken: String? = nil
    var open: (() -> Void)? = nil

    var body: some View {
        let words = VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.lexend(size, .semibold)).foregroundStyle(onPicture ? HomeLook.onBrown : theme.ink).lineLimit(1)
            if !line.isEmpty {
                Text(line).font(.lexend(lineSize)).foregroundStyle(onPicture ? Color.hex(0xf0e4da) : theme.muted).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        if let open {
            Button(action: open) { words }
                .buttonStyle(.pressableFlat)
                .accessibilityLabel([title, spoken ?? line].filter { !$0.isEmpty }.joined(separator: ", "))
        } else {
            words
        }
    }
}

/// Opens a page beside the list on large screens, over it on a phone.
struct HomeOpen {
    let model: AppModel
    let pane: Bool
    let reduced: Bool

    @MainActor func callAsFunction(_ route: Route) {
        animate(reduced, Motion.page(reduced:)) { pane ? model.show(route) : model.push(route) }
    }
}

// MARK: - People

/// Small: two beside each other on a phone.
struct HomePersonTile: View {
    @Environment(\.homeLook) private var look
    @ScaledMetric private var grow: CGFloat = 1
    let person: Person
    let line: String
    var card: HomePlan.Card? = nil
    let open: HomeOpen

    var body: some View {
        let name = HomeTexts.firstName(person)
        Color.hex(0x241b17)
            .overlay { PersonPhotoFill(person: person) }
            .frame(height: look.tile * max(1, grow))
            .overlay(alignment: .bottom) {
                HomeWords(title: name, line: line, lineSize: 13, onPicture: true) { open(HomePersonCard.route(person)) }
                    .padding(.top, 56).padding([.horizontal, .bottom], 14)
                    .background(HomePersonCard.foot)
            }
            .onTapGesture { open(HomePersonCard.route(person)) }
            .modifier(HomeSuggestion(card: card, name: name, radius: 26))
    }
}

/// One person, large: Call, Video and the chat button, always the three.
struct HomePersonCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.homeLook) private var look
    @ScaledMetric private var grow: CGFloat = 1
    let person: Person
    let line: String
    let card: HomePlan.Card
    let open: HomeOpen

    static let foot = LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: Color(.sRGB, red: 15 / 255, green: 9 / 255, blue: 6 / 255, opacity: 0.84), location: 0.55)],
                                     startPoint: .top, endPoint: .bottom)
    static func route(_ person: Person) -> Route {
        person.id.hasPrefix(PeopleDirectory.contactPrefix) ? .contact(String(person.id.dropFirst(PeopleDirectory.contactPrefix.count))) : .person(person.id)
    }

    private var chatWord: String {
        switch card.chatButton {
        case .askFirst: L10n.Home.askFirst
        case .reply: L10n.Home.reply
        case .sayHi, nil: L10n.Home.sayHi
        }
    }

    var body: some View {
        let name = HomeTexts.firstName(person)
        let chatFirst = card.chatFirst == true
        Color.hex(0x241b17)
            .overlay { PersonPhotoFill(person: person) }
            .frame(height: look.card * max(1, grow))
            .overlay(alignment: .bottom) {
                VStack(spacing: 12) {
                    HomeWords(title: name, line: line, size: 22, onPicture: true) { open(Self.route(person)) }.padding(.horizontal, 6)
                    HStack(spacing: 8) {
                        HomeButton(icon: .phone, title: L10n.Home.call, tone: chatFirst ? .onPictureSoft : .onPicture, fills: true,
                                   name: L10n.Home.a11yCall(name: name), identifier: "home-call") { model.callContact(person.id, video: false) }
                        HomeButton(icon: .video, title: L10n.Home.video, tone: .onPictureSoft, fills: true,
                                   name: L10n.Home.a11yVideo(name: name), identifier: "home-video") { model.callContact(person.id, video: true) }
                        HomeButton(icon: .messageCircle, title: chatWord, tone: chatFirst ? .onPicture : .onPictureSoft, fills: true,
                                   identifier: "home-message") { model.messageFromHome(person) }
                    }
                }
                .padding(.top, 64).padding([.horizontal, .bottom], 12)
                .background(Self.foot)
            }
            .onTapGesture { open(Self.route(person)) }
            .modifier(HomeSuggestion(card: card, name: name, radius: 28))
    }
}

// MARK: - Events and spaces

struct HomeEventCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.homeLook) private var look
    @ScaledMetric private var grow: CGFloat = 1
    @State private var answer = EventAnswer()
    let event: EventItem
    var people: [String] = []
    var card: HomePlan.Card? = nil
    let open: HomeOpen

    var body: some View {
        let going = answer.going(event)
        let start = HomeInput.start(event) ?? Date()
        VStack(spacing: 0) {
            GatheringPicture(pictures: model.gatheringPictures(event)).frame(maxHeight: .infinity)
            HStack(spacing: 12) {
                VStack(spacing: 0) {
                    Text(L10nFormat.date(start, template: "MMM")).font(.lexend(12)).foregroundStyle(theme.accent)
                    Text(L10nFormat.date(start, template: "d")).font(.lexend(19, .semibold)).foregroundStyle(theme.ink)
                }
                .frame(minWidth: 48, minHeight: 54)
                .background(theme.accentSoft, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
                .accessibilityHidden(true)
                HomeWords(title: event.title, line: HomeTexts.event(event, day: false),
                          spoken: L10nFormat.date(start, template: "dMMMM") + ", " + HomeTexts.event(event, day: false)) { open(.event(event.id)) }
            }
            .padding(.top, 12).padding(.horizontal, 14)
            HStack(spacing: 10) {
                goers
                Spacer(minLength: 0)
                if going {
                    HomeButton(icon: .check, title: L10n.Home.going, tone: .chosen, identifier: "home-going") { open(.event(event.id)) }
                } else {
                    HomeButton(icon: .calendarPlus, title: L10n.Home.join, identifier: "home-join") {
                        // An event that asks something first opens.
                        if EventAnswer.asks(event) || event.body?.signup?.questions?.isEmpty == false { open(.event(event.id)) }
                        else { answer.join(event, in: model) }
                    }
                }
            }
            .padding(.top, 10).padding(.leading, 14).padding([.trailing, .bottom], 12)
        }
        .frame(height: look.card * max(1, grow))
        .background(theme.surface)
        .onTapGesture { open(.event(event.id)) }
        .modifier(HomeSuggestion(card: event.going ? nil : card, name: event.title, radius: 28))
    }

    /// The people of yours who go, else how many go.
    @ViewBuilder private var goers: some View {
        let known = people.compactMap(model.person).prefix(3)
        if !known.isEmpty {
            HStack(spacing: 8) {
                HStack(spacing: -8) {
                    ForEach(Array(known)) { PersonPhoto(person: $0, size: 28).background(Circle().fill(theme.surface).padding(-2)) }
                }
                Text(known.map(HomeTexts.firstName).joined(separator: ", ")).font(.lexend(14)).foregroundStyle(theme.muted).lineLimit(1)
            }
        } else if let count = event.rsvp?.going, count > 0 {
            Text(L10n.Home.peopleGoing(count: count)).font(.lexend(14)).foregroundStyle(theme.muted).lineLimit(1)
        }
    }
}

struct HomeSpaceCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.homeLook) private var look
    @Environment(\.homeNow) private var now
    @ScaledMetric private var grow: CGFloat = 1
    let space: SpaceItem
    let open: HomeOpen

    var body: some View {
        VStack(spacing: 0) {
            GatheringPicture(pictures: model.gatheringPictures(space)).frame(maxHeight: .infinity)
            HomeWords(title: space.title, line: HomeTexts.space(space, now: now)) { open(.space(space.id)) }.padding(14)
        }
        .frame(height: look.card * max(1, grow))
        .background(theme.surface)
        .onTapGesture { open(.space(space.id)) }
        .modifier(HomeSuggestion(card: nil, name: space.title, radius: 28))
    }
}

/// An event or a place in one line.
struct HomeItemRow: View {
    @Environment(\.theme) private var theme
    let pictures: GatheringPictures
    let title: String
    let line: String
    var card: HomePlan.Card? = nil
    let route: Route
    let open: HomeOpen

    var body: some View {
        HStack(spacing: 14) {
            GatheringPicture(pictures: pictures, creditCorner: .bottomTrailing).frame(width: 58, height: 58)
                .clipShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
                .accessibilityHidden(true)
            HomeWords(title: title, line: line, size: 16) { open(route) }
        }
        .padding(9)
        .frame(minHeight: 76)
        .background(theme.surface)
        .onTapGesture { open(route) }
        .modifier(HomeSuggestion(card: card, name: title, radius: 24))
    }
}

// MARK: - Chats and posts

/// Up to three chats: who wrote and when, never what.
struct HomeChatsCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.homeLook) private var look
    @Environment(\.homeNow) private var now
    @ScaledMetric private var grow: CGFloat = 1
    let chats: [Conversation]

    var body: some View {
        VStack(spacing: 8) { ForEach(chats) { row($0) } }
            .padding(10)
            .frame(maxWidth: .infinity)
            .frame(height: look.card * max(1, grow), alignment: .top)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private func row(_ chat: Conversation) -> some View {
        let person = HomeInput.partner(chat).flatMap(model.person)
        let name = person.map(HomeTexts.firstName) ?? chat.title
        let waiting = ReplyReminders.isUnanswered(chat)
        return HStack(spacing: 13) {
            if let person { PersonPhoto(person: person, size: 52) } else { GroupAvatar(conversation: chat, size: 52) }
            HomeWords(title: name, line: HomeTexts.chat(chat, me: model.state.me.id, now: now)) { model.openChat(chat.id) }
            Button { model.openChat(chat.id) } label: {
                RefinedIcon(.reply, size: 22)
                    .foregroundStyle(waiting ? theme.inverse : theme.ink)
                    .frame(width: 48, height: 48)
                    .background(waiting ? theme.accent : theme.accentSoft, in: Circle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(L10n.Home.a11yReplyTo(name: name))
        }
        .padding(.leading, 14).padding(.trailing, 12)
        .frame(maxWidth: .infinity, maxHeight: 100 * max(1, grow))
        .background(theme.page, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .contentShape(Rectangle())
        .onTapGesture { model.openChat(chat.id) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-chat-\(chat.id)")
    }
}

/// A post's first picture, or nil when it only has words.
struct HomePostPicture: View {
    let post: Post

    static func has(_ post: Post) -> Bool { post.attachments?.isEmpty == false || post.image != nil }

    var body: some View {
        Color.clear
            .overlay {
                if let first = post.attachments?.first {
                    LocalPostImage(attachment: first, part: .feed).checkingSensitive(from: post.authorId)
                } else {
                    WebPhoto(path: post.image, contentMode: .fill, placeholderKey: "post/\(post.id)", shape: .landscape) // i18n-ignore: id
                }
            }
            .clipped()
            .accessibilityHidden(true)
    }
}

struct HomePostCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.homeLook) private var look
    @Environment(\.homeNow) private var now
    @ScaledMetric private var grow: CGFloat = 1
    let post: Post
    let author: Person
    let card: HomePlan.Card
    let open: HomeOpen

    var body: some View {
        let name = HomeTexts.firstName(author)
        let picture = HomePostPicture.has(post)
        let at = post.createdAt ?? ListGrouper.postDate(post.time) ?? now
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                PersonPhoto(person: author, size: 44)
                HomeWords(title: name, line: HomeTexts.ago(at, now: now)) { open(HomePersonCard.route(author)) }
            }
            .padding(.top, 14).padding(.horizontal, 14).padding(.bottom, 10)
            Button { open(.post(post.id)) } label: {
                VStack(spacing: 0) {
                    if !picture { Spacer(minLength: 0) }
                    Text(post.text)
                        .font(.lexend(picture ? 16 : 20)).lineSpacing(picture ? 3 : 5)
                        .lineLimit(picture ? 2 : 6)
                        .multilineTextAlignment(.leading)
                        .foregroundStyle(theme.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, picture ? 14 : 18).padding(.bottom, picture ? 12 : 24)
                    if picture { HomePostPicture(post: post) } else { Spacer(minLength: 0) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel(post.text)
        }
        .frame(height: look.card * max(1, grow))
        .background(theme.surface)
        .modifier(HomeSuggestion(card: card, name: name, radius: 28))
        // "Seen" means most of it was on screen: it isn't picked again later. No time is measured.
        .onScrollVisibilityChange(threshold: 0.6) { if $0 { model.home.markSeen(post.id) } }
    }
}

// MARK: - One thing to do

/// A warm card with one thing to do.
struct HomeActionCard<Art: View>: View {
    @Environment(\.homeLook) private var look
    @ScaledMetric private var grow: CGFloat = 1
    var ground = HomeLook.warm
    let title: String
    let note: String
    let button: (icon: LucideIcon, title: String)
    var identifier = ""
    let action: () -> Void
    @ViewBuilder let art: () -> Art

    var body: some View {
        VStack(spacing: 6) {
            Spacer(minLength: 0)
            art().padding(.bottom, 8).accessibilityHidden(true)
            Text(title).font(.lexend(20, .semibold)).foregroundStyle(HomeLook.onBrown).accessibilityAddTraits(.isHeader)
            Text(note).font(.lexend(15)).foregroundStyle(Color.hex(0xf3ddcf)).lineSpacing(2)
            Spacer(minLength: 8)
            HomeButton(icon: button.icon, title: button.title, tone: .onPicture, fills: true, identifier: identifier, action: action)
        }
        .multilineTextAlignment(.center)
        .padding(.top, 20).padding(.horizontal, 16).padding(.bottom, 14)
        .frame(maxWidth: .infinity)
        .frame(height: look.card * max(1, grow))
        .background(HomeLook.shade(ground), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .accessibilityElement(children: .contain)
    }
}

struct HomeActionIcon: View {
    let icon: LucideIcon
    var body: some View {
        RefinedIcon(icon, size: 34)
            .foregroundStyle(HomeLook.onPeach)
            .frame(width: 72, height: 72)
            .background(HomeLook.onBrown, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

/// The people someone brings along: shapes in our colours, no logos of other apps.
struct HomePeopleArt: View {
    private static let icons: [LucideIcon] = [.user, .users, .smartphone, .bookUser]
    var body: some View {
        HStack(spacing: -10) {
            ForEach(Self.icons.indices, id: \.self) { index in
                RefinedIcon(Self.icons[index], size: 24)
                    .foregroundStyle(HomeLook.onPeach)
                    .frame(width: 60, height: 60)
                    .background(index.isMultiple(of: 2) ? HomeLook.onBrown : HomeLook.peach, in: Circle())
                    .background(Circle().fill(HomeLook.deep[0]).padding(-3))
            }
        }
    }
}

// MARK: - What comes next

/// One row of "What would you like more of?" and of the search.
struct HomeMoreRow<Pictures: View>: View {
    @Environment(\.theme) private var theme
    let title: String
    let line: String
    var identifier = ""
    let open: () -> Void
    @ViewBuilder let pictures: () -> Pictures

    var body: some View {
        Button(action: open) {
            HStack(spacing: 13) {
                HStack(spacing: -14) { pictures() }.accessibilityHidden(true)
                HomeWords(title: title, line: line, size: 16, lineSize: 13)
                RefinedIcon(.chevronRight, size: 20).foregroundStyle(theme.muted)
            }
            .padding(.leading, 12).padding(.trailing, 16)
            .frame(minHeight: 68)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        }
        .buttonStyle(.pressableFlat)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([title, line].filter { !$0.isEmpty }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, open)
        .accessibilityIdentifier(identifier)
    }
}

/// A small picture in such a row.
struct HomeMorePicture<Content: View>: View {
    @Environment(\.theme) private var theme
    @ViewBuilder let content: () -> Content
    var body: some View {
        Color.clear.overlay { content() }
            .frame(width: 42, height: 42)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surface).padding(-2))
    }
}
