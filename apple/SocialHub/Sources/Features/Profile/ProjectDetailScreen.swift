// Web counterpart: frontend/src/lib/components/ProjectDetail.tsx and ProjectDetail.css.
import SwiftUI
import SocialHubKit

struct ProjectDetailScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let projectId: String

    var body: some View {
        GatheringDetailPage(identifier: "project-detail", breadcrumb: "Projects") {
            if let project = model.state.projects.first(where: { $0.id == projectId }) {
                detail(project)
                    .frame(maxWidth: 700)
            } else {
                GatheringMissing(text: "This project is no longer in the demo.")
            }
        }
    }

    private func detail(_ project: Project) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(spacing: 16) {
                GatheringHero(image: project.image, title: project.title, placeholderKey: "project/\(project.id)")
                Text(project.title)
                    .font(.lexend(24, .bold))
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                followButton(project.following == true)
            }
            Text(project.description)
                .font(.lexend(16))
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
            if model.space(project.spaceId) != nil {
                Button { open(.space(project.spaceId)) } label: {
                    Text("Explore the project’s space")
                        .font(.lexend(16, .bold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background(theme.surfaceSoft, in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("project-space")
            }
            FamiliarPeople(title: "People making together", personIds: project.memberIds,
                           empty: "No project members yet.")
            relatedPosts(project.postIds ?? [])
            relatedEvents(project.eventIds ?? [])
        }
        .foregroundStyle(theme.ink)
    }

    private func followButton(_ following: Bool) -> some View {
        Button {
            if let index = model.state.projects.firstIndex(where: { $0.id == projectId }) {
                model.state.projects[index].following = !following
            }
        } label: {
            Text(following ? "Following project" : "Follow project")
                .font(.lexend(16, .bold))
                .foregroundStyle(following ? theme.inverse : theme.accent)
                .frame(maxWidth: 250, minHeight: 60)
                .background(Capsule().fill(following ? theme.accent : theme.accentSoft))
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(following ? .isSelected : [])
        .accessibilityIdentifier("project-follow")
    }

    private func relatedPosts(_ ids: [String]) -> some View {
        let posts = ids.compactMap { model.postById($0) }.filter { post in
            guard let author = model.person(post.authorId) else { return false }
            return PostCircles.canViewPost(post, author: author, own: author.id == model.state.me.id)
        }
        return VStack(alignment: .leading, spacing: 12) {
            heading("Related posts")
            if posts.isEmpty {
                emptyText("No related posts to show yet.")
            }
            ForEach(posts) { post in
                Button { open(.post(post.id)) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(model.person(post.authorId)?.name ?? "")
                            .font(.lexend(16, .bold))
                        Text(post.text)
                            .font(.lexend(14))
                            .foregroundStyle(theme.muted)
                            .lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(theme.surfaceSoft, in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("project-post-\(post.id)")
            }
        }
    }

    private func relatedEvents(_ ids: [String]) -> some View {
        let events = ids.compactMap { model.event($0) }
        return VStack(alignment: .leading, spacing: 12) {
            heading("Related events")
            if events.isEmpty {
                emptyText("No related events to show yet.")
            }
            ForEach(events) { event in
                Button { open(.event(event.id)) } label: {
                    GatheringCard(card: model.gatheringCard(event))
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("View \(event.title)")
                .onPinchOpen { open(.event(event.id)) }
                .accessibilityIdentifier("project-event-\(event.id)")
            }
        }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.lexend(16, .bold)).accessibilityAddTraits(.isHeader)
    }

    private func emptyText(_ message: String) -> some View {
        Text(message).font(.lexend(14)).foregroundStyle(theme.muted)
    }

    private func open(_ route: Route) {
        animate(reduced, Motion.page(reduced:)) { model.push(route) }
    }
}
