// Create or edit a project in the refined design: everything on one page. Round buttons open the links,
// tags, date and place below them; only "Create" or "Save" sends anything.
//
// Web counterpart: frontend/src/lib/components/ProjectComposer.tsx (`REFINED`), ProjectOpen.css (`project-form`)
import SwiftUI
import SocialHubKit

struct RefinedProjectSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced
    @Bindable var form: ProjectForm
    let close: () -> Void
    @State private var phase = RefinedSheetPhase()
    @State private var confirming = false
    @State private var look: PictureLook?

    private var type: PictureType { .of(category: "", interests: form.tags) }

    var body: some View {
        RefinedSheet(title: form.editing ? L10n.Events.editProject : L10n.Events.newProject, picture: AnyView(cover), pictureHeight: 150,
                     tint: Color.rgba(look?.tint ?? type.colour), footer: AnyView(footer), closeDisabled: form.saving,
                     staysOnOutsideTap: form.editing, pictureControl: AnyView(camera), closeIdentifier: "item-composer-close",
                     identifier: "project-composer", close: leave) {
            ProjectFields(form: form)
        }
        .environment(phase)
        .holdsSectionModal()
        .task {
            // The tags suggested from title and description count at once.
            if form.tagDraft.matcher == nil { form.tagDraft.matcher = TagMatcher.currentVocabulary() }
        }
        .onChange(of: form.media.first?.id) { look = nil }
    }

    // MARK: Picture

    private var cover: some View {
        ProjectFormCover(form: form, type: type) { look = $0 }
    }

    private var camera: some View {
        let count = form.media.count
        return Button { form.toggle(.media) } label: {
            CoverPill(icon: .camera, title: count > 0 ? L10nFormat.number(count) : L10n.Events.addPhotosVideos)
        }
        .buttonStyle(.pressableFlat)
        .disabled(form.saving)
        .accessibilityLabel(L10n.Events.addPhotosVideos)
        .accessibilityValue(count > 0 ? L10nFormat.number(count) : "")
        .accessibilityAddTraits(form.panel == .media ? .isSelected : [])
        .accessibilityIdentifier("project-media")
    }

    // MARK: Buttons

    private var footer: some View {
        VStack(spacing: 12) {
            if confirming {
                question
            } else {
                if !form.error.isEmpty { RefinedFormNotice(text: form.error) }
                buttons
            }
        }
    }

    private var buttons: some View {
        HStack(spacing: 12) {
            if form.project?.own == true {
                RefinedRoundButton(icon: .trash2, label: L10n.Events.deleteProject, tone: .surface, size: 56, iconSize: 26,
                                   identifier: "project-delete") { confirming = true }
                    .disabled(form.saving)
            }
            RefinedMainButton(title: saveTitle, icon: .check, name: saveName, identifier: "project-save") {
                form.submit(model, close: leave)
            }
            .disabled(!form.ready)
        }
    }

    private var saveTitle: String {
        if form.saving { return L10n.Events.saving }
        return form.editing ? L10n.Common.save : L10n.Events.createShort
    }

    private var saveName: String? {
        if form.saving { return nil }
        return form.editing ? L10n.Events.saveChanges : L10n.Events.createProject
    }

    private var question: some View {
        VStack(spacing: 12) {
            RefinedFormNotice(text: L10n.Events.deleteProjectBody, identifier: "project-delete-question")
            HStack(spacing: 10) {
                RefinedSmallButton(title: L10n.Events.keepIt, wide: true, identifier: "project-delete-keep") { confirming = false }
                RefinedSmallButton(title: L10n.Common.delete, kind: .danger, wide: true, name: L10n.Events.deleteProject,
                                   identifier: "project-delete-confirm", action: delete)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Events.deleteProjectTitle)
        .accessibilityIdentifier("project-delete-dialog")
    }

    private func delete() {
        confirming = false
        form.delete(model) {
            leave()
            // The page of the project that is gone.
            animate(reduced, Motion.page(reduced:)) { model.pop() }
        }
    }

    /// Slides away first.
    private func leave() {
        guard !phase.closing else { return }
        phase.closing = true
        Task {
            try? await Task.sleep(for: .seconds(RefinedSheetPhase.duration))
            close()
        }
    }
}

/// The first picture chosen or kept, else what the project shows already or the drawing for its tags.
private struct ProjectFormCover: View {
    @Environment(AppModel.self) private var model
    let form: ProjectForm
    let type: PictureType
    let look: (PictureLook?) -> Void

    var body: some View {
        Color.clear.overlay { picture }.clipped()
    }

    @ViewBuilder private var picture: some View {
        if case .new(let media)? = form.media.first {
            DraftMediaThumb(url: model.postDraft.files.url(media, .thumb))
        } else {
            GatheringPicture(pictures: pictures, thumbnail: false, onLook: look)
        }
    }

    private var pictures: GatheringPictures {
        if case .kept(_, let attachment?, _)? = form.media.first {
            return GatheringPictures(images: [.cover(attachment)], type: type, own: true)
        }
        guard let project = form.project, (project.mediaCount ?? 0) == 0 else { return GatheringPictures(type: type) }
        var shown = model.gatheringPictures(project)
        shown.type = type
        return shown
    }
}

