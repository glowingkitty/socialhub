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
        case .project(let id): ProjectDetailScreen(projectId: id)
        case .shareProfile: ShareProfileScreen()
        case .editProfile: EditProfileScreen()
        case .contact(let id): ContactDetailScreen(contactId: id)
        }
    }
}

/// Standard scrolling section page: keeps clear of the top bar and the bottom chrome, 15pt
/// side gutters (24pt in the wide list column), centred to 954pt on wide screens.
struct SectionScroll<Content: View>: View {
    @Environment(\.shellMetrics) private var metrics
    var identifier: String
    var topGap: CGFloat = 22
    /// Narrow column (web `.page-content.narrow`: max 700pt, e.g. the posts feed).
    var maxContentWidth: CGFloat? = nil
    var leadingRail: CGFloat? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            column
                .padding(.top, metrics.topInset + topGap)
                .padding(.bottom, metrics.bottomInset)
        }
        .scrollIndicators(.hidden)
        .accessibilityIdentifier(identifier)
    }

    @ViewBuilder private var column: some View {
        if let leadingRail, let maxContentWidth {
            let leading = max(leadingRail, (metrics.contentWidth - maxContentWidth) / 2)
            let width = min(maxContentWidth, max(0, metrics.contentWidth - leading - 14))
            content()
                .frame(width: width)
                .padding(.leading, leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            content()
                .frame(maxWidth: maxContentWidth ?? .infinity)
                .padding(.horizontal, metrics.contentWidth <= AppShell.listColumn && metrics.contentWidth > 402 ? 24 : 15)
                .frame(maxWidth: metrics.wide ? 954 : .infinity)
                .frame(maxWidth: .infinity)
        }
    }
}
