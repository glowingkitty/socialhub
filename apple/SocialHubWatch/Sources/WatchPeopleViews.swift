// People on the watch: frames 01 (list), 02 (add contact), 03 (contact form), 04 (contact
// profile) and 05 (public profile). The list order, contact cards, public directory and dummy
// profiles come from `PeopleDirectory.build`, exactly as on iOS.
import SocialHubKit
import SwiftUI

struct PeopleScreen: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                Text(WatchTab.peopleTitle(city: model.peopleCity))
                    .font(WatchFont.lexend(18, .bold))
                    .foregroundStyle(WatchColor.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("watch-people-title")
                if !model.requests.isEmpty {
                    NavigationLink(value: WatchRoute.requests) {
                        Label(RequestCopy.pending(model.requests.count), systemImage: "rectangle.on.rectangle.angled")
                            .font(WatchFont.meta).foregroundStyle(WatchColor.ink)
                            .frame(maxWidth: .infinity, minHeight: 36).watchCard(WatchColor.accentSoft)
                    }
                    .buttonStyle(.plain)
                }
                if model.peopleLoading {
                    // Never sample people while the real list loads (Marco, 12 Dec 2026).
                    ProgressView(L10n.Watch.peopleLoading)
                        .font(WatchFont.meta).foregroundStyle(WatchColor.muted)
                        .frame(maxWidth: .infinity).padding(.top, 16)
                        .accessibilityIdentifier("watch-people-loading")
                }
                ForEach(model.peopleEntries) { entry in
                    NavigationLink(value: PersonLink.route(entry.person)) {
                        PersonSquare(person: entry.person, dummy: model.isFiller(entry.person))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("watch-person-\(entry.person.id)")
                }
                if model.live != nil, !model.directory.failed, model.directory.hasMore {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
        }
        .scrollTicks()
        .task { if model.live != nil, !model.directory.loaded { await model.loadDirectory() } }
    }
}

enum PersonLink {
    /// Saved contacts and connections open the contact profile (frame 04); everyone else the
    /// public profile (frame 05).
    static func route(_ person: Person) -> WatchRoute {
        if person.id.hasPrefix(PeopleDirectory.contactPrefix) || person.connected { return .contact(person.id) }
        return .person(person.id)
    }
}

/// A large square card: the profile picture fills it (no background picture on the watch),
/// the name below on a scrim.
struct PersonSquare: View {
    let person: Person
    var dummy = false

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay { WatchPhoto(path: person.avatar.isEmpty ? nil : person.avatar, name: person.name) }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(DisplayName.privateName(person))
                        .font(WatchFont.lexend(16, .bold))
                        .lineLimit(1)
                    if let place = person.currentCity ?? person.homeCity, !place.isEmpty {
                        Text(place).font(WatchFont.small).opacity(0.85).lineLimit(1)
                    }
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 10).padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LinearGradient(colors: [.clear, .black.opacity(0.7)], startPoint: .top, endPoint: .bottom))
            }
            .overlay(alignment: .topTrailing) {
                HStack(spacing: 4) {
                    if person.verified != nil { Image(systemName: "checkmark.seal.fill").foregroundStyle(WatchColor.accent) }
                    if dummy { Text(L10n.Watch.dummy).font(WatchFont.lexend(9, .bold)).padding(.horizontal, 5).padding(.vertical, 2)
                        .background(Capsule().fill(.black.opacity(0.55))) }
                }
                .foregroundStyle(.white)
                .padding(7)
            }
            .watchCard(WatchColor.surfaceStrong, radius: 18)
            .accessibilityElement(children: .combine)
    }
}

// MARK: Contact profile (frame 04)

