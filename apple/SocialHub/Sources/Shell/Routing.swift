// Maps sections and routes to feature views. Each feature owns its folder under
// Sources/Features/<Feature>/ and the view types named here.
//
// Web counterparts: frontend/src/App.tsx (Screen), frontend/src/lib/panels.ts (context pane)
import SwiftUI
import SocialHubKit

struct SectionRoot: View {
    let section: AppSection
    var body: some View {
        switch section {
        case .home: HomeScreen()
        case .people: PeopleScreen()
        case .posts: PostsScreen()
        case .events: EventsScreen()
        case .spaces: SpacesScreen()
        case .chats: ChatsScreen()
        case .addContact: AddContactScreen()
        case .profile: OwnProfileScreen()
        }
    }
}

struct RouteView: View {
    let route: Route
    var body: some View {
        switch route {
        case .person(let id): PersonProfileScreen(personId: id)
        case .chat(let id): ChatScreen(conversationId: id)
        case .event(let id): EventDetailScreen(eventId: id)
        case .space(let id): SpaceDetailScreen(spaceId: id)
        case .post(let id): PostDetailScreen(postId: id)
        case .ownPost(let destination): ProfilePage(personId: "me", destination: destination)
        case .project(let id): ProjectDetailScreen(projectId: id)
        case .shareProfile: ShareProfileScreen()
        case .contact(let id): ContactDetailScreen(contactId: id)
        }
    }
}

private struct SectionTopRequestKey: EnvironmentKey {
    static let defaultValue = 0
}

extension EnvironmentValues {
    var sectionTopRequest: Int {
        get { self[SectionTopRequestKey.self] }
        set { self[SectionTopRequestKey.self] = newValue }
    }
}

private struct SectionScrollToTop: ViewModifier {
    @Environment(\.sectionTopRequest) private var request
    @Environment(\.reducedMotion) private var reduced
    @State private var position = ScrollPosition()

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onChange(of: request) {
                withAnimation(reduced ? nil : Motion.page) { position.scrollTo(edge: .top) }
            }
    }
}

extension View {
    func scrollsToTopOnTabReselection() -> some View {
        modifier(SectionScrollToTop())
    }
}

/// Standard scrolling section page: keeps clear of the top bar and the bottom chrome, 15pt
/// side gutters (24pt in the wide list column), centred to 954pt on wide screens.
struct SectionScroll<Content: View>: View {
    @Environment(\.shellMetrics) private var metrics
    @Environment(\.sectionViewOptionsScroll) private var collapseViewOptions
    @Environment(\.reducedMotion) private var reduced
    var identifier: String
    var topGap: CGFloat = 22
    var collectionMaxWidth: CGFloat? = nil
    var fullWidthHeader: AnyView? = nil
    /// Pulling past the top (instead of pull to refresh): the distance while pulling, and a
    /// release beyond `pullThreshold` (People: "Shown around …", people-location.md).
    var pullChanged: ((CGFloat) -> Void)? = nil
    var onPull: (() -> Void)? = nil
    var pullThreshold: CGFloat = 72
    /// Side space of a collection, where it isn't today's.
    var gutter: CGFloat? = nil
    @State private var pullDistance: CGFloat = 0
    @ViewBuilder var content: () -> Content

    var body: some View {
        let normalInset: CGFloat = metrics.contentWidth <= AppShell.listColumn && metrics.contentWidth > 402 ? 24 : 15
        let sharedCollection = collectionMaxWidth != nil
        let inset = gutter ?? (sharedCollection ? (metrics.split ? CollectionLayout.splitGutter : CollectionLayout.gutter) : normalInset)
        ScrollView {
            VStack(spacing: 0) {
                fullWidthHeader
                content()
                    .frame(maxWidth: collectionMaxWidth ?? .infinity)
                    .animation(reduced ? nil : Motion.small, value: collectionMaxWidth)
                    .padding(.horizontal, inset)
                    .frame(maxWidth: sharedCollection || !metrics.wide ? .infinity : 954)
                    .frame(maxWidth: .infinity)
                    .padding(.top, (fullWidthHeader == nil ? metrics.topInset : 0) + topGap)
            }
            .padding(.bottom, metrics.bottomInset)
        }
        .scrollsToTopOnTabReselection()
        .collapsesViewOptions(onCollapse: collapseViewOptions)
        .scrollIndicators(.hidden)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            max(0, -(geometry.contentOffset.y + geometry.contentInsets.top))
        } action: { _, pull in
            guard onPull != nil, pull != pullDistance else { return }
            pullDistance = pull
            pullChanged?(pull)
        }
        .onScrollPhaseChange { old, new in
            // Released (or the bounce began) while pulled far enough.
            if old == .interacting, new != .interacting, pullDistance >= pullThreshold { onPull?() }
        }
        .accessibilityIdentifier(identifier)
    }

}
