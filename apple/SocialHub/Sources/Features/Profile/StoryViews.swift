// The About me story (owner request, 5 Dec 2026; SocialHubKit AboutStory.swift): prompt cards,
// a small linked project card that opens the project, and square highlighted photos that open
// their post, in one order.
// - `StoryView`: someone's story (after their about text): connections see the public and private
//   items merged, everyone else the public ones; projects and photos resolve through this
//   viewer's normal access (their projects and posts as loaded for their profile), anything
//   missing is skipped; an empty story shows nothing.
// - `OwnStoryView`: your own, edited in place in About me (after the home city): + Prompt,
//   + Project, + Photos; edit, delete, reorder by dragging the handle or with Move up / Move down;
//   each item for People you've met (default, end-to-end encrypted) or Everyone (public,
//   answers checked against the guidelines, only public projects and posts). Saves at once.
//
// Web counterparts: frontend/src/lib/components/StoryView.tsx, OwnStory.tsx, StoryView.css,
// frontend/src/lib/about-story.ts
import SwiftUI
import SocialHubKit

// MARK: Sources

/// The person's projects and photo posts as this viewer may see them (web `useStorySources`).
@MainActor
struct StorySources {
    var projects: [Project]
    var posts: [Post]

    init(model: AppModel, person: Person, own: Bool) {
        let id = own ? "me" : person.id
        projects = model.projects(of: id)
        posts = ProfileInfo.posts(of: person, in: model.profilePosts(id), own: own).filter(Self.isImagePost)
    }

    /// A photo post: media whose first attachment is not a video.
    static func isImagePost(_ post: Post) -> Bool {
        let first = post.attachments?.first
        return PostsMediaGrid.hasMedia(post) && post.video == nil && first?.isVideo != true && (first != nil || post.image != nil)
    }

    static func isPublic(_ project: Project) -> Bool { project.audience == nil || project.audience == .everyone }

    func project(_ id: String) -> Project? { projects.first { $0.id == id } }
    func photos(_ ids: [String]) -> [Post] { ids.compactMap { id in posts.first { $0.id == id } } }

    func shows(_ item: StoryItem) -> Bool {
        switch item.content {
        case .prompt: true
        case let .project(id): project(id) != nil
        case let .photos(ids): !photos(ids).isEmpty
        }
    }
}

/// Loads what the story links (live accounts; the demo has everything in its state).
private struct StorySourcesLoader: ViewModifier {
    @Environment(AppModel.self) private var model
    let personId: String
    let wanted: Bool
    func body(content: Content) -> some View {
        content.task(id: wanted ? personId : nil) {
            guard wanted else { return }
            model.loadProjects(of: personId)
            await model.loadAuthorPosts(personId)
        }
    }
}

// MARK: Items

struct StoryPromptCard: View {
    @Environment(\.theme) private var theme
    let prompt: String
    let answer: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(AboutStory.promptText(prompt) ?? "")
                .font(.lexend(14, .semibold)).foregroundStyle(theme.muted)
            Text(answer)
                .font(.lexend(18)).foregroundStyle(theme.ink).lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 18).padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .shadow(color: theme.shadow, radius: 6, y: 2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("story-prompt")
    }
}

