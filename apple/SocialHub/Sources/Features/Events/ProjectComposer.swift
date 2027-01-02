// Create or edit a project: title, description, photos and videos (prepared on this device like
// posts), optional links (up to five) and who sees it (everyone, people you've met, close
// friends). Plus the layer that shows the event/project composers and their report dialog
// above the shell.
//
// Web counterparts: frontend/src/lib/components/ProjectComposer.tsx, ItemComposer.css,
// ReportDialog.tsx (noun), EventDetailParts.tsx (report), ProjectDetail.tsx (report).
// The fields themselves: ProjectForm.swift.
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
        case .requests(let id):
            HostRequestsSheet(eventId: id, close: close)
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
    let close: () -> Void
    @State private var form: ProjectForm

    init(project: Project?, close: @escaping () -> Void) {
        self.close = close
        _form = State(initialValue: ProjectForm(project: project))
    }

    var body: some View {
        Group {
            if RefinedDesign.isOn { RefinedProjectSheet(form: form, close: close) } else { ProjectSteps(form: form, close: close) }
        }
        .onAppear { form.load(model) }
    }
}

/// Today's form.
private struct ProjectSteps: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Bindable var form: ProjectForm
    let close: () -> Void

    var body: some View {
        ItemComposerCard(label: form.editing ? L10n.Events.editProject : L10n.Events.createProject, identifier: "project-composer", close: close, bottomSheet: !form.editing) {
            ItemHeading(text: form.editing ? L10n.Events.editProject : ItemCopy.projectHeading)
            if !form.editing {
                ProgressView(value: Double(form.step + 1), total: 3)
                    .tint(theme.accent).accessibilityLabel(L10n.Events.creationProgress)
            }
            if form.editing || form.step == 0 {
                ItemTextField(label: L10n.Events.projectName, identifier: "project-title", text: $form.title)
                ItemTextField(label: L10n.Events.fieldDescription, identifier: "project-description", text: $form.text, limit: 4000, multiline: true)
                ItemCheck(label: L10n.Events.projectDateOptional, checked: form.hasDate, identifier: "project-has-date") { form.hasDate.toggle() }
                if form.hasDate {
                    ItemField(label: L10n.Events.projectDate, identifier: "project-date") {
                        DatePicker(L10n.Events.projectDate, selection: $form.start).labelsHidden().datePickerStyle(.compact)
                    }
            }
            ItemTextField(label: L10n.Events.projectPlaceOptional, identifier: "project-location", text: $form.place, limit: 300)
            }
            if form.editing || form.step == 1 {
                ItemMediaField(label: L10n.Events.addPhotosVideos, max: min(10, PostMediaLimits.maxImages), entries: $form.media, busy: $form.busy)
                linksField
                TagEditor(draft: $form.tagDraft, title: form.title, description: form.text)
            }
            if form.editing || form.step == 2 {
                VStack(alignment: .leading, spacing: 6) {
                    ItemLegend(text: L10n.Events.whoCanSee)
                    ForEach(ItemCopy.projectAudiences, id: \.audience) { option in
                        ItemRadio(label: option.label, hint: option.hint, audience: AudienceKind(item: option.audience),
                              selected: form.audience == option.audience,
                                  enabled: !form.editing || form.audience == option.audience,
                                  identifier: "audience-\(option.audience.rawValue)") { form.audience = option.audience }
                    }
                }
            }
            if let stage = form.stage, stage != .done, stage != .preparing {
                Text(ItemCopy.progress(stage, project: true)).font(.lexend(14.4)).foregroundStyle(theme.ink)
                    .accessibilityIdentifier("item-status")
            }
            if !form.error.isEmpty { ItemError(text: form.error) }
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                ItemButton(title: !form.editing && form.step > 0 ? L10n.Common.back : L10n.Common.cancel, kind: .plain, identifier: "project-cancel") {
                    if !form.editing && form.step > 0 { form.error = ""; form.step -= 1 } else { close() }
                }.disabled(form.saving)
                ItemButton(title: !form.editing && form.step < 2 ? L10n.Common.continue : form.saving ? L10n.Events.saving : form.editing ? L10n.Events.saveChanges : L10n.Events.createProject, kind: .primary, identifier: "project-save") {
                    form.submit(model, close: close)
                }
                    .disabled(form.saving || form.busy || form.title.trimmingCharacters(in: .whitespaces).isEmpty)
                    .opacity(form.saving || form.busy || form.title.trimmingCharacters(in: .whitespaces).isEmpty ? 0.5 : 1)
            }
        }
    }

    private var linksField: some View {
        VStack(alignment: .leading, spacing: 10) {
            ItemLegend(text: L10n.Events.linksOptional)
            ForEach(Array(form.links.enumerated()), id: \.element.id) { entry in
                let index = entry.offset
                let number = L10nFormat.number(index + 1)
                HStack(alignment: .bottom, spacing: 8) {
                    ItemTextField(label: L10n.Events.linkNumber(number: number), identifier: "project-link-\(index + 1)",
                                  text: Binding(get: { form.links[safe: index]?.url ?? "" }, set: { if form.links.indices.contains(index) { form.links[index].url = $0 } }),
                                  limit: 2000, url: true)
                    ItemTextField(label: L10n.Events.linkLabel, identifier: "project-link-label-\(index + 1)",
                                  text: Binding(get: { form.links[safe: index]?.label ?? "" }, set: { if form.links.indices.contains(index) { form.links[index].label = $0 } }),
                                  limit: 80)
                    Button { form.links.remove(at: index) } label: {
                        Text(verbatim: "×").font(.lexend(18)).foregroundStyle(theme.ink).frame(width: 44, height: 44)
                            .background(Circle().fill(theme.surfaceSoft))
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(L10n.Events.removeLink(number: number))
                    .accessibilityIdentifier("project-link-remove-\(index + 1)")
                }
            }
            if form.links.count < 5 {
                ItemButton(title: L10n.Events.addLink, identifier: "project-add-link") { form.links.append(ProjectForm.EditableLink(url: "", label: "")) }
            }
        }
    }
}