struct ContactScreen: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.openURL) private var openURL
    let id: String

    var body: some View {
        let person = model.person(id)
        let contact = model.contact(id)
        ScrollView {
            VStack(spacing: 10) {
                ZStack(alignment: .top) {
                    CurvedHeader(height: 54)
                    WatchAvatar(person: person, size: 96).padding(.top, 2)
                }
                Text(person.map(DisplayName.privateName) ?? contact.map(ContactBook.displayName) ?? "")
                    .font(WatchFont.lexend(20, .bold)).foregroundStyle(WatchColor.ink)
                    .multilineTextAlignment(.center)
                let methods = MessengerLink.all(person: person, contact: contact, model: model)
                if !methods.isEmpty {
                    Text(L10n.Watch.contactVia).font(WatchFont.lexend(14, .medium)).foregroundStyle(WatchColor.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    MessengerRow(methods: methods)
                }
                if let lives = livesIn(person, contact) {
                    section(L10n.Watch.livesIn) { MapCard(point: lives.point, title: lives.name, chip: nil, height: 80) }
                }
                if let met = person.flatMap({ CircleOrder.isMet($0) ? $0.meetingPlace : nil }) ?? contact?.meetingPlace {
                    section(L10n.Watch.whereMet) {
                        // The date, then the place once; no map (like the phone's We met here).
                        VStack(spacing: 2) {
                            if let date = MeetingDate.detail(met.date) {
                                Text(date).font(WatchFont.lexend(13, .regular)).foregroundStyle(WatchColor.muted)
                            }
                            Text(met.name).font(WatchFont.lexend(15, .medium)).multilineTextAlignment(.center)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("watch-met-place")
                    }
                }
                if let person, person.connected {
                    PrimaryButton(title: L10n.Watch.message, identifier: "watch-message-person") {
                        Task { if let chat = await model.startChat(with: person.id) { model.path.append(.chat(chat)) } }
                    }
                }
            }
            .padding(.horizontal, 2)
        }
        .ignoresSafeArea(edges: .top)
        .backHeader(L10n.Common.people)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 6) {
            Text(title).font(WatchFont.lexend(14, .medium)).foregroundStyle(WatchColor.muted)
            content()
        }
    }

    private func livesIn(_ person: Person?, _ contact: SavedContact?) -> (name: String, point: GeoPoint?)? {
        // A profile address only when its owner shares it with you (docs/specs/people-map.md).
        if let address = person.flatMap(PeopleDirectory.sharedProfileAddress) ?? contact?.homeAddress {
            return (address.city ?? address.label, address.point ?? ContactBook.knownCity(address.city, in: model.fixtures.knownCities))
        }
        guard let city = person?.homeCity ?? contact?.homeCities?.first, !city.isEmpty else { return nil }
        return (city, contact?.homeCityPoints?[city] ?? ContactBook.knownCity(city, in: model.fixtures.knownCities))
    }
}

/// A messenger button target: phone, Signal, Instagram, WhatsApp, Telegram, email.
struct MessengerLink: Identifiable, Hashable {
    var id: String { name }
    var name: String
    var symbol: String
    var value: String
    var url: URL?

    /// The iOS About me circles (`PrivateMessengersView`): what a person shared plus what you
    /// added in your own record linked to them; a saved contact's own fields.
    @MainActor
    static func all(person: Person?, contact: SavedContact?, model: WatchModel) -> [MessengerLink] {
        let entries: [PrivateMessengers.Entry]
        if let contact {
            entries = PrivateMessengers.entries(contact)
        } else if let person {
            let shared = model.live == nil ? PrivateMessengers.fixtureSharedEntries(person) : []
            let own = PrivateMessengers.entries(PrivateMessengers.record(for: person.id, in: model.state.contacts))
            entries = PrivateMessengers.merged(shared: shared, own: own)
        } else {
            entries = []
        }
        return entries.map { entry in
            let symbol = switch entry.field {
            case .signal: "message.fill"
            case .whatsapp: "phone.bubble.fill"
            case .telegram: "paperplane.fill"
            case .instagram: "camera.fill"
            case .phone: "phone.fill"
            case .email: "envelope.fill"
            default: "link"
            }
            let handle = entry.value.trimmingCharacters(in: CharacterSet(charactersIn: "@"))
            let href = entry.href ?? (entry.field == .signal ? "https://signal.me/#u/\(handle)" : nil) // i18n-ignore
            return MessengerLink(name: entry.field.label, symbol: symbol, value: entry.value, url: href.flatMap(URL.init(string:)))
        }
    }
}

