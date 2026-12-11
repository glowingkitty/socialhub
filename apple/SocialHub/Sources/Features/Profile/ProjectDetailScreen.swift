// The project page: cover photo or video (with the "AI generated" label), title, who can see it
// (real projects) or Follow (samples), description, more photos and videos, links (opened only
// when tapped), and for real projects Edit / Delete (own) or Report; samples keep their space,
// members, related posts and events.
//
// Web counterpart: frontend/src/lib/components/ProjectDetail.tsx and ProjectDetail.css.
import SwiftUI
import SocialHubKit

struct ProjectDetailScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let projectId: String
    @State private var confirming = false
    /// Live accounts: a project opened from a link or a notice is fetched by id (web
    /// ProjectDetail `lookup`).
    @State private var lookup: Lookup = .idle

    enum Lookup { case idle, loading, missing }

    var body: some View {
        GatheringDetailPage(identifier: "project-detail", breadcrumb: "Projects") {
            if let project = model.project(projectId) {
                detail(project)
                    .frame(maxWidth: 700)
            } else if lookup == .loading {
                GatheringMissing(text: "Loading the project…")
            } else {
                GatheringMissing(text: model.liveItems != nil
                    ? "This project isn’t available. It may have been deleted, or it isn’t shared with you."
                    : "This project is no longer in the demo.")
            }
        }
        .task(id: projectId) {
            guard model.project(projectId) == nil, model.liveItems != nil else { return }
            lookup = .loading
            lookup = await model.loadProject(projectId) ? .idle : .missing
        }
    }

    private func detail(_ project: Project) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            let media = (project.mediaCount ?? 0) > 0 ? model.itemAttachments(project.id) : []
            let real = project.body != nil
            VStack(spacing: 16) {
                if let first = media.first {
                    ZStack(alignment: .topTrailing) {
                        Color.clear.aspectRatio(1.6, contentMode: .fit)
                            .overlay(LocalPostImage(attachment: first, part: .feed))
                            .clipShape(RoundedRectangle(cornerRadius: 23, style: .continuous))
                        if project.ai == true { AiLabel().padding(8) }
                    }
                    .accessibilityIdentifier("project-cover")
                } else if !project.image.isEmpty {
                    GatheringHero(image: project.image, title: project.title, placeholderKey: "project/\(project.id)")
                }
                Text(project.title)
                    .font(.lexend(24, .bold))
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                if real {
                    ItemBadges(audience: project.audience, status: project.status)
                } else {
                    followButton(project.following == true)
                }
                GatheringShareButton(kind: "project", id: project.id, audience: project.audience ?? .everyone,
                                     authorId: project.ownerId, own: project.own == true || project.ownerId == model.state.me.id)
            }
            Text(project.description)
                .font(.lexend(16))
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
            if media.count > 1 {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(media.dropFirst()) { item in
                            LocalPostImage(attachment: item, thumbnail: true)
                                .frame(width: 110, height: 110)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .accessibilityLabel(item.isVideo ? "Video" : "Photo")
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Photos and videos")
            }
            if let links = project.links, !links.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(links, id: \.url) { link in
                        if let url = URL(string: link.url) {
                            Link(destination: url) {
                                Text("\(link.label ?? ItemLinks.host(link.url) ?? link.url) \u{2197}\u{FE0E}")
                                    .font(.lexend(16, .bold)).underline().foregroundStyle(theme.accent)
                            }
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Links")
                .accessibilityIdentifier("project-links")
            }
            if real { actions(project) }
            if !real {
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
        }
        .foregroundStyle(theme.ink)
    }

    private func actions(_ project: Project) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if project.own == true {
                    ItemButton(title: "Edit project", identifier: "project-edit") { model.itemSheet = .project(project) }
                    ItemButton(title: "Delete project", kind: .danger, identifier: "project-delete") { confirming = true }
                } else {
                    ItemButton(title: "Report project", identifier: "project-report") {
                        model.itemSheet = .report(kind: "project", id: project.id, encrypted: project.audience != .everyone)
                    }
                }
            }
            if confirming {
                VStack(alignment: .leading, spacing: 10) {
                    Text(ItemCopy.deleteProjectQuestion).font(.lexend(15))
                    HStack(spacing: 10) {
                        ItemButton(title: "Keep it", kind: .plain, identifier: "project-delete-keep") { confirming = false }
                        ItemButton(title: "Delete", kind: .danger, identifier: "project-delete-confirm") { delete(project) }
                    }
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Delete this project?")
                .accessibilityIdentifier("project-delete-dialog")
            }
        }
    }

    private func delete(_ project: Project) {
        confirming = false
        Task {
            do {
                try await model.deleteProject(project.id)
                model.notify("Project deleted.")
                animate(reduced, Motion.page(reduced:)) { model.pop() }
            } catch {
                model.notify(ItemCopy.error(error))
            }
        }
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
