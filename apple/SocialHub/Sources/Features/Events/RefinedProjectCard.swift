// A project in a list: its picture or the drawing for its tags, title, when and where or what it is
// about, who makes it and who can see it.
//
// Web counterpart: frontend/src/lib/components/ProjectCard.tsx (`REFINED`)
import SwiftUI
import SocialHubKit

struct RefinedProjectCard: View {
    @Environment(AppModel.self) private var model
    let project: Project
    let open: () -> Void

    var body: some View {
        let people = model.makers(of: project)
        let names = people.map(\.name)
        let line = ProjectFacts.people(names)
        let pictures = model.gatheringPictures(project)
        RefinedItemCard(title: project.title, meta: ProjectFacts.meta(project),
                        badges: pictures.own && project.ai == true ? [PostAI.label] : [],
                        faces: people.prefix(3).map { RefinedFace(id: $0.id, name: $0.name, avatar: $0.avatar) },
                        people: line.isEmpty ? nil : line, audience: AudienceKind(item: project.audience),
                        openLabel: ProjectFacts.spoken(project, names: names), identifier: "profile-project-\(project.id)", open: open) {
            GatheringPicture(pictures: pictures)
        }
    }
}

/// One below the other on a phone, beside each other where there is room.
struct RefinedProjectList: View {
    let projects: [Project]
    let open: (Project) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 16, alignment: .top)], spacing: 16) {
            ForEach(projects) { project in
                RefinedProjectCard(project: project) { open(project) }
            }
        }
    }
}

extension AppModel {
    /// Who makes it, as far as this device knows them.
    func makers(of project: Project) -> [Person] {
        ProjectFacts.peopleIds(project).compactMap { person($0) }
    }

    func gatheringPictures(_ project: Project) -> GatheringPictures {
        var images: [GatheringImage] = []
        if (project.mediaCount ?? 0) > 0 {
            if let cover = itemAttachments(project.id).first { images.append(.cover(cover)) }
        } else if !project.image.isEmpty, !DemoMediaMode.replaces(project.image) {
            images.append(.path(project.image))
        }
        return GatheringPictures(images: images, type: .of(category: "", interests: project.interests), own: !images.isEmpty)
    }

    /// Published posts that belong to it, as this account may see them, newest first.
    func updates(of project: Project) -> [Post] {
        let posts = state.posts.filter { post in
            let published = post.status == nil || post.status == "published"
            return published && !isFiller(post: post) && belongs(post, to: project) && mayView(post)
        }
        return posts.sorted { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) }
    }

    private func belongs(_ post: Post, to project: Project) -> Bool {
        if project.postIds?.contains(post.id) == true || ChatMentions.namesProject(project.title, in: post.text) { return true }
        return SharedPostLink.gatheringReferences(in: post.text).links.contains { url in
            guard let target = SharedPostLink.gathering(from: url) else { return false }
            return target.kind == "project" && target.id == project.id
        }
    }

    private func mayView(_ post: Post) -> Bool {
        guard let author = person(post.authorId) else { return false }
        return PostCircles.canViewPost(post, author: author, own: author.id == state.me.id)
    }
}