struct MessengerRow: View {
    @Environment(WatchModel.self) private var model
    @Environment(\.openURL) private var openURL
    let methods: [MessengerLink]

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 10)], spacing: 10) {
            ForEach(methods) { method in
                RoundButton(size: 44, fill: WatchColor.control, ink: WatchColor.inverse, label: L10n.Watch.methodValue(name: method.name, value: method.value),
                            identifier: "watch-messenger-\(method.name)", action: { open(method) }) {
                    Image(systemName: method.symbol).font(.system(size: 18, weight: .semibold))
                }
            }
        }
    }

    private func open(_ method: MessengerLink) {
        guard let url = method.url else { model.notice = L10n.Watch.methodValue(name: method.name, value: method.value); return }
        // watchOS opens tel:, mailto: and web links itself (no completion handler on watchOS).
        openURL(url)
    }
}

// MARK: Public profile (frame 05)

struct PersonScreen: View {
    @Environment(WatchModel.self) private var model
    let id: String
    @State private var about = false

    var body: some View {
        let person = model.person(id)
        ScrollView {
            VStack(spacing: 10) {
                ZStack(alignment: .top) {
                    CurvedHeader(height: 54)
                    WatchAvatar(person: person, size: 96)
                        .overlay(alignment: .bottomTrailing) { if person?.verified != nil { VerifiedBadge().offset(x: 6, y: 4) } }
                        .padding(.top, 2)
                }
                // Guests have no username: their guest name.
                Text(person.map { $0.guest == true ? $0.name : DisplayName.username($0) } ?? "")
                    .font(WatchFont.lexend(20, .bold)).foregroundStyle(WatchColor.ink)
                    .lineLimit(1).minimumScaleFactor(0.7)
                if let person, person.guest == true {
                    guestCard(person)
                } else {
                    details(person)
                }
            }
        }
        .ignoresSafeArea(edges: .top)
        .backHeader(L10n.Common.people)
    }