struct StoryProjectCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let project: Project
    var body: some View {
        Button {
            animate(reduced, Motion.page(reduced:)) { model.push(.project(project.id)) }
        } label: {
            HStack(spacing: 14) {
                Group {
                    if (project.mediaCount ?? 0) > 0, let cover = model.itemAttachments(project.id).first {
                        LocalPostImage(attachment: cover, thumbnail: true)
                    } else if !project.image.isEmpty {
                        WebPhoto(path: project.image, placeholderKey: "project/\(project.id)", shape: .square)
                    } else {
                        LinearGradient(colors: [theme.accent, theme.accentSoft], startPoint: .topLeading, endPoint: .bottomTrailing)
                            .opacity(0.75)
                    }
                }
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(AboutStory.projectLabel).font(.lexend(12)).foregroundStyle(theme.muted)
                    Text(project.title).font(.lexend(16, .bold)).foregroundStyle(theme.ink)
                    if !project.description.isEmpty {
                        Text(project.description).font(.lexend(13)).foregroundStyle(theme.muted).lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel("Open project \(project.title)")
        .accessibilityIdentifier("story-project")
    }
}

/// Highlighted photos: squares, up to three per row (one alone at most 260pt); a tap opens the
/// post in the post dialog (web PostSheet).
struct StoryPhotosView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.shellMetrics) private var metrics
    let posts: [Post]
    @State private var open: PostsModal?

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: min(max(posts.count, 1), 3))
        LazyVGrid(columns: columns, spacing: 6) {
            ForEach(posts) { post in
                Button { open = .posts([post.id]) } label: {
                    Color.clear
                        .aspectRatio(1, contentMode: .fit)
                        .overlay {
                            if let first = post.attachments?.first {
                                LocalPostImage(attachment: first, part: .thumb)
                            } else {
                                WebPhoto(path: post.image ?? "media:post/\(post.id)", placeholderKey: "post/\(post.id)", shape: .square)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.pressable)
                .accessibilityLabel(post.text.isEmpty ? "Open photo post" : "Open photo post: \(post.text)")
                .accessibilityIdentifier("story-photo-\(post.id)")
            }
        }
        .frame(maxWidth: posts.count == 1 ? 260 : .infinity, alignment: .leading)
        .coverPresentation(item: $open) { selection in
            if case let .posts(ids) = selection {
                PostsMapDialog(ids: ids, label: "Post", close: { open = nil })
                    .environment(model)
                    .environment(\.theme, theme)
                    .environment(\.reducedMotion, reduced)
                    .environment(\.shellMetrics, metrics)
                    .font(TextRole.body)
                    .foregroundStyle(theme.ink)
                    .tint(theme.accent)
            }
        }
    }
}

/// One item as this viewer sees it; nothing when its project or photos aren't available.
struct StoryItemView: View {
    let item: StoryItem
    let sources: StorySources
    var body: some View {
        switch item.content {
        case let .prompt(prompt, answer):
            StoryPromptCard(prompt: prompt, answer: answer)
        case let .project(id):
            if let project = sources.project(id) { StoryProjectCard(project: project) }
        case let .photos(ids):
            let posts = sources.photos(ids)
            if !posts.isEmpty { StoryPhotosView(posts: posts) }
        }
    }
}

// MARK: Others

/// Someone's story after their about text (or your own public view). Nothing when empty.
struct StoryView: View {
    @Environment(AppModel.self) private var model
    let person: Person
    let items: [StoryItem]
    var own = false

