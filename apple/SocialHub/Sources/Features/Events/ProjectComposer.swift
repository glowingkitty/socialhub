// Create or edit a project: title, description, photos and videos (prepared on this device like
// posts), optional links (up to five) and who sees it (everyone, people you've met, close
// friends). Plus the layer that shows the event/project composers and their report dialog
// above the shell.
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
    let close: () -> Void

    @State private var step = 0
    @State private var title = ""
    @State private var text = ""
    @State private var links: [EditableLink] = []
    @State private var audience: ItemAudience = .everyone
    @State private var media: [ItemMediaEntry] = []
    @State private var busy = false
    @State private var saving = false
    @State private var stage: PostingStage?
    @State private var error = ""
    @State private var loaded = false
    @State private var tagDraft = TagDraft()
    @State private var hasDate = false
    @State private var start = Date()
    @State private var place = ""

    struct EditableLink: Identifiable, Equatable {
        let id = UUID()
        var url: String
        var label: String
    }

    private var editing: Bool { project != nil }

    var body: some View {
        ItemComposerCard(label: editing ? L10n.Events.editProject : L10n.Events.createProject, identifier: "project-composer", close: close, bottomSheet: !editing) {
            ItemHeading(text: editing ? L10n.Events.editProject : ItemCopy.projectHeading)
            if !editing {
                ProgressView(value: Double(step + 1), total: 3)
                    .tint(theme.accent).accessibilityLabel(L10n.Events.creationProgress)
            }
            if editing || step == 0 {
                ItemTextField(label: L10n.Events.projectName, identifier: "project-title", text: $title)
                ItemTextField(label: L10n.Events.fieldDescription, identifier: "project-description", text: $text, limit: 4000, multiline: true)
                ItemCheck(label: L10n.Events.projectDateOptional, checked: hasDate, identifier: "project-has-date") { hasDate.toggle() }
                if hasDate {
                    ItemField(label: L10n.Events.projectDate, identifier: "project-date") {
                        DatePicker(L10n.Events.projectDate, selection: $start).labelsHidden().datePickerStyle(.compact)
                    }
            }
            ItemTextField(label: L10n.Events.projectPlaceOptional, identifier: "project-location", text: $place, limit: 300)
            }
            if editing || step == 1 {
                ItemMediaField(label: L10n.Events.addPhotosVideos, max: min(10, PostMediaLimits.maxImages), entries: $media, busy: $busy)
                linksField
                TagEditor(draft: $tagDraft, title: title, description: text)
            }
            if editing || step == 2 {
                VStack(alignment: .leading, spacing: 6) {
                    ItemLegend(text: L10n.Events.whoCanSee)
                    ForEach(ItemCopy.projectAudiences, id: \.audience) { option in
                        ItemRadio(label: option.label, hint: option.hint, audience: AudienceKind(item: option.audience),
                              selected: audience == option.audience,
                                  enabled: !editing || audience == option.audience,
                                  identifier: "audience-\(option.audience.rawValue)") { audience = option.audience }
                    }
                }
            }
            if let stage, stage != .done, stage != .preparing {
                Text(ItemCopy.progress(stage, project: true)).font(.lexend(14.4)).foregroundStyle(theme.ink)
                    .accessibilityIdentifier("item-status")
            }
            if !error.isEmpty { ItemError(text: error) }
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                ItemButton(title: !editing && step > 0 ? L10n.Common.back : L10n.Common.cancel, kind: .plain, identifier: "project-cancel") {
                    if !editing && step > 0 { error = ""; step -= 1 } else { close() }
                }.disabled(saving)
                ItemButton(title: !editing && step < 2 ? L10n.Common.continue : saving ? L10n.Events.saving : editing ? L10n.Events.saveChanges : L10n.Events.createProject, kind: .primary, identifier: "project-save") {
                    submit()
                }
                    .disabled(saving || busy || title.trimmingCharacters(in: .whitespaces).isEmpty)
                    .opacity(saving || busy || title.trimmingCharacters(in: .whitespaces).isEmpty ? 0.5 : 1)
            }
        }
        .onAppear(perform: load)
    }

    private var linksField: some View {
        VStack(alignment: .leading, spacing: 10) {
            ItemLegend(text: L10n.Events.linksOptional)
            ForEach(Array(links.enumerated()), id: \.element.id) { entry in
                let index = entry.offset
                let number = L10nFormat.number(index + 1)
                HStack(alignment: .bottom, spacing: 8) {
                    ItemTextField(label: L10n.Events.linkNumber(number: number), identifier: "project-link-\(index + 1)",
                                  text: Binding(get: { links[safe: index]?.url ?? "" }, set: { if links.indices.contains(index) { links[index].url = $0 } }),
                                  limit: 2000, url: true)
                    ItemTextField(label: L10n.Events.linkLabel, identifier: "project-link-label-\(index + 1)",
                                  text: Binding(get: { links[safe: index]?.label ?? "" }, set: { if links.indices.contains(index) { links[index].label = $0 } }),
                                  limit: 80)
                    Button { links.remove(at: index) } label: {
                        Text(verbatim: "×").font(.lexend(18)).foregroundStyle(theme.ink).frame(width: 44, height: 44)
                            .background(Circle().fill(theme.surfaceSoft))
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(L10n.Events.removeLink(number: number))
                    .accessibilityIdentifier("project-link-remove-\(index + 1)")
                }
            }
            if links.count < 5 {
                ItemButton(title: L10n.Events.addLink, identifier: "project-add-link") { links.append(EditableLink(url: "", label: "")) }
            }
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        let body = project?.body
        title = body?.title ?? project?.title ?? ""
        text = body?.text ?? project?.description ?? ""
        if let date = body?.startsAt.flatMap({ ISO8601DateFormatter().date(from: $0) }) { start = date; hasDate = true }
        place = body?.location ?? ""
        links = (body?.links ?? []).map { EditableLink(url: $0.url, label: $0.label ?? "") }
        audience = project?.audience ?? .everyone
        tagDraft.added = (body?.interests ?? project?.interests ?? [])
        if let project {
            let attachments = model.itemAttachments(project.id)
            media = (0..<(project.mediaCount ?? 0)).map { index in
                let attachment = attachments[safe: index]
                return .kept(index: index, attachment: attachment, video: attachment?.isVideo ?? false)
            }
        }
    }

    private func submit() {
        guard !saving, !busy else { return }
        error = ""
        if !editing && step == 0 { step = 1; return }
        let kept = links.filter { !$0.url.trimmingCharacters(in: .whitespaces).isEmpty }
        if kept.contains(where: { !ItemLinks.validHttps($0.url) }) { error = ItemCopy.message("invalid_link"); return }
        if !editing && step == 1 { step = 2; return }
        let tags = tagDraft.tags(title: title, description: text)
        let body = ProjectBody(title: title.trimmingCharacters(in: .whitespacesAndNewlines), text: text.trimmingCharacters(in: .whitespacesAndNewlines),
                               links: kept.isEmpty ? nil : kept.map { ItemLink(url: $0.url.trimmingCharacters(in: .whitespaces),
                                                                               label: $0.label.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0.label.trimmingCharacters(in: .whitespaces)) },
                               interests: tags.isEmpty ? nil : tags,
                               startsAt: hasDate ? ISO8601DateFormatter().string(from: start) : nil,
                               location: place.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : place.trimmingCharacters(in: .whitespacesAndNewlines))
        saving = true
        Task {
            defer { saving = false; stage = nil }
            do {
                let outcome = try await model.saveProject(body, audience: audience, media: media.map(\.ref), id: project?.id) { stage = $0 }
                if outcome.blocked { error = ItemCopy.blocked(outcome.reason, project: true); return }
                model.notify(ItemCopy.saved(status: outcome.status, editing: editing, project: true))
                close()
            } catch {
                self.error = PlanStore.shared.handle(error, reason: .project) ?? ItemCopy.error(error)
            }
        }
    }
}