    /// A guest (joined a group by link without an account): name, placeholder picture, "Guest"
    /// and the guest card; no tabs, follow or "We have met" (Kit GroupProfiles, iOS ProfilePage).
    @ViewBuilder private func guestCard(_ person: Person) -> some View {
        Text(GroupProfiles.guestTag)
            .font(WatchFont.lexend(12, .semibold)).foregroundStyle(WatchColor.muted)
            .padding(.vertical, 2).padding(.horizontal, 9)
            .background(Capsule().fill(WatchColor.surfaceStrong))
            .accessibilityIdentifier("watch-profile-tag")
        Text(GroupProfiles.guestCard(person.name))
            .font(WatchFont.lexend(13, .medium)).foregroundStyle(WatchColor.muted).multilineTextAlignment(.center)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(WatchColor.surfaceStrong))
            .accessibilityIdentifier("watch-guest-card")
    }

    @ViewBuilder private func details(_ person: Person?) -> some View {
        if let text = description(person), !text.isEmpty {
            Text(text).font(WatchFont.lexend(13, .medium)).foregroundStyle(WatchColor.ink).multilineTextAlignment(.center)
        }
        PrimaryButton(title: L10n.Watch.weHaveMet, filled: false, identifier: "watch-we-have-met") { model.path.append(.share) }
        HStack {
            Button(person?.following == true ? L10n.Watch.following : L10n.Watch.follow) { model.toggleFollow(id) }
                .accessibilityIdentifier("watch-follow")
            Spacer()
            messageButton(person)
        }
        .font(WatchFont.lexend(15, .semibold))
        .foregroundStyle(WatchColor.ink)
        .buttonStyle(.plain)
        .padding(.horizontal, 10)
        HStack(spacing: 16) {
            tab(L10n.Common.posts, selected: !about) { about = false }
            tab(L10n.Watch.aboutMe, selected: about) { about = true }
        }
        if about {
            aboutMe(person)
        } else {
            let posts = model.posts(by: id)
            if posts.isEmpty {
                Text(L10n.Watch.noPostsYet).font(WatchFont.meta).foregroundStyle(WatchColor.muted)
            }
            ForEach(posts) { PostCard(post: $0) }
        }
    }

    private func description(_ person: Person?) -> String? {
        guard let person else { return nil }
        if let text = person.publicAbout, !text.isEmpty { return text }
        return person.tagline.isEmpty ? person.about : person.tagline
    }

    @ViewBuilder private func messageButton(_ person: Person?) -> some View {
        if let person, let live = model.live, live.isSignedIn, !person.connected, person.messageRequests == true {
            TextFieldLink(prompt: Text(L10n.Watch.message)) { Text(L10n.Watch.message) } onSubmit: { text in
                Task {
                    do { _ = try await live.sendMessageRequest(to: PublicDirectory.accountId(person.id), text: text); model.notice = L10n.Watch.requestSent }
                    catch { model.notice = CoreErrors.message(error) }
                }
            }
            .accessibilityIdentifier("watch-message")
        } else {
            Button(L10n.Watch.message) {
                Task { if let chat = await model.startChat(with: id) { model.path.append(.chat(chat)) } }
            }
            .accessibilityIdentifier("watch-message")
        }
    }

    private func tab(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(WatchFont.lexend(14, selected ? .bold : .medium))
                .foregroundStyle(selected ? WatchColor.ink : WatchColor.muted)
                .padding(.bottom, 3)
                .overlay(alignment: .bottom) { if selected { Capsule().fill(WatchColor.accent).frame(height: 2) } }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private func aboutMe(_ person: Person?) -> some View {
        if let person {
            VStack(alignment: .leading, spacing: 6) {
                if !person.about.isEmpty { Text(person.about).font(WatchFont.meta) }
                if let city = person.homeCity ?? (person.location.isEmpty ? nil : person.location) {
                    Label(city, systemImage: "house.fill").font(WatchFont.meta)
                }
                let interests = person.interests.map(Interests.label)
                if !interests.isEmpty {
                    Text(interests.joined(separator: " · ")).font(WatchFont.small).foregroundStyle(WatchColor.muted)
                }
            }
            .foregroundStyle(WatchColor.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .watchCard()
        }
    }
}

// MARK: Add contact (frames 02 and 03)

struct AddContactScreen: View {
    @Environment(WatchModel.self) private var model
    @State private var query = ""
    @State private var lift: CGFloat = 0

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottom) {
                ScrollView {
                    VStack(spacing: 8) {
                        TextField(L10n.Watch.searchSocialHubEllipsis, text: $query)
                            .accessibilityIdentifier("watch-search-socialhub")
                        ForEach(model.searchSocialHub(query)) { person in
                            NavigationLink(value: PersonLink.route(person)) {
                                HStack(spacing: 8) {
                                    WatchAvatar(person: person, size: 30)
                                    VStack(alignment: .leading) {
                                        Text(person.name).font(WatchFont.name)
                                        Text(DisplayName.username(person)).font(WatchFont.small).foregroundStyle(WatchColor.muted)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .foregroundStyle(WatchColor.ink).padding(8).watchCard()
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.bottom, 80)
                }
                swipePanel(width: proxy.size.width)
            }
        }
        .ignoresSafeArea(edges: .bottom)
        .backHeader(L10n.Common.people)
    }

    /// The curved "Swipe up / To enter a contact" panel: a swipe up (or a tap) opens the form.
    private func swipePanel(width: CGFloat) -> some View {
        VStack(spacing: 1) {
            Text(L10n.Watch.swipeUp).font(WatchFont.lexend(15, .bold))
            Text(L10n.Watch.toEnterContact).font(WatchFont.lexend(14, .medium))
        }
        .foregroundStyle(WatchColor.ink)
        .frame(width: width, height: 78)
        .padding(.top, 14)
        .background(
            Ellipse().fill(WatchColor.surfaceStrong).frame(width: width * 1.6, height: 150).offset(y: 52)
        )
        .clipped()
        .offset(y: lift)
        .contentShape(Rectangle())
        .onTapGesture { model.path.append(.contactForm) }
        .gesture(DragGesture(minimumDistance: 10)
            .onChanged { lift = min(0, $0.translation.height) }
            .onEnded { value in
                lift = 0
                if value.translation.height < -24 { model.path.append(.contactForm) }
            })
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("watch-swipe-up")
    }
}

struct ContactFormScreen: View {
    @Environment(WatchModel.self) private var model
    @State private var name = ""
    @State private var cities = ""
    @State private var place = ""
    @State private var signal = ""
    @State private var whatsapp = ""
    @State private var saving = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                field(L10n.Watch.namePlaceholder, $name, id: "name").textContentType(.name)
                field(L10n.Watch.homeCities, $cities, id: "cities")
                VStack(spacing: 0) {
                    field(L10n.Watch.whereMetPlaceholder, $place, id: "place")
                    MapCard(point: placePoint, title: place, chip: place.isEmpty ? nil : place, height: 92)
                }
                .watchCard(WatchColor.surfaceStrong)
                field(L10n.Watch.signalUsername, $signal, id: "signal")
                field("WhatsApp", $whatsapp, id: "whatsapp").textContentType(.telephoneNumber)
                if let error { Text(error).font(WatchFont.small).foregroundStyle(WatchColor.accent) }
            }
            .padding(.bottom, 56)
        }
        .overlay(alignment: .bottom) {
            PrimaryButton(title: saving ? L10n.Watch.saving : L10n.Common.save, identifier: "watch-save-contact") { save() }
                .frame(width: 120)
                .shadow(color: .black.opacity(0.6), radius: 8, y: 3)
                .disabled(saving || name.trimmingCharacters(in: .whitespaces).isEmpty)
                .padding(.bottom, 2)
        }
        .backHeader(L10n.Common.search)
        .onAppear {
            model.requestLocation()
            if place.isEmpty, let suggestion = suggestedPlace { place = suggestion.title }
        }
    }

    /// The place you are at: the nearest known space (the iOS place suggestions), else your location.
    private var suggestedPlace: SpaceItem? {
        let spaces = model.allSpaces
        guard let here = model.here else { return model.fixtureMode ? spaces.first : nil }
        return spaces.min { Geo.distanceKm(here, Gatherings.point($0, fixtures: model.fixtures)) < Geo.distanceKm(here, Gatherings.point($1, fixtures: model.fixtures)) }
            .flatMap { Geo.distanceKm(here, Gatherings.point($0, fixtures: model.fixtures)) < 0.3 ? $0 : nil }
    }

    private var placePoint: GeoPoint? {
        if let space = model.allSpaces.first(where: { $0.title == place }) { return Gatherings.point(space, fixtures: model.fixtures) }
        return model.here
    }

    private func field(_ title: String, _ text: Binding<String>, id: String) -> some View {
        TextField(title, text: text)
            .font(WatchFont.lexend(14, .medium))
            .accessibilityIdentifier("watch-field-\(id)")
    }

    private func save() {
        var draft = ContactDraft()
        draft.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.homeCities = cities.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        draft.homeCitiesTouched = !draft.homeCities.isEmpty
        if !place.trimmingCharacters(in: .whitespaces).isEmpty {
            let point = placePoint
            draft.meetingPlace = MeetingPlace(name: place, city: model.peopleCity, latitude: point?.latitude, longitude: point?.longitude,
                                              source: "watch", date: ContactBook.isoNow())
        }
        var accounts: [LinkedAccount] = []
        for (platform, typed) in [(TypedPlatform.signal, signal), (.whatsapp, whatsapp)] where !typed.trimmingCharacters(in: .whitespaces).isEmpty {
            switch ContactLinks.typedAccount(platform, typed) {
            case .account(let link): accounts.append(link.linkedAccount(id: UUID().uuidString, addedAt: ContactBook.isoNow(), via: "typed"))
            case .error(let message): error = message; return
            }
        }
        draft.accounts = accounts
        saving = true
        Task {
            if let saved = await model.saveContact(draft) {
                model.path = [.contact(PeopleDirectory.contactPrefix + saved.id)]
            }
            saving = false
        }
    }
}