// MARK: Fields

private struct ProjectFields: View {
    @Environment(\.reducedMotion) private var reduced
    @Bindable var form: ProjectForm

    var body: some View {
        VStack(spacing: 18) {
            media
            RefinedFormField(label: L10n.Events.projectName, text: $form.title, kind: .title, identifier: "project-title")
            RefinedFormField(label: L10n.Events.fieldDescription, text: $form.text, limit: 4000, kind: .text, identifier: "project-description")
            options
            panel
            let status = form.stage == nil ? "" : ItemCopy.progress(form.stage, project: true)
            if !status.isEmpty { RefinedFormHint(status, identifier: "item-status") }
        }
    }

    /// Stays while it is closed, so photos go on preparing and an edited one keeps its original.
    private var media: some View {
        let open = form.panel == .media
        return ItemMediaField(label: L10n.Events.addPhotosVideos, max: min(10, PostMediaLimits.maxImages), entries: $form.media, busy: $form.busy)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: open ? nil : 0, alignment: .top)
            .clipped()
            .opacity(open ? 1 : 0)
            .allowsHitTesting(open)
            .accessibilityHidden(!open)
            .disabled(form.saving)
            .padding(.bottom, open ? 0 : -18)
    }

    /// Beside each other where they fit, else below each other.
    private var options: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                tools
                Spacer(minLength: 0)
                audience
            }
            VStack(spacing: 12) {
                HStack(spacing: 8) { tools }
                audience
            }
        }
    }

    @ViewBuilder private var tools: some View {
        tool(.links, icon: .link, label: L10n.Events.linksOptional, count: form.links.filter { !$0.url.isEmpty }.count)
        tool(.tags, icon: .tag, label: L10n.Interests.tags, count: form.tags.count)
        tool(.date, icon: .calendar, label: L10n.Events.projectDateOptional, on: form.hasDate)
        tool(.place, icon: .mapPin, label: L10n.Events.projectPlaceOptional, on: !form.place.isEmpty)
    }

    private func tool(_ panel: ProjectForm.Panel, icon: LucideIcon, label: String, on: Bool = false, count: Int = 0) -> some View {
        RefinedFormOption(icon: icon, label: label, on: on || form.panel == panel, count: count, identifier: "project-tool-\(panel.rawValue)") {
            animate(reduced, Motion.small(reduced:)) { form.toggle(panel) }
        }
    }

    private var audience: some View {
        RefinedFormAudience(label: L10n.Events.whoCanSee, options: ItemCopy.projectAudiences, selection: form.audience, fixed: form.editing) {
            form.audience = $0
        }
        .fixedSize()
    }

    @ViewBuilder private var panel: some View {
        switch form.panel {
        case .links: ProjectLinksPanel(form: form)
        case .tags: TagEditor(draft: $form.tagDraft, title: form.title, description: form.text, sheet: true)
        case .date: date
        case .place:
            RefinedFormField(label: L10n.Events.projectPlaceOptional, text: $form.place, limit: 300, icon: .mapPin, identifier: "project-location")
        case .media, nil: EmptyView()
        }
    }

    private var date: some View {
        VStack(spacing: 12) {
            RefinedFormGroup {
                RefinedFormSwitch(icon: .calendar, title: L10n.Events.projectDateOptional, identifier: "project-has-date", isOn: form.hasDate) {
                    form.hasDate = $0
                }
            }
            if form.hasDate {
                DatePicker(L10n.Events.projectDate, selection: $form.start)
                    .labelsHidden()
                    .datePickerStyle(.compact)
                    .accessibilityIdentifier("project-date")
            }
        }
    }
}

private struct ProjectLinksPanel: View {
    @Bindable var form: ProjectForm

    var body: some View {
        VStack(spacing: 10) {
            ForEach($form.links) { link in
                let number = L10nFormat.number(position(link.wrappedValue))
                HStack(alignment: .top, spacing: 8) {
                    VStack(spacing: 8) {
                        RefinedFormField(label: L10n.Events.linkNumber(number: number), placeholder: "https://", // i18n-ignore: URL scheme
                                         text: link.url, limit: 2000, kind: .url, identifier: "project-link-\(number)")
                        RefinedFormField(label: L10n.Events.linkLabel, text: link.label, limit: 80, identifier: "project-link-label-\(number)")
                    }
                    RefinedRoundButton(icon: .x, label: L10n.Events.removeLink(number: number), identifier: "project-link-remove-\(number)") {
                        let id = link.wrappedValue.id
                        form.links.removeAll { $0.id == id }
                    }
                }
            }
            if form.links.count < 5 {
                RefinedFormAdd(icon: .plus, title: L10n.Events.addLink, identifier: "project-add-link") {
                    form.links.append(ProjectForm.EditableLink(url: "", label: ""))
                }
            }
        }
    }

    private func position(_ link: ProjectForm.EditableLink) -> Int {
        (form.links.firstIndex { $0.id == link.id } ?? 0) + 1
    }
}
