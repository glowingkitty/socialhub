// An opened project in the refined design: its picture on its own colour, who makes it, what one can do,
// and the sections one can swipe through.
//
// Web counterpart: frontend/src/lib/components/ProjectOpen.tsx
import SwiftUI
import SocialHubKit

struct RefinedProjectPage: View {
    @Environment(AppModel.self) private var model
    let project: Project
    @State private var look: PictureLook?
    @State private var chosen = ProjectSection.posts
    @State private var posting = false

    private var own: Bool { project.own == true || project.ownerId == model.state.me.id }

    var body: some View {
        let pictures = model.gatheringPictures(project)
        let events = (project.eventIds ?? []).compactMap { model.event($0) }
        let sections = ProjectSection.of(events: !events.isEmpty)
        let section = sections.contains(chosen) ? chosen : .posts
        OpenedPage(identifier: "project-detail", tint: look?.tint ?? pictures.type.colour) { frame, colours in
            VStack(spacing: 0) {
                ProjectHead(project: project, own: own, pictures: pictures, layout: frame, look: { look = $0 }, post: { posting = true })
                ProfileSections(tabs: sections, selected: section, barWidth: frame.width, width: frame.width,
                                icon: { $0.icon }, title: { $0.title }, identifier: { "project-tab-" + $0.rawValue },
                                select: { chosen = $0 }) { shown, _ in
                    OpenedSection(layout: frame) {
                        switch shown {
                        case .posts: ProjectPosts(posts: model.updates(of: project))
                        case .about: ProjectAbout(project: project, own: own)
                        case .events: OpenedCards(sources: events.map { GatheringSource.event($0) }, wide: frame.wide)
                        }
                    }
                }
            }
        }
        .refinedSheet(isPresented: $posting) { ProjectPostSheet(project: project) { posting = false } }
    }
}

/// A post about the project; its link is already in the text.
private struct ProjectPostSheet: View {
    let project: Project
    let close: () -> Void

    var body: some View {
        RefinedSheet(title: L10n.Composer.post, identifier: "project-post", close: close) {
            PostComposer(focusRequest: 1, shareReference: "\n\n" + SharedPostLink.gathering(kind: "project", id: project.id).absoluteString,
                         onPublished: { _ in close() })
        }
    }
}

// MARK: Head

private struct ProjectHead: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.screenLayout) private var screen
    let project: Project
    let own: Bool
    let pictures: GatheringPictures
    let layout: OpenedFrame
    let look: (PictureLook?) -> Void
    let post: () -> Void

    var body: some View {
        VStack(spacing: 20) {
            cover
            Text(project.title)
                .font(.lexend(28, .semibold, relativeTo: .title))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 640)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("project-title")
            people
            if let status = project.status, status != "published" { ItemBadges(audience: project.audience, status: status) }
            buttons
        }
        .padding(.top, layout.top + 14)
        .padding(.bottom, 14)
        .padding(.horizontal, RefinedTokens.gutter)
        .frame(width: layout.width)
    }

    private var cover: some View {
        let width = min(440, layout.inner)
        let height = LandscapeLayout.coverHeight(regular: Double(width / 2), screenHeight: Double(screen.height), short: screen.shortLandscape)
        return picture
            .frame(width: width, height: CGFloat(height))
            .overlay(alignment: .topTrailing) {
                if project.ai == true && pictures.own { AiLabel().padding(8) }
            }
            .clipShape(RoundedRectangle(cornerRadius: 32, style: .continuous))
            .shadow(color: theme.refined?.shade ?? theme.shadow, radius: 25, x: 0, y: 18)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("project-cover")
    }

    @ViewBuilder private var picture: some View {
        let still = GatheringPicture(pictures: pictures, thumbnail: false, onLook: look)
        if case .cover(let first)? = pictures.images.first, first.isVideo {
            still.overlay { ProjectVideo(projectId: project.id, attachment: first) }
        } else {
            still
        }
    }

    // MARK: People and who can see it

    @ViewBuilder private var people: some View {
        let ids = ProjectFacts.peopleIds(project).filter { model.person($0) != nil }
        let audience = AudienceKind(item: project.audience)
        if !ids.isEmpty || audience != nil {
            HStack(spacing: 10) {
                if let first = ids.first { makers(ids, first: first) }
                if let audience { reach(audience) }
            }
        }
    }

    private func makers(_ ids: [String], first: String) -> some View {
        let line = ProjectFacts.people(model.names(ids))
        return Button { animate(reduced, Motion.page(reduced:)) { model.push(.person(first)) } } label: {
            HStack(spacing: 10) {
                HStack(spacing: -8) {
                    ForEach(Array(ids.prefix(3)), id: \.self) { id in face(id) }
                }
                Text(line).font(RefinedText.choiceOn).foregroundStyle(theme.ink)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(line)
        .accessibilityHint(L10n.Events.a11yOpensProfile)
        .accessibilityIdentifier("project-people")
    }

    private func face(_ id: String) -> some View {
        let person = model.person(id)
        return Avatar(path: person?.avatar, size: 42, id: id, name: person?.name)
            .overlay(Circle().strokeBorder(theme.surface, lineWidth: 2).padding(-2))
    }

    private func reach(_ audience: AudienceKind) -> some View {
        let name = project.audience.map(ItemCopy.badge) ?? ""
        return AudienceIconView(kind: audience, size: 18)
            .foregroundStyle(theme.accent)
            .refinedTooltip(name)
            .accessibilityElement()
            .accessibilityLabel(name)
            .accessibilityIdentifier("project-audience")
    }

    // MARK: Buttons

    /// Until projects have comments, sharing is the main thing on somebody else's.
    @ViewBuilder private var buttons: some View {
        let audience = project.audience ?? .everyone
        if own {
            OpenedActions {
                if project.body != nil {
                    RefinedRoundButton(icon: .pencil, label: L10n.Events.editProject, tone: .soft, size: RefinedTokens.actionButton, iconSize: 26,
                                       identifier: "project-edit") { model.itemSheet = .project(project) }
                }
            } main: {
                RefinedMainButton(title: L10n.Composer.post, icon: .plus, identifier: "project-add-post", action: post)
            } trailing: {
                GatheringShareButton(kind: "project", id: project.id, audience: audience, authorId: project.ownerId, own: true, inRow: true)
            }
        } else {
            GatheringShareButton(kind: "project", id: project.id, audience: audience, authorId: project.ownerId, asMain: true)
        }
    }
}