// MARK: Requests (the cards action)

struct RequestsScreen: View {
    @Environment(WatchModel.self) private var model
    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                if model.requests.isEmpty {
                    Text(L10n.Watch.noRequests).font(WatchFont.meta).foregroundStyle(WatchColor.muted)
                }
                ForEach(model.requests, id: \.id) { request in
                    VStack(spacing: 6) {
                        Text(request.name).font(WatchFont.name)
                        if let via = request.via { Text(via).font(WatchFont.small).foregroundStyle(WatchColor.muted) }
                        HStack {
                            Button(L10n.Watch.decline) { Task { await model.answer(request, accept: false) } }
                            Button(L10n.Watch.accept) { Task { await model.answer(request, accept: true) } }.tint(WatchColor.accent)
                        }
                    }
                    .foregroundStyle(WatchColor.ink).padding(8).watchCard()
                }
            }
        }
        .backHeader(model.tab.title)
    }
}

// MARK: Filter and + per section

struct FilterScreen: View {
    @Environment(WatchModel.self) private var model
    let tab: WatchTab

    /// "Search people", "Search posts", … (the section's own words, not a lowercased title).
    private var searchPrompt: String {
        switch tab {
        case .people: L10n.Watch.searchPeople
        case .posts: L10n.Watch.searchPosts
        case .events: L10n.Watch.searchEvents
        case .spaces: L10n.Watch.searchSpaces
        case .chats: L10n.Watch.searchChats
        case .search: L10n.Watch.searchSocialHub
        }
    }

