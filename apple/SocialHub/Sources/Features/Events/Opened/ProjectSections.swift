// The sections of an opened project: its posts, and About with tags, description, pictures, links and place.
//
// Web counterparts: frontend/src/lib/components/ProjectOpen.tsx, ProjectDetail.tsx (`galleryGrid`, `older`)
import AVKit
import SwiftUI
import SocialHubKit

struct ProjectPosts: View {
    @Environment(AppModel.self) private var model
    let posts: [Post]
    @State private var loading = false

    var body: some View {
        VStack(spacing: 18) {
            if posts.isEmpty { OpenedNote(text: L10n.Events.noRelatedPosts) }
            ForEach(posts) { post in PostCard(post: post) }
            if model.liveHasOlderPosts {
                RefinedSmallButton(title: loading ? L10n.Events.loadingOlder : L10n.Events.olderUpdates, identifier: "project-older-updates",
                                   action: loadOlder)
                    .disabled(loading)
            }
        }
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
    }

    private func loadOlder() {
        loading = true
        Task {
            defer { loading = false }
            do { try await model.loadOlderLivePosts() } catch { model.notify(L10n.Events.olderUnavailable) }
        }
    }
}

struct ProjectAbout: View {
    @Environment(AppModel.self) private var model
    let project: Project
    let own: Bool

