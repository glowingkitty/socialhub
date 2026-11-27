// What each profile tab shows: Posts (the shared media grid, list or map), About me
// (bio, interests, where they're from, contact methods once you've met, your own private ways
// to reach them ("Only visible to you"), and the Home address / We met here cards), We both
// have met ("Familiar faces": real mutual connections only), Events and Projects.
//
// Web counterparts: frontend/src/lib/pages/ProfilePage.tsx (tab panels),
// ProfilePage.css, frontend/src/lib/components/ProfileCards.tsx, ProfileCards.css,
// frontend/src/lib/components/PrivateMessengers.tsx, frontend/src/lib/mutual.ts,
// ProfileCard.tsx/.css (familiar faces), GatheringCard.tsx (events), ProjectCard.tsx/.css
import SwiftUI
import MapKit
import SocialHubKit

struct ProfileTabContent: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let person: Person
    let own: Bool
    let tab: ProfileTab
    let wide: Bool
    let views: ProfileViews
    let gridColumns: Int
    let largeEvents: Bool
    let eventColumns: Int
    let mapHeight: CGFloat
    let openMapPosts: ([String]) -> Void
    let expandEventsMap: () -> Void
    let destination: OwnPostDestination?
    let openProject: (String) -> Void

    var body: some View {
        Group {
            switch tab {
            case .posts: posts
            case .aboutMe: ProfileAboutMe(person: person, own: own)
            case .bothMet: familiar
            case .events: events
            case .projects: projects
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
        // Live: this person's posts page joins the feed's posts (web ProfilePage `authorPosts`).
        .task(id: "\(person.id)-\(model.state.posts.count)") { await model.loadAuthorPosts(person.id) }
    }

    // MARK: Posts

    @ViewBuilder private var posts: some View {
        let items = ProfileInfo.posts(of: person, in: model.profilePosts(person.id), own: own)
        let query = views.postsSearch.trimmingCharacters(in: .whitespacesAndNewlines)
        let filtered = destination != nil ? items : items.filter {
            (views.postsAudience == .all || $0.audience == views.postsAudience.rawValue)
                && SearchText.matchesPost(query, post: $0, author: person.name)
        }
        let visibleItems = views.postsGrid ? filtered.filter(PostsMediaGrid.hasMedia) : filtered
        let groups = views.postsSort == .newest
            ? ListGrouper.groupByNewest(visibleItems, dateOf: { $0.createdAt ?? ListGrouper.postDate($0.time) })
            : ListGrouper.flatList(visibleItems)
        let gallery = groups.flatMap(\.items).filter(PostsMediaGrid.hasMedia)
        ZStack(alignment: .topLeading) {
            if let destination, !items.contains(where: { $0.id == destination.id }) {
                emptyLine("This post isn’t available on this device.")
            } else if !items.isEmpty && views.postsMap {
                let pins = PostPin.pins(filtered) { _ in person }
                if pins.isEmpty {
                    emptyLine("No located posts match your search and filters.")
                        .accessibilityIdentifier("profile-posts-map-empty")
                } else {
                    PostsMap(pins: pins, center: nil, embedded: true, open: openMapPosts)
                        .frame(height: mapHeight)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .accessibilityIdentifier("profile-posts-map")
                        .transition(postsViewTransition(reduced: reduced))
                }
            } else if items.isEmpty {
                emptyPosts
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    if groups.isEmpty {
                        emptyLine(views.postsGrid ? "No media posts match your filters." : "No posts match your search and filters.")
                    } else {
                        ForEach(Array(groups.enumerated()), id: \.element.id) { entry in
                            PostsGroupContent(heading: entry.element.heading, posts: entry.element.items, first: entry.offset == 0,
                                              gridColumns: views.postsGrid ? gridColumns : nil, gallery: gallery, destination: destination)
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier(views.postsGrid ? "profile-posts-grid" : "profile-posts-list")
                .id(views.postsGrid)
                .transition(postsViewTransition(reduced: reduced))
            }
        }
        .animation(Motion.small(reduced: reduced), value: views.postsMap)
        .animation(Motion.small(reduced: reduced), value: views.postsGrid)
    }

    private var emptyPosts: some View {
        ProfilePanel {
            Text(own ? "Your next story starts here." : "\(ProfileInfo.firstName(person.name)) hasn’t shared a post yet.")
                .font(.lexend(20, .bold))
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text(own ? "Share a thought, a photo, or an invitation with your community."
                     : "Come back another time, or start a conversation.")
                .font(.lexend(16))
                .foregroundStyle(theme.muted)
                .lineSpacing(9)

        }
        .accessibilityIdentifier("profile-posts-empty")
    }

    // MARK: We both have met

    private var familiar: some View {
        let people = model.mutualConnections(of: person)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 14), count: wide ? 3 : 2)
        return VStack(alignment: .leading, spacing: 0) {
            Text("Familiar faces")
                .font(.lexend(20, .bold))
                .foregroundStyle(theme.ink)
                .padding(.top, 12).padding(.bottom, 24)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, spacing: 14) {
                ForEach(people) { face in
                    ProfileFaceCard(person: face) {
                        animate(reduced, Motion.page(reduced:)) { model.push(.person(face.id)) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Events and projects

    @ViewBuilder private var events: some View {
        let items = ProfileInfo.events(of: person, in: model.state.events, own: own)
        let events = Gatherings.filterEvents(items, search: views.eventsSearch, goingOnly: views.eventsGoing, hostName: { model.person($0)?.name })
        let groups = Gatherings.eventGroups(events, sort: views.eventsSort, grouper: model.grouper, here: model.here,
                                            pointOf: { model.point(of: $0) })
        let results = GatheringResults(kind: .event, places: model.mapPlaces(events),
                                       groups: makeGatheringGroups(groups, card: { model.gatheringCard($0) }),
                                       emptyText: views.eventsGoing ? "You haven’t joined any matching events yet." : "No events match your search.",
                                       center: model.hereCenter, large: largeEvents, cardColumns: eventColumns,
                                       onSelect: { id in
                                           animate(reduced, Motion.page(reduced:)) { model.push(.event(id)) }
                                       },
                                       onExpand: {
                                           animate(reduced, Motion.page(reduced:), expandEventsMap)
                                       })
        Group {
            if !items.isEmpty && views.eventsMap {
                results.fullMap
                    .frame(height: mapHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                    .accessibilityIdentifier("profile-events-map")
            } else {
                results.list(embedded: true, showMap: !items.isEmpty)
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("profile-events-list")
            }
        }
        .transition(postsViewTransition(reduced: reduced))
        .animation(Motion.page(reduced: reduced), value: views.eventsMap)
    }

    @ViewBuilder private var projects: some View {
        let items = ProfileInfo.projects(of: person.id, in: model.state.projects)
        VStack(spacing: 18) {
            ForEach(items) { project in
                ProfileProjectCard(project: project) { openProject(project.id) }
            }
            if items.isEmpty { emptyLine("No shared projects to show yet.") }
        }
    }

    private func emptyLine(_ text: String) -> some View {
        Text(text)
            .font(.lexend(16))
            .foregroundStyle(theme.muted)
            .multilineTextAlignment(.center)
            .padding(.vertical, 44).padding(.horizontal, 20)
            .frame(maxWidth: .infinity)
    }
}

// MARK: About me

struct ProfileAboutMe: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let person: Person
    let own: Bool
    @State private var channel = ""
    static let channels = ["Chat", "Phone", "Signal", "Instagram"]

    var body: some View {
        VStack(spacing: 18) {
            ProfilePanel {
                Text("A little about \(own ? "me" : ProfileInfo.firstName(person.name))")
                    .font(.lexend(20, .bold))
                    .accessibilityAddTraits(.isHeader)
                Text(person.about).font(.lexend(16))
                ProfileFlowLayout(spacing: 10) {
                    ForEach(person.interests, id: \.self) { interest in
                        Text(interest)
                            .font(.lexend(12))
                            .foregroundStyle(theme.accent)
                            .padding(.vertical, 7).padding(.horizontal, 12)
                            .background(Capsule().fill(theme.accentSoft))
                    }
                }
                Rectangle().fill(theme.line).frame(height: 1)
                Text(ProfileInfo.fromLine(person))
                    .font(.lexend(16)).foregroundStyle(theme.muted).lineSpacing(9)
                if person.connected || own {
                    contactMethods
                } else {
                    Text("Personal contact details are shared after a meeting request is accepted.")
                        .font(.lexend(16)).foregroundStyle(theme.muted).lineSpacing(9)
                }
            }
            .foregroundStyle(theme.ink)
            // Your own ways to reach them: only visible to you, apart from what they shared.
            if !own && CircleOrder.isMet(person) {
                PrivateMessengersView(person: person)
                    .frame(maxWidth: 400)
                    .frame(maxWidth: .infinity)
            }
            if !own && (ProfileInfo.metAt(person) != nil || (person.isCloseFriend && person.homeAddress != nil)) {
                ProfileCardsView(person: person)
            }
        }
    }

    @ViewBuilder private var contactMethods: some View {
        HStack(spacing: 0) {
            ForEach(Self.channels.indices, id: \.self) { index in
                let name = Self.channels[index]
                if index > 0 { Spacer(minLength: 8) }
                Button {
                    if name == "Chat" {
                        animate(reduced, Motion.page(reduced:)) { model.profileMessage(person.id) }
                    } else {
                        channel = channel == name ? "" : name
                    }
                } label: {
                    Text(name)
                        .font(.lexend(12))
                        .foregroundStyle(theme.ink)
                        .padding(.vertical, 10).padding(.horizontal, 14)
                        .background(Capsule().fill(theme.accentSoft))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("profile-contact-\(name)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Profile contact methods")
        if !channel.isEmpty {
            Text(channelValue)
                .font(.lexend(16))
                .accessibilityAddTraits(.updatesFrequently)
        }
        Text(own ? "✓ Shared contact in this demo" : "✓ You have met · Shared by \(ProfileInfo.firstName(person.name)) in this demo")
            .font(.lexend(13.6))
            .foregroundStyle(theme.success)
        Text("Signal · @\(person.handle).01\nEmail · \(person.handle)@example.test")
            .font(.lexend(16))
    }

    private var channelValue: String {
        switch channel {
        case "Phone": "+49 30 5550 1234"
        case "Signal": "@\(person.handle).01"
        default: "@\(person.handle).makes"
        }
    }
}

/// Home address (close friends) and We met here cards with a small map.
struct ProfileCardsView: View {
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    static let metHereId = "profile-met-here"
    let person: Person

    var body: some View {
        VStack(spacing: 16) {
            if person.isCloseFriend, let address = person.homeAddress {
                box(title: "Home address") {
                    if let point = address.point {
                        ProfileMapPreview(point: point, label: nil, height: 150) {
                            open(label: address.label, point: point)
                        }
                        .accessibilityLabel("Open \(person.name)'s home address in Maps")
                    }
                    Button { open(label: address.label, point: address.point) } label: {
                        Text(address.label)
                            .font(.lexend(14))
                            .underline()
                            .foregroundStyle(theme.accent)
                            .multilineTextAlignment(.center)
                    }
                    .buttonStyle(.pressableFlat)
                }
            }
            if let place = CircleOrder.isMet(person) ? person.meetingPlace : nil {
                box(title: "We met here") {
                    if let point = place.point {
                        ProfileMapPreview(point: point, label: place.name, height: 190) {
                            let label = [place.name, place.address ?? "", place.city ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
                            open(label: label, point: point)
                        }
                        .accessibilityLabel("Open \(place.name) in Maps")
                    } else {
                        Text(place.name).font(.lexend(16, .semibold)).foregroundStyle(theme.ink)
                    }
                    let details = metDetails(place)
                    if !details.isEmpty {
                        Text(details).font(.lexend(14)).foregroundStyle(theme.muted).multilineTextAlignment(.center)
                    }
                }
                .metHereScrollTarget()
                .accessibilityIdentifier("profile-met-here")
            }
        }
        .frame(maxWidth: 400)
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }

    private func metDetails(_ place: MeetingPlace) -> String {
        var city = place.city ?? ""
        if let c = place.city, let country = place.country { city = "\(c), \(country)" }
        return [place.address ?? "", city].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func box<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(spacing: 12) {
            Text(title)
                .font(.lexend(16, .semibold))
                .foregroundStyle(theme.muted)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .padding(.vertical, 16).padding(.horizontal, 14)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        .accessibilityElement(children: .contain)
    }

    private func open(label: String, point: GeoPoint?) {
        var components = URLComponents(string: "https://maps.apple.com/")
        var items = [URLQueryItem(name: "q", value: label)]
        if let point { items.append(URLQueryItem(name: "ll", value: "\(point.latitude),\(point.longitude)")) }
        components?.queryItems = items
        if let url = components?.url { openURL(url) }
    }
}

extension View {
    /// The "You met at …" scroll target: a marker 124pt above the We met here card (web
    /// `scroll-margin-top: 124px`), so the card lands below the top bar and breadcrumb.
    func metHereScrollTarget() -> some View {
        overlay(alignment: .top) {
            Color.clear
                .frame(width: 1, height: 1)
                .alignmentGuide(.top) { _ in 124 }
                .id(ProfileCardsView.metHereId)
                .accessibilityHidden(true)
        }
    }
}

/// A small non-interactive map (zoom ≈ 14, the neighbourhood around the place); tap opens Maps.
struct ProfileMapPreview: View {
    @Environment(\.theme) private var theme
    let point: GeoPoint
    let label: String?
    var height: CGFloat = 180
    let action: () -> Void

    var body: some View {
        let centre = CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
        let camera = MapCameraPosition.region(MKCoordinateRegion(center: centre, latitudinalMeters: 1600, longitudinalMeters: 1600))
        Button(action: action) {
            Map(initialPosition: camera, interactionModes: []) {
                Marker(label ?? "", coordinate: centre)
                    .tint(theme.accent)
            }
            .themedMapSurface()
            .allowsHitTesting(false)
            .frame(height: height)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.pressableFlat)
    }
}

// MARK: Cards

/// Square photo card with the name at the bottom left (familiar faces).
struct ProfileFaceCard: View {
    @Environment(\.theme) private var theme
    let person: Person
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Color.clear
                .aspectRatio(1, contentMode: .fit)
                .overlay {
                    if person.cover.isEmpty { PersonPhotoFill(person: person) }
                    else { WebPhoto(path: person.cover, placeholderKey: "cover/\(person.id)") }
                }
                .overlay(LinearGradient(stops: [.init(color: .clear, location: 0.25),
                                                .init(color: Color.hex(0x171717, alpha: 0xaa), location: 1)],
                                        startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .bottomLeading) {
                    Text(person.name)
                        .font(.lexend(12, .bold))
                        .foregroundStyle(.white)
                        .shadow(color: .black, radius: 1.5, x: 0, y: 1)
                        .padding(10)
                }
                .background(theme.surfaceStrong)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("View \(person.name)'s profile")
        .accessibilityIdentifier("profile-face-\(person.id)")
    }
}

struct ProfileProjectCard: View {
    @Environment(\.theme) private var theme
    let project: Project
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                Color.clear
                    .aspectRatio(1.8, contentMode: .fit)
                    .overlay(WebPhoto(path: project.image, placeholderKey: "project/\(project.id)"))
                    .clipped()
                VStack(alignment: .leading, spacing: 9) {
                    Text(project.title).font(.lexend(20, .bold)).foregroundStyle(theme.ink)
                    Text("\(project.memberIds.count) people making together").font(.lexend(12)).foregroundStyle(theme.muted)
                    Text(project.description).font(.lexend(14)).foregroundStyle(theme.ink).lineSpacing(8)
                        .multilineTextAlignment(.leading)
                }
                .padding(20)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 23, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 23, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
            .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("View project \(project.title)")
        .accessibilityIdentifier("profile-project-\(project.id)")
    }
}

// MARK: Flow layout (interest pills)

struct ProfileFlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = arrange(subviews, width: width)
        let height = rows.last.map { $0.y + $0.height } ?? 0
        let used = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? used, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(subviews, width: bounds.width)
        for row in rows {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: bounds.minY + row.y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
        }
    }

    private struct Row { var indices: [Int] = []; var y: CGFloat = 0; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        var y: CGFloat = 0
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if needed > width, !current.indices.isEmpty {
                rows.append(current)
                y += current.height + spacing
                current = Row(y: y)
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}