    var body: some View {
        @Bindable var model = model
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                TextFieldLink(prompt: Text(searchPrompt)) {
                    Label(model.searches[tab].flatMap { $0.isEmpty ? nil : $0 } ?? searchPrompt, systemImage: "magnifyingglass")
                        .font(WatchFont.body).frame(maxWidth: .infinity, minHeight: 38, alignment: .leading).padding(.horizontal, 10).watchCard()
                } onSubmit: { model.searches[tab] = $0 }
                switch tab {
                case .people:
                    WatchPeopleFilters()
                case .posts:
                    heading(L10n.Watch.view)
                    choice(L10n.Watch.list, !model.postsGrid) { model.postsGrid = false }
                    choice(L10n.Watch.grid, model.postsGrid) { model.postsGrid = true }
                    heading(L10n.Watch.sort)
                    ForEach(Sorts.options(for: .posts), id: \.id) { option in choice(option.label, model.postSort == option.id) { model.postSort = option.id } }
                    heading(L10n.Watch.showPostsFrom)
                    ForEach(PostFilter.allCases, id: \.self) { item in choice(item.label, model.postFilter == item) { model.postFilter = item } }
                    heading(L10n.Watch.sharedWith)
                    ForEach(PostAudienceFilter.allCases, id: \.self) { item in choice(item.label, model.postAudience == item) { model.postAudience = item } }
                    Toggle(L10n.Watch.hideAiImages, isOn: $model.hideAiMedia).font(WatchFont.body)
                case .events:
                    heading(L10n.Watch.sort)
                    ForEach(Sorts.options(for: .events), id: \.id) { option in
                        choice(option.label, model.eventSort == option.id) { model.eventSort = option.id }
                    }
                    Toggle(L10n.Watch.goingOnly, isOn: $model.goingOnly).font(WatchFont.body)
                case .spaces:
                    heading(L10n.Watch.sort)
                    ForEach(Sorts.options(for: .spaces), id: \.id) { option in
                        choice(option.label, model.spaceSort == option.id) { model.spaceSort = option.id }
                    }
                    Toggle(L10n.Watch.savedOnly, isOn: $model.savedOnly).font(WatchFont.body)
                case .chats:
                    ForEach(ChatFilter.Who.allCases, id: \.self) { who in
                        choice(who.label, model.chatFilter.who == who) { model.chatFilter.who = who }
                    }
                    Toggle(L10n.Watch.unreadOnly, isOn: $model.chatFilter.unread).font(WatchFont.body)
                case .search:
                    EmptyView()
                }
            }
            .foregroundStyle(WatchColor.ink)
        }
        .backHeader(tab.title)
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(WatchFont.lexend(12, .bold)).foregroundStyle(WatchColor.muted).padding(.top, 4).accessibilityAddTraits(.isHeader)
    }

    private func choice(_ title: String, _ selected: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).font(WatchFont.body)
                Spacer()
                if selected { Image(systemName: "checkmark").foregroundStyle(WatchColor.accent) }
            }
            .padding(.horizontal, 10).frame(minHeight: 38).watchCard(selected ? WatchColor.accentSoft : WatchColor.surface)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("watch-filter-\(title)")
    }
}

