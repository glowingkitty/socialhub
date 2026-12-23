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
    @State private var loadingUpdates = false
    @State private var confirming = false
    @State private var mediaPost: Post?
    @State private var attachmentIndex = 0
    /// Live accounts: a project opened from a link or a notice is fetched by id (web
    /// ProjectDetail `lookup`).
    @State private var lookup: Lookup = .idle

    enum Lookup { case idle, loading, missing }

    var body: some View {
        GatheringDetailPage(identifier: "project-detail", breadcrumb: L10n.Events.projects) {
            if let project = model.project(projectId) {
                detail(project)
                    .frame(maxWidth: 700)
            } else if lookup == .loading {
                GatheringMissing(text: L10n.Events.projectLoading)
            } else {
                GatheringMissing(text: L10n.Events.projectUnavailable)
            }
        }
        .task(id: projectId) {
            guard model.project(projectId) == nil, model.liveItems != nil else { return }
            lookup = .loading
            lookup = await model.loadProject(projectId) ? .idle : .missing
        }
    }

    private func open(_ mention: ChatMention) {
        Haptics.tap()
        animate(reduced, Motion.page(reduced:)) {
            switch mention.kind {
            case .space: model.push(.space(mention.id))
            case .event: model.push(.event(mention.id))
            case .project: model.push(.project(mention.id))
            }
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
                    GatheringHero(image: project.image, title: project.title, placeholderKey: "project/\(project.id)") // i18n-ignore: no words (ids, values or translated parts)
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
            // The space or event it happens at links to that page (PA-34: for met and close-friends
            // projects it came out of the sealed body on this device). An event shows its own space.
            if let place = ProjectPlace.linked(project, resolve: { id in model.event(id).map { ChatMentions.mention($0) } }) {
                MentionCard(mention: place, onOpen: open)
                    .accessibilityIdentifier("project-place")
            }
            if project.body?.startsAt != nil || (project.body?.space == nil && project.body?.event == nil && project.body?.location != nil) {
                GatheringInfoLine(text: ProjectPlace.infoLine(project))
            }
            MentionText(text: project.description, mentions: (project.body?.mentions ?? []).map(\.mention), onOpen: open)
                .font(.lexend(16))
                .lineSpacing(5)
                .fixedSize(horizontal: false, vertical: true)
            InterestChipsView(items: (project.interests ?? []).map { VisibleInterest(key: $0, isPrivate: false) },
                              mine: model.myInterestKeys)
            updateGallery(project)
            if model.liveHasOlderPosts {
                ItemButton(title: loadingUpdates ? L10n.Events.loadingOlder : L10n.Events.olderUpdates,
                           identifier: "project-older-updates") {
                    loadingUpdates = true
                    Task {
                        defer { loadingUpdates = false }
                        do { try await model.loadOlderLivePosts() }
                        catch { model.notify(L10n.Events.olderUnavailable) }
                    }
                }
                .disabled(loadingUpdates)
            }
            if media.count > 1 {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(media.dropFirst()) { item in
                            LocalPostImage(attachment: item, thumbnail: true)
                                .frame(width: 110, height: 110)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                .accessibilityLabel(item.isVideo ? L10n.Events.video : L10n.Events.photo)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(L10n.Events.photosAndVideos)
            }
            if let links = project.links, !links.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(links, id: \.url) { link in
                        if let url = URL(string: link.url) {
                            Link(destination: url) {
                                Text(verbatim: "\(link.label ?? ItemLinks.host(link.url) ?? link.url) \u{2197}\u{FE0E}") // i18n-ignore: link text people wrote
                                    .font(.lexend(16, .bold)).underline().foregroundStyle(theme.accent)
                            }
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(L10n.Events.links)
                .accessibilityIdentifier("project-links")
            }
            if real { actions(project) }
            if !real {
            if model.space(project.spaceId) != nil {
                Button { open(.space(project.spaceId)) } label: {
                    Text(L10n.Events.exploreSpace)
                        .font(.lexend(16, .bold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .background(theme.surfaceSoft, in: RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("project-space")
            }
            FamiliarPeople(title: L10n.Events.peopleMaking, personIds: project.memberIds,
                           empty: L10n.Events.noMembers)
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
                    ItemButton(title: L10n.Events.editProject, identifier: "project-edit") { model.itemSheet = .project(project) }
                    ItemButton(title: L10n.Events.deleteProject, kind: .danger, identifier: "project-delete") { confirming = true }
                } else {
                    ItemButton(title: L10n.Events.reportProject, identifier: "project-report") {
                        model.itemSheet = .report(kind: "project", id: project.id, encrypted: project.audience != .everyone)
                    }
                }
            }
            if confirming {
                VStack(alignment: .leading, spacing: 10) {
                    Text(ItemCopy.deleteProjectQuestion).font(.lexend(15))
                    HStack(spacing: 10) {
                        ItemButton(title: L10n.Events.keepIt, kind: .plain, identifier: "project-delete-keep") { confirming = false }
                        ItemButton(title: L10n.Common.delete, kind: .danger, identifier: "project-delete-confirm") { delete(project) }
                    }
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
                .accessibilityElement(children: .contain)
                .accessibilityLabel(L10n.Events.deleteProjectTitle)
                .accessibilityIdentifier("project-delete-dialog")
            }
        }
    }

    private func delete(_ project: Project) {
        confirming = false
        Task {
            do {
                try await model.deleteProject(project.id)
                model.notify(L10n.Events.projectDeleted)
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
            Text(following ? L10n.Events.followingProject : L10n.Events.followProject)
                .font(.lexend(16, .bold))
                .foregroundStyle(following ? theme.inverse : theme.accent)
                .frame(maxWidth: 250, minHeight: 60)
                .background(Capsule().fill(following ? theme.accent : theme.accentSoft))
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(following ? .isSelected : [])
        .accessibilityIdentifier("project-follow")
    }

    @ViewBuilder private func updateGallery(_ project: Project) -> some View {
        let posts = model.state.posts.filter { post in
            guard post.status == nil || post.status == "published" else { return false }
            let links = SharedPostLink.gatheringReferences(in: post.text).links
            return project.postIds?.contains(post.id) == true || ChatMentions.namesProject(project.title, in: post.text) || links.contains { url in
                guard let target = SharedPostLink.gathering(from: url) else { return false }
                return target.kind == "project" && target.id == project.id
            }
        }.filter { post in
            guard let author = model.person(post.authorId) else { return false }
            return PostCircles.canViewPost(post, author: author, own: author.id == model.state.me.id)
        }.sorted { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) }
        if posts.contains(where: { post in
            post.attachments?.contains(where: { $0.document == nil }) == true ||
                (post.attachments?.isEmpty != false && (post.image != nil || post.video != nil))
        }) {
            ItemHeading(text: L10n.Events.projectUpdates)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 95), spacing: 8)], spacing: 8) {
                ForEach(posts) { post in
                    let attachments = post.attachments ?? []
                    let indices = attachments.indices.filter { attachments[$0].document == nil }
                    let legacyMedia = attachments.isEmpty && (post.image != nil || post.video != nil)
                    ForEach(legacyMedia ? [0] : indices, id: \.self) { index in
                        let attachment = post.attachments?.indices.contains(index) == true ? post.attachments?[index] : nil
                        Button {
                            attachmentIndex = index
                            mediaPost = post
                        } label: {
                            Color.clear.aspectRatio(1, contentMode: .fit)
                                .overlay {
                                    if let attachment { LocalPostImage(attachment: attachment, part: .feed, contentMode: .fill) }
                                    else { WebPhoto(path: post.image ?? post.video, contentMode: .fill, placeholderKey: "post/\(post.id)") }
                                    if attachment?.isVideo == true || post.video != nil {
                                        Image(systemName: "play.fill").foregroundStyle(.white).shadow(radius: 3)
                                    }
                                }
                                .clipShape(RoundedRectangle(cornerRadius: 9))
                        }
                        .buttonStyle(.pressableFlat)
                        .accessibilityLabel(attachment?.isVideo == true || post.video != nil ? L10n.Events.openUpdateVideo : L10n.Events.openUpdatePhoto)
                    }
                }
            }
            .accessibilityIdentifier("project-update-gallery")
            .postViewerPresentation(isPresented: Binding(get: { mediaPost != nil }, set: { if !$0 { mediaPost = nil } })) {
                if let mediaPost {
                    PostMediaViewer(posts: [mediaPost], initialIndex: 0, close: { self.mediaPost = nil },
                                    openingAttachment: attachmentIndex)
                }
            }
        }
    }

    private func relatedPosts(_ ids: [String]) -> some View {
        let posts = ids.compactMap { model.postById($0) }.filter { post in
            guard let author = model.person(post.authorId) else { return false }
            return PostCircles.canViewPost(post, author: author, own: author.id == model.state.me.id)
        }
        return VStack(alignment: .leading, spacing: 12) {
            heading(L10n.Events.relatedPosts)
            if posts.isEmpty {
                emptyText(L10n.Events.noRelatedPosts)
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
            heading(L10n.Events.relatedEvents)
            if events.isEmpty {
                emptyText(L10n.Events.noRelatedEvents)
            }
            ForEach(events) { event in
                Button { open(.event(event.id)) } label: {
                    GatheringCard(card: model.gatheringCard(event))
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(L10n.Events.viewTitle(title: event.title))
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
