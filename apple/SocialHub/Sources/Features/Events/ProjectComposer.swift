// Create or edit a project on one screen (owner-approved design, 23 Dec 2026): the name and
// description first, large, with "@" mentions; everything else is an icon in the row below
// (photos and videos, date, place, link, interests, who sees it) that adds a card with an X.
// The same form creates and edits. Plus the layer that shows the event/project composers and
// their report dialog above the shell.
//
// Web counterparts: frontend/src/lib/components/ProjectComposer.tsx, ItemComposer.css,
// ReportDialog.tsx (noun), EventDetailParts.tsx (report), ProjectDetail.tsx (report)
import SwiftUI
import SocialHubKit

struct ItemSheetLayer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced
    let sheet: ItemSheet

    var body: some View {
        switch sheet {
        case .event(let event):
            EventComposer(event: event, close: close)
        case .space(let space):
            SpaceComposer(space: space, close: close)
        case .project(let project):
            ProjectComposer(project: project, close: close)
        case .signup(let event):
            SignupSheet(event: event, close: close)
        case .report(let kind, let id, let encrypted):
            ReportPostDialog(kind: .post, noun: kind, encrypted: encrypted, close: close) { reason, note in
                try await model.reportItem(id, reason: reason, note: note)
                model.notify(kind == "project" ? L10n.Events.reportProjectThanks : L10n.Events.reportThanks)
                close()
                animate(reduced, Motion.page(reduced:)) { model.pop() }
            }
        }
    }

    private func close() {
        withAnimation(Motion.fade) { model.itemSheet = nil }
    }
}

