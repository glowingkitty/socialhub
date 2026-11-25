// Search with a hardware keyboard. Web counterpart: frontend/src/lib/components/AppShell.tsx.
import SwiftUI
import SocialHubKit

extension AppModel {
    enum SearchScope: Hashable {
        case section(AppSection)
        case profile(String, ProfileTab)

        var label: String {
            switch self {
            case .section(let section): section.rawValue.capitalized
            case .profile(_, .events): "Events"
            case .profile: "Posts"
            }
        }
    }

    var searchScope: SearchScope? {
        let id: String
        if case .person(let personId)? = topRoute { id = personId }
        else if topRoute?.isOwnProfile == true || (topRoute == nil && section == .profile) { id = "me" }
        else {
            guard topRoute == nil, AppSection.tabs.contains(section) else { return nil }
            return .section(section)
        }

        guard let person = person(id) else { return nil }
        let tab: ProfileTab
        if case .ownPost? = topRoute { tab = .posts }
        else { tab = profileViews[id]?.tab ?? .posts }
        if tab == .posts && !ProfileInfo.posts(of: person, in: state.posts, own: id == "me").isEmpty {
            return .profile(id, tab)
        }
        if tab == .events && !ProfileInfo.events(of: person, in: state.events, own: id == "me").isEmpty {
            return .profile(id, tab)
        }
        return nil
    }

    func searchBinding(_ scope: SearchScope) -> Binding<String> {
        Binding(get: {
            switch scope {
            case .section(let section): self.searches[section] ?? ""
            case .profile(let id, let tab):
                tab == .posts ? self.profileViews[id]?.postsSearch ?? "" : self.profileViews[id]?.eventsSearch ?? ""
            }
        }, set: { value in
            switch scope {
            case .section(let section):
                self.searches[section] = value
            case .profile(let id, let tab):
                var views = self.profileViews[id] ?? ProfileViews(postsGrid: id != "me")
                if tab == .posts {
                    if id == "me", case .ownPost? = self.topRoute, !value.isEmpty {
                        views.tab = .posts
                        views.postsGrid = false
                        views.postsMap = false
                        self.clearOwnPostTarget()
                    }
                    views.postsSearch = value
                }
                else { views.eventsSearch = value }
                self.profileViews[id] = views
            }
        })
    }
}

struct SectionSearch: View {
    let scope: AppModel.SearchScope
    @Binding var query: String
    let close: () -> Void
    @State private var presented = true

    var body: some View {
        NavigationStack {
            HStack {
                Spacer()
                Button("Close search", action: close)
                    .buttonStyle(.pressable)
                    .keyboardShortcut(.cancelAction)
                    .accessibilityIdentifier("close-section-search")
            }
            .padding(.horizontal, 18)
            .searchable(text: $query, isPresented: $presented, prompt: Text("Search \(scope.label.lowercased())"))
        }
        .frame(height: 110)
        .accessibilityIdentifier("section-search")
        .onChange(of: presented) { _, active in if !active { close() } }
    }
}