struct ComposeScreen: View {
    let tab: WatchTab
    var body: some View {
        switch tab {
        case .posts: PostComposer()
        case .events, .spaces: EmptyView()
        case .chats: NewChatScreen()
        default: AddContactScreen()
        }
    }
}

// MARK: Your own profile (the picture next to Share in the switcher)

/// Your profile as iOS shows it at the top of Profile: picture, name and username, a little about
/// you, Share your profile, and your posts.
struct OwnProfileScreen: View {
    @Environment(WatchModel.self) private var model

    var body: some View {
        let me = model.me
        ScrollView {
            VStack(spacing: 10) {
                ZStack(alignment: .top) {
                    CurvedHeader(height: 54)
                    WatchAvatar(person: me, size: 96)
                        .overlay(alignment: .bottomTrailing) { if me.verified != nil { VerifiedBadge().offset(x: 6, y: 4) } }
                        .padding(.top, 2)
                }
                Text(DisplayName.privateName(me)).font(WatchFont.lexend(20, .bold)).foregroundStyle(WatchColor.ink)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .accessibilityIdentifier("watch-own-name")
                if !me.handle.isEmpty {
                    Text(verbatim: "@\(me.handle.trimmingCharacters(in: CharacterSet(charactersIn: "@")))") // i18n-ignore: handle
                        .font(WatchFont.meta).foregroundStyle(WatchColor.muted)
                }
                if !me.about.isEmpty {
                    Text(me.about).font(WatchFont.lexend(13, .medium)).foregroundStyle(WatchColor.ink).multilineTextAlignment(.center)
                }
                PrimaryButton(title: L10n.Watch.a11yShareProfile, filled: false, identifier: "watch-own-share") { model.path.append(.share) }
                let posts = model.posts(by: model.state.me.id)
                if posts.isEmpty {
                    Text(L10n.Watch.notPostedYet).font(WatchFont.meta).foregroundStyle(WatchColor.muted)
                }
                ForEach(posts) { PostCard(post: $0) }
            }
        }
        .ignoresSafeArea(edges: .top)
        .backHeader(model.tab.title)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("watch-own-profile-screen")
    }
}