struct ProjectComposer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let project: Project?
    var initialTitle = ""
    /// Called instead of closing when a project was created from the post composer's "@".
    var onCreated: ((ChatMention) -> Void)? = nil
    let close: () -> Void

    @State private var title = ""
    @State private var text = ""
    @State private var mentions: [ChatMention] = []
    @State private var links: [EditableLink] = []
    @State private var audience: ItemAudience = .met
    @State private var media: [ItemMediaEntry] = []
    @State private var mediaPick = 0
    @State private var busy = false
    @State private var saving = false
    @State private var stage: PostingStage?
    @State private var error = ""
    @State private var loaded = false
    @State private var tagDraft = TagDraft()
    @State private var showsInterests = false
    @State private var date: Date?
    @State private var hasTime = false
    @State private var place = ProjectPlace()
    @State private var sheet: Sheet?
    @FocusState private var focus: Field?

    enum Field: Hashable { case title, text }
    enum Sheet: String, Identifiable { case place, audience; var id: String { rawValue } }

    struct EditableLink: Identifiable, Equatable {
        let id = UUID()
        var url: String
        var label: String
    }

    private var editing: Bool { project != nil }
    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        ItemComposerCard(label: editing ? L10n.Events.editProject : L10n.Events.createProject, identifier: "project-composer", close: close, bottomSheet: true) {
            ItemHeading(text: editing ? L10n.Events.editProject : L10n.Events.createProject)
            TextField(L10n.Events.projectNamePlaceholder, text: $title, axis: .vertical)
                .font(.lexend(24, .semibold)).foregroundStyle(theme.ink)
                .focused($focus, equals: .title)
                .accessibilityLabel(L10n.Events.projectName)
                .accessibilityIdentifier("project-title")
                .onChange(of: title) { _, value in if value.count > 120 { title = String(value.prefix(120)) } }
            TextField(L10n.Events.projectDescriptionPlaceholder, text: $text, axis: .vertical)
                .font(.lexend(17)).foregroundStyle(theme.ink).lineLimit(3...12)
                .focused($focus, equals: .text)
                .accessibilityLabel(L10n.Events.fieldDescription)
                .accessibilityIdentifier("project-description")
                .onChange(of: text) { _, value in
                    if value.count > 4000 { text = String(value.prefix(4000)) }
                    mentions = ChatMentions.inText(text, mentions)
                    place.follow(mentions)
                }
            // The same "@" list as posts and chats (shared component, owner 23 Dec 2026).
            MentionSuggestions(text: $text, picked: $mentions, active: focus == .text)
            cards
            if let stage, stage != .done, stage != .preparing {
                Text(ItemCopy.progress(stage, project: true)).font(.lexend(14.4)).foregroundStyle(theme.ink)
                    .accessibilityIdentifier("item-status")
            }
            if !error.isEmpty { ItemError(text: error) }
            actionRow
        }
        .sheet(item: $sheet) { which in
            switch which {
            case .place:
                ProjectPlaceSearch { choice in
                    sheet = nil
                    switch choice {
                    case .linked(let mention): place.pick(mention)
                    case .text(let value): place.pickText(value)
                    }
                }
                .presentationDetents([.medium, .large])
            case .audience:
                audienceSheet.presentationDetents([.height(300)])
            }
        }
        .onAppear(perform: load)
    }

    // MARK: Cards: each added thing, with an X

    @ViewBuilder private var cards: some View {
        if let linked = place.linked {
            removable(L10n.Events.projectRemovePlace, identifier: "project-place-remove", remove: { place.remove() }) {
                MentionCard(mention: linked)
            }
            .accessibilityIdentifier("project-place")
        } else if !place.text.isEmpty {
            removable(L10n.Events.projectRemovePlace, identifier: "project-place-remove", remove: { place.remove() }) {
                Label(place.text, systemImage: "mappin.circle.fill").font(.lexend(14.1, .semibold)).foregroundStyle(theme.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityIdentifier("project-place")
        }
        if date != nil {
            removable(L10n.Events.projectRemoveDate, identifier: "project-date-remove", remove: { date = nil; hasTime = false }) {
                HStack(spacing: 8) {
                    Image(systemName: "calendar").foregroundStyle(theme.accent)
                    Text(L10n.Events.projectStarts).font(.lexend(14.1, .semibold)).foregroundStyle(theme.ink)
                    DatePicker(L10n.Events.projectStarts, selection: Binding(get: { date ?? Date() }, set: { date = $0 }),
                               displayedComponents: hasTime ? [.date, .hourAndMinute] : [.date])
                        .labelsHidden().datePickerStyle(.compact)
                        .accessibilityIdentifier("project-date")
                    Spacer(minLength: 0)
                    Button { hasTime.toggle() } label: {
                        Image(systemName: hasTime ? "clock.badge.xmark" : "clock.badge.plus").foregroundStyle(theme.accent)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(hasTime ? L10n.Events.projectRemoveTime : L10n.Events.projectAddTime)
                    .accessibilityIdentifier("project-time")
                }
            }
        }
        if !media.isEmpty || busy {
            ItemMediaField(label: L10n.Events.addPhotosVideos, max: min(10, PostMediaLimits.maxImages), entries: $media, busy: $busy, pickSignal: mediaPick)
        } else {
            // Mounted without tiles, so the photo icon can open its picker.
            ItemMediaField(label: L10n.Events.addPhotosVideos, max: min(10, PostMediaLimits.maxImages), entries: $media, busy: $busy, pickSignal: mediaPick)
                .frame(height: 0).clipped()
        }
        ForEach(Array(links.enumerated()), id: \.element.id) { entry in
            linkCard(entry.offset)
        }
        if showsInterests || !tagDraft.added.isEmpty {
            TagEditor(draft: $tagDraft, title: title, description: text)
        }
    }

    private func removable<Content: View>(_ label: String, identifier: String, remove: @escaping () -> Void,
                                          @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            content()
            Button(action: remove) {
                Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.ink)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(label)
            .accessibilityIdentifier(identifier)
        }
        .padding(.leading, 10)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.surfaceSoft))
    }

    private func linkCard(_ index: Int) -> some View {
        let number = L10nFormat.number(index + 1)
        return removable(L10n.Events.removeLink(number: number), identifier: "project-link-remove-\(index + 1)",
                         remove: { if links.indices.contains(index) { links.remove(at: index) } }) {
            VStack(spacing: 4) {
                TextField(L10n.Events.linkNumber(number: number),
                          text: Binding(get: { links[safe: index]?.url ?? "" }, set: { if links.indices.contains(index) { links[index].url = String($0.prefix(2000)) } }))
                    .font(.lexend(15.2)).textContentType(.URL).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .accessibilityIdentifier("project-link-\(index + 1)")
                TextField(L10n.Events.linkLabel,
                          text: Binding(get: { links[safe: index]?.label ?? "" }, set: { if links.indices.contains(index) { links[index].label = String($0.prefix(80)) } }))
                    .font(.lexend(13.6)).foregroundStyle(theme.muted)
                    .accessibilityIdentifier("project-link-label-\(index + 1)")
            }
            .padding(.vertical, 8)
        }
    }

    // MARK: The icon row, like the post composer

    private var actionRow: some View {
        HStack(spacing: 4) {
            circle("photo.on.rectangle", L10n.Events.photosAndVideos, "project-add-media", active: !media.isEmpty) { mediaPick += 1 }
            circle("calendar", L10n.Events.fieldDate, "project-add-date", active: date != nil) {
                if date == nil { date = Calendar.current.startOfDay(for: Date()) }
            }
            circle("mappin.circle.fill", L10n.Events.projectAddPlace, "project-add-place", active: !place.isEmpty) { focus = nil; sheet = .place }
            circle("link", L10n.Events.addLink, "project-add-link", active: !links.isEmpty, disabled: links.count >= 5) {
                links.append(EditableLink(url: "", label: ""))
            }
            circle("number", L10n.Events.projectInterests, "project-add-interests", active: showsInterests || !tagDraft.added.isEmpty) { showsInterests = true }
            Button { focus = nil; sheet = .audience } label: {
                ComposerCircle(active: audience == .close) { AudienceIconView(kind: AudienceKind(item: audience) ?? .met) }
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(L10n.Composer.a11yAudience(audience: audienceLabel(audience)))
            .accessibilityHint(editing ? L10n.Events.audienceFixed : "")
            .accessibilityIdentifier("project-audience")
            Spacer(minLength: 4)
            ItemButton(title: saving ? L10n.Events.saving : editing ? L10n.Events.saveChanges : L10n.Common.create, kind: .primary, identifier: "project-save") {
                submit()
            }
            .disabled(saving || busy || trimmedTitle.isEmpty)
            .opacity(saving || busy || trimmedTitle.isEmpty ? 0.5 : 1)
        }
    }

    private func circle(_ icon: String, _ label: String, _ identifier: String, active: Bool, disabled: Bool = false,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) { ComposerCircle(active: active) { Image(systemName: icon) } }
            .buttonStyle(.pressable)
            .disabled(disabled)
            .accessibilityLabel(label)
            .accessibilityIdentifier(identifier)
    }

    private func audienceLabel(_ value: ItemAudience) -> String {
        switch value {
        case .everyone: L10n.Composer.audienceEveryone
        case .close: L10n.Composer.audienceCloseFriends
        default: L10n.Composer.audienceMetShort
        }
    }

    /// The post composer's three choices, same icons and order.
    private var audienceSheet: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.Composer.chooseAudience).font(.lexend(19.2, .semibold)).foregroundStyle(theme.ink)
            ForEach([ItemAudience.met, .close, .everyone], id: \.self) { value in
                let selected = audience == value
                Button { audience = value; sheet = nil } label: {
                    HStack(spacing: 10) {
                        AudienceIconView(kind: AudienceKind(item: value) ?? .met)
                        Text(value == .met ? L10n.Composer.audiencePeopleMet : audienceLabel(value)).font(.lexend(15.2))
                    }
                    .foregroundStyle(theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .padding(.horizontal, 12)
                    .background(RoundedRectangle(cornerRadius: 12).fill(selected ? theme.accentSoft : theme.surfaceSoft))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? theme.accent : .clear, lineWidth: 1))
                    .contentShape(RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.pressable)
                // A project keeps who can see it (the server refuses a change).
                .disabled(editing && !selected)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("audience-\(value.rawValue)")
            }
            if editing { Text(L10n.Events.audienceFixed).font(.lexend(13.6)).foregroundStyle(theme.muted) }
        }
        .padding(20)
        .accessibilityIdentifier("project-audience-sheet")
    }

    // MARK: Load and save

    private func load() {
        guard !loaded else { return }
        loaded = true
        let body = project?.body
        title = body?.title ?? project?.title ?? initialTitle
        text = body?.text ?? project?.description ?? ""
        mentions = (body?.mentions ?? []).map(\.mention)
        if let start = body?.startsAt {
            hasTime = start.count > 10
            if hasTime {
                date = ChatMentions.date(start)
            } else {
                // A day without a time is the same day here, whatever the time zone.
                let parts = start.split(separator: "-").compactMap { Int($0) }
                if parts.count == 3 { date = Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) }
            }
        }
        place = ProjectPlace(body: body)
        links = (body?.links ?? []).map { EditableLink(url: $0.url, label: $0.label ?? "") }
        audience = project?.audience ?? .met
        tagDraft.added = (body?.interests ?? project?.interests ?? [])
        if let project {
            let attachments = model.itemAttachments(project.id)
            media = (0..<(project.mediaCount ?? 0)).map { index in
                let attachment = attachments[safe: index]
                return .kept(index: index, attachment: attachment, video: attachment?.isVideo ?? false)
            }
        }
    }

    private var startsAt: String? {
        guard let date else { return nil }
        if hasTime { return SharedFormatters.isoSeconds(date) }
        let day = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", day.year ?? 0, day.month ?? 0, day.day ?? 0) // i18n-ignore: wire date
    }

    private func submit() {
        guard !saving, !busy else { return }
        error = ""
        let kept = links.filter { !$0.url.trimmingCharacters(in: .whitespaces).isEmpty }
        if kept.contains(where: { !ItemLinks.validHttps($0.url) }) { error = ItemCopy.message("invalid_link"); return }
        let tags = tagDraft.tags(title: title, description: text)
        let description = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let named = ChatMentions.inText(description, mentions)
        // A private event's name stays out of the body: people who can't open it learn nothing (PA-34).
        let privateEvent = place.event.map { linked in
            guard let known = model.event(linked.id) else { return true }
            return (known.audience ?? .everyone) != .everyone
        } ?? false
        let where_ = place.body(privateEvent: privateEvent)
        let body = ProjectBody(title: trimmedTitle, text: description,
                               links: kept.isEmpty ? nil : kept.map { ItemLink(url: $0.url.trimmingCharacters(in: .whitespaces),
                                                                               label: $0.label.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0.label.trimmingCharacters(in: .whitespaces)) },
                               interests: tags.isEmpty ? nil : tags,
                               startsAt: startsAt, location: where_.location, space: where_.space, event: where_.event,
                               mentions: named.isEmpty ? nil : named.map(ProjectMention.init))
        saving = true
        Task {
            defer { saving = false; stage = nil }
            do {
                let outcome = try await model.saveProject(body, audience: audience, media: media.map(\.ref), id: project?.id) { stage = $0 }
                if outcome.blocked { error = ItemCopy.blocked(outcome.reason, project: true); return }
                model.notify(ItemCopy.saved(status: outcome.status, editing: editing, project: true))
                if !editing, let onCreated {
                    onCreated(ChatMention(kind: .project, id: outcome.id, name: body.title))
                } else {
                    close()
                }
            } catch {
                self.error = PlanStore.shared.handle(error, reason: .project) ?? ItemCopy.error(error)
            }
        }
    }
}

