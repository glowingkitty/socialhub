// The "Projects" section of a space or event page (owner, 23 Dec 2026; privacy-architecture.md
// PA-34): public projects linked to it, plus met and close-friends projects this device can
// already read whose sealed body names it. A past event keeps its projects. Nothing about
// non-public projects is asked per place, and nothing is shown (no heading, count or placeholder)
// when there are none.
//
// Web counterpart: frontend/src/lib/components/ProjectsAtPlace.tsx.
import SwiftUI
import SocialHubKit

struct ProjectsAtPlaceSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced
    let kind: ChatMention.Kind
    let id: String
    @State private var projects: [Project] = []

    var body: some View {
        Group {
            if !projects.isEmpty {
                VStack(alignment: .leading, spacing: 16) {
                    SectionHeader(glyph: ActionGlyph.projects, title: L10n.Spaces.projectsTitle)
                    ForEach(projects) { project in
                        ProfileProjectCard(project: project) {
                            animate(reduced, Motion.page(reduced:)) { model.push(.project(project.id)) }
                        }
                        .accessibilityIdentifier("place-project-" + project.id)
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("place-projects")
            }
        }
        .task(id: kind.rawValue + ":" + id) {
            let found = await model.projects(at: kind, id: id)
            if !Task.isCancelled { projects = found }
        }
    }
}

extension AppModel {
    /// Projects linked to a space or event for its page: live accounts through the core (public
    /// list plus the on-device filter, PA-34), guests the public list only, the demo its own.
    func projects(at kind: ChatMention.Kind, id: String) async -> [Project] {
        if let live = liveItems { return (try? await live.projects(at: kind, id: id)) ?? [] }
        if guest.isLive {
            guard let value = try? await publicCatalog("projects?\(kind.rawValue)=\(id)") else { return [] }
            let listed = (value["posts"].array ?? []).compactMap { view -> Project? in
                guard case .object(var fields) = view else { return nil }
                fields["item"] = view["payload"]
                fields["author_id"] = view["author"]["id"]
                return ItemViews.project(.object(fields), ownId: nil, memberId: view["author"]["id"].text ?? "")
            }
            return ProjectsAt.list(kind, id: id, listed: listed, known: [])
        }
        // The demo: composed projects by their body, sample projects by their fixture space.
        return ProjectsAt.list(kind, id: id, listed: [], known: projects(of: "me"))
            + (kind == .space ? state.projects.filter { $0.spaceId == id } : [])
    }
}
