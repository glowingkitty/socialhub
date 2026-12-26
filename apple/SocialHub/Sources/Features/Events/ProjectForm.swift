// What a project form holds and how it is loaded, checked, saved and deleted, for today's form and the
// refined one.
//
// Web counterpart: frontend/src/lib/components/ProjectComposer.tsx (`ProjectComposerForm`)
import Foundation
import SwiftUI
import SocialHubKit

@MainActor @Observable
final class ProjectForm {
    /// The optional things of the refined form, one open at a time.
    enum Panel: String { case media, links, tags, date, place }

    struct EditableLink: Identifiable, Equatable {
        let id = UUID()
        var url: String
        var label: String
    }

    let project: Project?
    var step = 0
    var panel: Panel?
    var title = ""
    var text = ""
    var links: [EditableLink] = []
    var audience: ItemAudience = .everyone
    var media: [ItemMediaEntry] = []
    var busy = false
    var saving = false
    var stage: PostingStage?
    var error = ""
    var tagDraft = TagDraft()
    var hasDate = false
    var start = Date()
    var place = ""
    private var loaded = false

    init(project: Project?) {
        self.project = project
    }

    var editing: Bool { project != nil }
    /// Today's form asks in three steps; the refined one is a single page.
    private var stepped: Bool { !RefinedDesign.isOn && !editing }
    var tags: [String] { tagDraft.tags(title: title, description: text) }
    var ready: Bool { !saving && !busy && !title.trimmingCharacters(in: .whitespaces).isEmpty }

    func toggle(_ next: Panel) {
        if next == .links && links.isEmpty { links.append(EditableLink(url: "", label: "")) }
        panel = panel == next ? nil : next
    }

    func delete(_ model: AppModel, done: @escaping () -> Void) {
        guard let project, !saving else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await model.deleteProject(project.id)
                model.notify(L10n.Events.projectDeleted)
                done()
            } catch {
                self.error = ItemCopy.error(error)
            }
        }
    }

    func load(_ model: AppModel) {
        guard !loaded else { return }
        loaded = true
        let body = project?.body
        title = body?.title ?? project?.title ?? ""
        text = body?.text ?? project?.description ?? ""
        if let date = body?.startsAt.flatMap({ SharedFormatters.parseISO($0) }) { start = date; hasDate = true }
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

    func submit(_ model: AppModel, close: @escaping () -> Void) {
        guard !saving, !busy else { return }
        error = ""
        if stepped && step == 0 { step = 1; return }
        let kept = links.filter { !$0.url.trimmingCharacters(in: .whitespaces).isEmpty }
        if kept.contains(where: { !ItemLinks.validHttps($0.url) }) {
            error = ItemCopy.message("invalid_link")
            panel = .links
            return
        }
        if stepped && step == 1 { step = 2; return }
        let tags = tagDraft.tags(title: title, description: text)
        let body = ProjectBody(title: title.trimmingCharacters(in: .whitespacesAndNewlines), text: text.trimmingCharacters(in: .whitespacesAndNewlines),
                               links: kept.isEmpty ? nil : kept.map { ItemLink(url: $0.url.trimmingCharacters(in: .whitespaces),
                                                                               label: $0.label.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0.label.trimmingCharacters(in: .whitespaces)) },
                               interests: tags.isEmpty ? nil : tags,
                               startsAt: hasDate ? SharedFormatters.isoSeconds(start) : nil,
                               location: place.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : place.trimmingCharacters(in: .whitespacesAndNewlines))
        saving = true
        Task {
            defer { saving = false; stage = nil }
            do {
                let outcome = try await model.saveProject(body, audience: audience, media: media.map(\.ref), id: project?.id) { self.stage = $0 }
                if outcome.blocked { error = ItemCopy.blocked(outcome.reason, project: true); return }
                model.notify(ItemCopy.saved(status: outcome.status, editing: editing, project: true))
                close()
            } catch {
                self.error = PlanStore.shared.handle(error, reason: .project) ?? ItemCopy.error(error)
            }
        }
    }
}