    var body: some View {
        if let interests = project.interests, !interests.isEmpty {
            OpenedBlock(icon: .tag, title: L10n.Interests.tags) {
                InterestChipsView(items: interests.map { VisibleInterest(key: $0, isPrivate: false) }, mine: model.myInterestKeys)
            }
        }
        if !project.description.isEmpty {
            OpenedBlock(icon: .text, title: L10n.Events.fieldDescription) { OpenedText(text: project.description) }
        }
        media
        ProjectGallery(posts: model.updates(of: project))
        if let links = project.links, !links.isEmpty {
            OpenedBlock(icon: .link, title: L10n.Events.links) {
                VStack(spacing: 8) {
                    ForEach(links, id: \.url) { link in ProjectLinkRow(link: link) }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("project-links")
            }
        }
        place
        if project.body != nil && !own {
            RefinedSmallButton(title: L10n.Events.reportProject, identifier: "project-report") {
                model.itemSheet = .report(kind: "project", id: project.id, encrypted: project.audience != .everyone)
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private var media: some View {
        let more = (project.mediaCount ?? 0) > 1 ? Array(model.itemAttachments(project.id).dropFirst()) : []
        if !more.isEmpty {
            OpenedBlock(icon: .image, title: L10n.Events.photosAndVideos) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    ForEach(more) { item in
                        Color.clear.aspectRatio(1, contentMode: .fit)
                            .overlay { LocalPostImage(attachment: item, part: .feed) }
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                            .accessibilityElement()
                            .accessibilityLabel(item.isVideo ? L10n.Events.video : L10n.Events.photo)
                            .accessibilityAddTraits(.isImage)
                    }
                }
            }
        }
    }

    /// Its date and place; the samples have a space instead.
    @ViewBuilder private var place: some View {
        let detail = ProjectFacts.detail(project)
        let space = project.body == nil ? model.space(project.spaceId) : nil
        if detail != nil || space != nil {
            OpenedBlock(icon: .mapPin, title: detail == nil ? L10n.Places.kindPlace : L10n.Events.`where`) {
                if let detail { OpenedText(text: detail) }
                if let space { OpenedCards(sources: [.space(space)], wide: false) }
            }
        }
    }
}

private struct ProjectLinkRow: View {
    @Environment(\.theme) private var theme
    let link: ItemLink

    var body: some View {
        let shown = ProjectFacts.link(link)
        if let url = URL(string: link.url) {
            Link(destination: url) {
                HStack(spacing: 12) {
                    RefinedIcon(.globe, size: 21).foregroundStyle(theme.accent)
                        .frame(width: 44, height: 44)
                        .background(theme.accentSoft, in: Circle())
                    VStack(alignment: .leading, spacing: 1) {
                        Text(shown.title).font(RefinedText.bodyStrong).foregroundStyle(theme.ink)
                        if let site = shown.site { Text(site).font(RefinedText.small).foregroundStyle(theme.muted) }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    RefinedIcon(.externalLink, size: 18).foregroundStyle(theme.muted)
                }
                .padding(10)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
            .accessibilityElement(children: .combine)
        }
    }
}

// MARK: Pictures from its posts

private struct ProjectGallery: View {
    let posts: [Post]
    @State private var viewing: Shot?

    private struct Shot: Identifiable {
        let post: Post
        let index: Int
        var attachment: PostAttachment?
        var id: String { "\(post.id)-\(index)" }
        var isVideo: Bool { attachment.map(\.isVideo) ?? (post.video != nil) }
    }

    private var shots: [Shot] {
        posts.flatMap { post -> [Shot] in
            let attachments = post.attachments ?? []
            if attachments.isEmpty {
                return post.image != nil || post.video != nil ? [Shot(post: post, index: 0)] : []
            }
            return attachments.enumerated().compactMap { index, attachment in
                attachment.document == nil ? Shot(post: post, index: index, attachment: attachment) : nil
            }
        }
    }

    var body: some View {
        let shots = shots
        if !shots.isEmpty {
            OpenedBlock(icon: .image, title: L10n.Events.projectUpdates) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], spacing: 12) {
                    ForEach(shots) { shot in tile(shot) }
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("project-update-gallery")
            }
            .postViewerPresentation(isPresented: Binding(get: { viewing != nil }, set: { if !$0 { viewing = nil } })) {
                if let viewing {
                    PostMediaViewer(posts: [viewing.post], initialIndex: 0, close: { self.viewing = nil }, openingAttachment: viewing.index)
                }
            }
        }
    }

    private func tile(_ shot: Shot) -> some View {
        Button { viewing = shot } label: {
            Color.clear.aspectRatio(1, contentMode: .fit)
                .overlay { picture(shot) }
                .overlay {
                    if shot.isVideo { RefinedIcon(.play, size: 26, filled: true).foregroundStyle(.white).shadow(radius: 3) }
                }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(shot.isVideo ? L10n.Events.openUpdateVideo : L10n.Events.openUpdatePhoto)
    }

    @ViewBuilder private func picture(_ shot: Shot) -> some View {
        if let attachment = shot.attachment {
            LocalPostImage(attachment: attachment, part: .feed, contentMode: .fill)
        } else {
            WebPhoto(path: shot.post.image ?? shot.post.video, contentMode: .fill, placeholderKey: "post/\(shot.post.id)") // i18n-ignore: media key
        }
    }
}

/// The project's video: a tap on its picture plays it with the usual controls.
struct ProjectVideo: View {
    @Environment(AppModel.self) private var model
    let projectId: String
    let attachment: PostAttachment
    @State private var wanted = false
    @State private var player: AVPlayer?

    var body: some View {
        Group {
            if let player {
                VideoPlayer(player: player).accessibilityLabel(L10n.Events.projectVideo)
            } else {
                Button(action: start) {
                    Color.clear.contentShape(Rectangle()).overlay { sign }
                }
                .buttonStyle(.pressableFlat)
                .accessibilityLabel(L10n.Events.projectVideo)
                .accessibilityIdentifier("project-video")
            }
        }
        // The full video may still have to come from the server.
        .onChange(of: model.liveMediaRevision) { if wanted { play() } }
        .onDisappear { player?.pause() }
    }

    @ViewBuilder private var sign: some View {
        if wanted {
            ProgressView().tint(.white)
        } else {
            RefinedIcon(.play, size: 28, filled: true)
                .foregroundStyle(.white)
                .frame(width: 60, height: 60)
                .background(Color.rgba(0x100e0e9e), in: Circle())
        }
    }

    private var source: URL? {
        if model.postMedia.exists(attachment, .full) { return model.postMedia.url(attachment, .full) }
        return model.publicVideoURL(post: projectId, position: 0)
    }

    private func start() {
        wanted = true
        if source == nil { model.loadFullLiveMedia(projectId) }
        play()
    }

    private func play() {
        guard player == nil, let source else { return }
        let player = AVPlayer(url: source)
        self.player = player
        player.play()
    }
}