    var body: some View {
        let sources = StorySources(model: model, person: person, own: own)
        let shown = items.filter(sources.shows)
        VStack(spacing: 12) {
            ForEach(shown) { item in StoryItemView(item: item, sources: sources) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("profile-story")
        .modifier(StorySourcesLoader(personId: own ? "me" : person.id,
                                     wanted: items.contains(where: Self.links)))
    }
}

extension StoryView {
    /// Links a project or photos (something to load).
    static func links(_ item: StoryItem) -> Bool {
        guard case .prompt = item.content else { return true }
        return false
    }
}

// MARK: Own

struct OwnStoryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let store: OwnProfileStore

    private enum Status { case idle, saving, saved }
    private struct Form: Equatable { var kind: String; var item: StoryItem? }

    @State private var items: [StoryItem]?
    @State private var form: Form?
    @State private var status = Status.idle
    @State private var error = ""
    @State private var drag: (id: String, from: Int, over: Int, offset: CGFloat)?
    @State private var frames: [String: CGRect] = [:]

    private static let addButtons: [(kind: String, title: String)] = [
        ("prompt", AboutStory.addPrompt), ("project", AboutStory.addProject), ("photos", AboutStory.addPhotos),
    ]

    var body: some View {
        let sources = StorySources(model: model, person: model.ownPerson, own: true)
        ProfilePanel(spacing: 14) {
            Text(AboutStory.heading).font(.lexend(20, .bold)).accessibilityAddTraits(.isHeader)
            Text(AboutStory.hint).font(.lexend(13)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            if let items {
                list(items, sources: sources)
                if let form, form.item == nil {
                    StoryFormView(kind: form.kind, item: nil, account: store.account, sources: sources,
                                  cancel: { self.form = nil }, save: save)
                } else {
                    ChipFlow(spacing: 8, lineSpacing: 8) {
                        ForEach(Self.addButtons, id: \.kind) { entry in
                            ProfileButton(title: entry.title, kind: .plain, identifier: "story-add-\(entry.kind)") { form = Form(kind: entry.kind, item: nil) }
                                .disabled(items.count >= AboutStory.maxItems)
                                .opacity(items.count >= AboutStory.maxItems ? 0.5 : 1)
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Add to your story")
                }
                if items.count >= AboutStory.maxItems {
                    Text(AboutStory.full()).font(.lexend(13)).foregroundStyle(theme.muted)
                }
                statusLine
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("own-story")
        .task { await load() }
        .modifier(StorySourcesLoader(personId: "me", wanted: true))
    }

    @ViewBuilder private func list(_ items: [StoryItem], sources: StorySources) -> some View {
        VStack(spacing: 12) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                row(item, index: index, count: items.count, sources: sources)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("own-story")) } action: { frames[item.id] = $0 }
                    .offset(y: shift(index, id: item.id))
                    .zIndex(drag?.id == item.id ? 1 : 0)
                    .animation(drag?.id == item.id ? nil : .easeOut(duration: 0.2), value: drag?.over)
            }
        }
        .coordinateSpace(.named("own-story"))
    }

    @ViewBuilder private func row(_ item: StoryItem, index: Int, count: Int, sources: StorySources) -> some View {
        let title = AboutStory.title(item, projectTitle: Self.projectTitle(item, sources: sources))
        VStack(alignment: .leading, spacing: 8) {
            if form?.item?.id == item.id {
                StoryFormView(kind: item.content.kind, item: item, account: store.account, sources: sources,
                              cancel: { form = nil }, save: save)
            } else {
                StoryItemView(item: item, sources: sources)
                if !sources.shows(item) {
                    Text(item.content.kind == "project" ? AboutStory.projectGone : AboutStory.photosGone)
                        .font(.lexend(14)).foregroundStyle(theme.muted)
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(theme.line, style: StrokeStyle(lineWidth: 1, dash: [4])))
                }
                ChipFlow(spacing: 6, lineSpacing: 6) {
                    HStack(spacing: 5) {
                        if item.visibility == .everyone {
                            GlobeGlyph().stroke(lineWidth: 1.2).frame(width: 12, height: 12).accessibilityHidden(true)
                        } else {
                            LockGlyph(size: 12)
                        }
                        Text(item.visibility == .everyone ? OwnAbout.everyone : OwnAbout.met)
                    }
                    .font(.lexend(12, .semibold)).foregroundStyle(theme.muted)
                    .accessibilityElement(children: .combine)
                    HStack(spacing: 6) {
                        handle(item, index: index, title: title)
                        tool(.up, label: "Move up \(title)", id: "story-up-\(item.id)", disabled: index == 0) { move(index, index - 1) }
                        tool(.down, label: "Move down \(title)", id: "story-down-\(item.id)", disabled: index == count - 1) { move(index, index + 1) }
                        tool(.pencil, label: "Edit \(title)", id: "story-edit-\(item.id)") { form = Form(kind: item.content.kind, item: item) }
                        tool(.trash, label: "Delete \(title)", id: "story-delete-\(item.id)", danger: true) { remove(item.id) }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("story-row-\(item.id)")
    }

    private static func projectTitle(_ item: StoryItem, sources: StorySources) -> String? {
        guard case let .project(id) = item.content else { return nil }
        return sources.project(id)?.title
    }

    private func tool(_ glyph: StoryToolGlyph.Kind, label: String, id: String, disabled: Bool = false, danger: Bool = false,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            StoryToolGlyph(kind: glyph)
                .stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
                .frame(width: 14, height: 14)
                .foregroundStyle(danger ? Color.hex(0xb3261e) : theme.ink)
                .frame(minWidth: 32, minHeight: 32)
                .background(Circle().fill(theme.surface))
                .overlay(Circle().strokeBorder(theme.line, lineWidth: 1))
        }
        .buttonStyle(.pressable)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    /// The drag handle: drag to reorder; VoiceOver uses Move up / Move down (also as actions here).
    private func handle(_ item: StoryItem, index: Int, title: String) -> some View {
        StoryToolGlyph(kind: .grip)
            .stroke(style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            .frame(width: 14, height: 14)
            .foregroundStyle(theme.ink)
            .frame(minWidth: 32, minHeight: 32)
            .background(Circle().fill(theme.surface))
            .overlay(Circle().strokeBorder(theme.line, lineWidth: 1))
            .shadow(color: theme.buttonShadow, radius: 3, y: 1)
            .contentShape(Circle())
            .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .named("own-story"))
                .onChanged { value in
                    guard let items else { return }
                    let mids = items.map { Double(frames[$0.id]?.midY ?? 0) }
                    let over = AboutStory.dropIndex(mids: mids, from: index, offset: value.translation.height)
                    drag = (item.id, index, over, value.translation.height)
                }
                .onEnded { _ in
                    guard let current = drag else { return }
                    drag = nil
                    move(current.from, current.over)
                })
            .accessibilityLabel("Drag to reorder \(title)")
            .accessibilityAction(named: "Move up") { move(index, index - 1) }
            .accessibilityAction(named: "Move down") { move(index, index + 1) }
            .accessibilityIdentifier("story-handle-\(item.id)")
    }

    private func shift(_ index: Int, id: String) -> CGFloat {
        guard let drag else { return 0 }
        if id == drag.id { return drag.offset }
        let height = (frames[drag.id]?.height ?? 0) + 12
        if drag.from < drag.over, index > drag.from, index <= drag.over { return -height }
        if drag.from > drag.over, index >= drag.over, index < drag.from { return height }
        return 0
    }

    @ViewBuilder private var statusLine: some View {
        if !error.isEmpty {
            Text(error).font(.lexend(12)).foregroundStyle(Color.hex(0xb3261e))
                .accessibilityIdentifier("story-error")
        } else if status != .idle {
            HStack(spacing: 4) {
                if status == .saved { ProfileGlyph(kind: .check, size: 12) }
                Text(status == .saved ? OwnAbout.saved : "Saving…")
            }
            .font(.lexend(12)).foregroundStyle(theme.muted)
            .accessibilityIdentifier("story-status")
        }
    }

    // MARK: Data

    private func load() async {
        let shared = (try? await store.shared()) ?? [:]
        let fields = try? await store.publicFields?()
        items = AboutStory.merge(public: fields?.story ?? [], private: StoryItem.list(shared["story"], visibility: .met))
    }

    private func commit(_ next: [StoryItem]) async throws {
        let before = items ?? []
        items = next
        status = .saving
        error = ""
        do {
            if let saved = try await OwnStoryStore.save(store, next: next, before: before) { model.ownPublicProfile = saved }
            status = .saved
        } catch {
            items = before
            status = .idle
            throw error
        }
    }

    private func commitQuietly(_ next: [StoryItem]) {
        Task {
            do { try await commit(next) } catch { self.error = OwnAbout.errorText(error) }
        }
    }

    private func move(_ from: Int, _ to: Int) {
        guard let items, items.indices.contains(to) else { return }
        commitQuietly(AboutStory.move(items, from: from, to: to))
    }

    private func remove(_ id: String) {
        guard let items else { return }
        if form?.item?.id == id { form = nil }
        commitQuietly(items.filter { $0.id != id })
    }

    private func save(_ item: StoryItem) async throws {
        let current = items ?? []
        let next = current.contains { $0.id == item.id } ? current.map { $0.id == item.id ? item : $0 } : current + [item]
        try await commit(next)
        form = nil
    }
}

// MARK: Add / edit form

struct StoryFormView: View {
    @Environment(\.theme) private var theme
    let kind: String
    let item: StoryItem?
    let account: Bool
    let sources: StorySources
    let cancel: () -> Void
    let save: (StoryItem) async throws -> Void

    @State private var visibility = StoryVisibility.met
    @State private var prompt = ""
    @State private var choosing = false
    @State private var answer = ""
    @State private var project = ""
    @State private var posts: [String] = []
    @State private var saving = false
    @State private var error = ""
    @State private var loaded = false
    @FocusState private var answerFocused: Bool

    private var everyone: Bool { visibility == .everyone }

    private var content: StoryContent? {
        switch kind {
        case "prompt":
            let clean = answer.trimmingCharacters(in: .whitespacesAndNewlines)
            return prompt.isEmpty || clean.isEmpty ? nil : .prompt(prompt: prompt, answer: clean)
        case "project":
            guard !project.isEmpty, !everyone || sources.project(project).map(StorySources.isPublic) == true else { return nil }
            return .project(project)
        default:
            guard !posts.isEmpty, !everyone || posts.allSatisfy({ id in sources.posts.first { $0.id == id }?.audience == "public" }) else { return nil }
            return .photos(posts)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(AboutStory.formHeading(kind, editing: item != nil)).font(.lexend(16, .bold))
            switch kind {
            case "prompt": promptPart
            case "project": projectPart
            default: photosPart
            }
            if account { visibilityPart }
            HStack(spacing: 8) {
                if kind == "prompt" && !choosing {
                    Text("\(answer.count)/\(AboutStory.answerMax)").font(.lexend(12).monospacedDigit()).foregroundStyle(theme.muted)
                        .accessibilityIdentifier("story-answer-count")
                }
                Spacer(minLength: 0)
                Button(action: cancel) {
                    Text("Cancel").font(.lexend(14)).foregroundStyle(theme.ink)
                        .padding(.horizontal, 12).frame(minHeight: 32)
                        .background(Capsule().fill(theme.surface))
                        .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("story-form-cancel")
                ProfileButton(title: saving ? "Saving…" : "Save", kind: .primary, identifier: "story-form-save") { submit() }
                    .disabled(content == nil || saving)
                    .opacity(content == nil ? 0.5 : 1)
            }
            if !error.isEmpty {
                Text(error).font(.lexend(12)).foregroundStyle(Color.hex(0xb3261e)).accessibilityIdentifier("story-form-error")
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(theme.accent, lineWidth: 1.5))
        .onKeyPress(.escape) { cancel(); return .handled }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("story-form-\(kind)")
        .onAppear(perform: start)
    }

    private func start() {
        guard !loaded else { return }
        loaded = true
        visibility = item?.visibility ?? .met
        switch item?.content {
        case let .prompt(p, a)?: prompt = p; answer = a
        case let .project(id)?: project = id
        case let .photos(ids)?: posts = ids
        case nil: break
        }
        choosing = kind == "prompt" && prompt.isEmpty
    }

    @ViewBuilder private var promptPart: some View {
        if choosing {
            Text(AboutStory.pickPrompt).font(.lexend(12, .semibold)).foregroundStyle(theme.muted)
            ScrollView {
                ChipFlow(spacing: 8, lineSpacing: 8) {
                    ForEach(AboutStory.prompts, id: \.id) { option in
                        choice(option.text, selected: option.id == prompt, id: "story-prompt-\(option.id)") {
                            prompt = option.id
                            choosing = false
                            answerFocused = true
                        }
                    }
                }
                .padding(2)
            }
            .frame(maxHeight: 320)
        } else {
            HStack(spacing: 8) {
                Text(AboutStory.promptText(prompt) ?? "").font(.lexend(16, .semibold))
                choice("Change", selected: false, id: "story-prompt-change") { choosing = true }
            }
            TextField("Your answer", text: Binding(get: { answer }, set: { answer = String($0.prefix(AboutStory.answerMax)); error = "" }),
                      prompt: fieldPrompt("Your answer", theme), axis: .vertical)
                .lineLimit(3...8)
                .font(.lexend(16))
                .textFieldStyle(.plain)
                .focused($answerFocused)
                .padding(.horizontal, 10).padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.surface))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(answerFocused ? theme.accent : theme.line, lineWidth: 1.5))
                .accessibilityLabel("Your answer to \(AboutStory.promptText(prompt) ?? "")")
                .accessibilityIdentifier("story-answer")
        }
    }

    @ViewBuilder private var projectPart: some View {
        if sources.projects.isEmpty {
            Text(AboutStory.noProjects).font(.lexend(13)).foregroundStyle(theme.muted)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(sources.projects) { option in
                    choice(option.title, selected: option.id == project, id: "story-pick-project-\(option.id)") { project = option.id }
                        .disabled(everyone && !StorySources.isPublic(option))
                        .opacity(everyone && !StorySources.isPublic(option) ? 0.4 : 1)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Your projects")
        }
    }

    @ViewBuilder private var photosPart: some View {
        if sources.posts.isEmpty {
            Text(AboutStory.noPhotos).font(.lexend(13)).foregroundStyle(theme.muted)
        } else {
            Text(AboutStory.photosPicked(posts.count)).font(.lexend(12, .semibold)).foregroundStyle(theme.muted)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 6)], spacing: 6) {
                ForEach(sources.posts) { post in
                    let picked = posts.contains(post.id)
                    let blocked = !picked && (posts.count >= AboutStory.photosMax || (everyone && post.audience != "public"))
                    Button {
                        posts = picked ? posts.filter { $0 != post.id } : posts + [post.id]
                    } label: {
                        Color.clear.aspectRatio(1, contentMode: .fit)
                            .overlay {
                                if let first = post.attachments?.first {
                                    LocalPostImage(attachment: first, part: .thumb)
                                } else {
                                    WebPhoto(path: post.image ?? "media:post/\(post.id)", placeholderKey: "post/\(post.id)", shape: .square)
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(picked ? theme.accent : .clear, lineWidth: 3))
                            .overlay(alignment: .topTrailing) {
                                if let number = posts.firstIndex(of: post.id) {
                                    Text("\(number + 1)").font(.lexend(12, .bold)).foregroundStyle(theme.inverse)
                                        .frame(width: 22, height: 22).background(Circle().fill(theme.accent)).padding(4)
                                }
                            }
                    }
                    .buttonStyle(.pressable)
                    .disabled(blocked)
                    .opacity(blocked ? 0.35 : 1)
                    .accessibilityLabel(post.text.isEmpty ? "Photo post" : "Photo post: \(post.text)")
                    .accessibilityAddTraits(picked ? .isSelected : [])
                    .accessibilityIdentifier("story-pick-photo-\(post.id)")
                }
            }
        }
    }

    @ViewBuilder private var visibilityPart: some View {
        Text(AboutStory.whoCanSee).font(.lexend(12, .semibold)).foregroundStyle(theme.muted)
        HStack(spacing: 6) {
            ForEach([StoryVisibility.met, .everyone], id: \.self) { value in
                Button {
                    visibility = value
                    error = ""
                } label: {
                    HStack(spacing: 5) {
                        if value == .everyone {
                            GlobeGlyph().stroke(lineWidth: 1.2).frame(width: 12, height: 12).accessibilityHidden(true)
                        } else {
                            LockGlyph(size: 12)
                        }
                        Text(value == .everyone ? OwnAbout.everyone : OwnAbout.met)
                    }
                    .font(.lexend(13))
                    .foregroundStyle(visibility == value ? theme.inverse : theme.ink)
                    .padding(.horizontal, 10).frame(minHeight: 32)
                    .background(Capsule().fill(visibility == value ? theme.accent : theme.surface))
                    .overlay(Capsule().strokeBorder(visibility == value ? theme.accent : theme.line, lineWidth: 1))
                }
                .buttonStyle(.pressable)
                .accessibilityAddTraits(visibility == value ? .isSelected : [])
                .accessibilityIdentifier("story-visibility-\(value.rawValue)")
            }
        }
        Text(AboutStory.visibilityHint(visibility, prompt: kind == "prompt"))
            .font(.lexend(12)).foregroundStyle(theme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func choice(_ title: String, selected: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.lexend(13)).multilineTextAlignment(.leading)
                .foregroundStyle(selected ? theme.inverse : theme.ink)
                .padding(.horizontal, 12).padding(.vertical, 6).frame(minHeight: 32)
                .background(Capsule().fill(selected ? theme.accent : theme.surface))
                .overlay(Capsule().strokeBorder(selected ? theme.accent : theme.line, lineWidth: 1))
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    private func submit() {
        guard let content, !saving else { return }
        saving = true
        error = ""
        let next = StoryItem(id: item?.id ?? AboutStory.newId(), visibility: account ? visibility : .met, content: content)
        Task {
            do {
                try await save(next)
            } catch {
                self.error = OwnAbout.errorText(error)
                saving = false
            }
        }
    }
}

/// The row tools' small line glyphs (web OwnStory's inline SVGs, 16-unit grid).
struct StoryToolGlyph: Shape {
    enum Kind { case grip, up, down, pencil, trash }
    let kind: Kind

    func path(in rect: CGRect) -> Path {
        let u = min(rect.width, rect.height) / 16
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: rect.minX + x * u, y: rect.minY + y * u) }
        var path = Path()
        switch kind {
        case .grip:
            for x in [5.5, 10.5] as [CGFloat] {
                for y in [3.5, 8, 12.5] as [CGFloat] {
                    path.move(to: p(x, y)); path.addLine(to: p(x, y + 0.01))
                }
            }
        case .up, .down:
            let (from, to): (CGFloat, CGFloat) = kind == .up ? (13, 3) : (3, 13)
            path.move(to: p(8, from)); path.addLine(to: p(8, to))
            path.move(to: p(4, to + (kind == .up ? 4 : -4))); path.addLine(to: p(8, to)); path.addLine(to: p(12, to + (kind == .up ? 4 : -4)))
        case .pencil:
            path.move(to: p(10.5, 2.5)); path.addLine(to: p(13.5, 5.5)); path.addLine(to: p(6, 13))
            path.addLine(to: p(3, 13)); path.addLine(to: p(3, 10)); path.closeSubpath()
        case .trash:
            path.move(to: p(3, 4.5)); path.addLine(to: p(13, 4.5))
            path.move(to: p(6.5, 4.5)); path.addLine(to: p(6.5, 3)); path.addLine(to: p(9.5, 3)); path.addLine(to: p(9.5, 4.5))
            path.move(to: p(4.5, 4.5)); path.addLine(to: p(5.2, 13.5)); path.addLine(to: p(10.8, 13.5)); path.addLine(to: p(11.5, 4.5))
        }
        return path
    }
}