/// Stand-in for the shared place picker (`PlaceChooserSheet`, being built for posts, chats and
/// projects): events and spaces as in the "@" list, or another place as text. Nothing is
/// preselected; one tap chooses. Swapped for the shared sheet when it lands.
struct ProjectPlaceSearch: View {
    enum Choice { case linked(ChatMention), text(String) }
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let onPick: (Choice) -> Void
    @State private var query = ""

    var body: some View {
        let rows = ChatMentions.candidates(query, spaces: model.catalogSpaces, events: model.catalogEvents, meId: model.state.me.id)
        let typed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.Events.placeTitle).font(.lexend(19.2, .semibold)).foregroundStyle(theme.ink)
            TextField(L10n.Events.placeSearch, text: $query)
                .font(.lexend(16)).padding(12)
                .background(RoundedRectangle(cornerRadius: 12).fill(theme.surfaceSoft))
                .accessibilityIdentifier("project-place-search")
            MentionPicker(query: query, spaces: rows.spaces, events: rows.events, active: -1) { onPick(.linked($0.mention)) }
            if !typed.isEmpty {
                Button { onPick(.text(typed)) } label: {
                    Label(L10n.Events.placeUse(text: typed), systemImage: "mappin.circle.fill")
                        .font(.lexend(15.2)).foregroundStyle(theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("project-place-other")
            }
        }
        .padding(20)
        .accessibilityIdentifier("project-place-sheet")
    }
}
