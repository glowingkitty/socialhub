// Create or edit an event in the refined design: one sheet with the essentials, and a page of its own for
// the time, the place and each optional thing. "Save" on a page only goes back; nothing is sent before
// "Create" or "Save changes".
//
// Web counterpart: frontend/src/lib/components/EventSheet.tsx
import SwiftUI
import SocialHubKit

struct RefinedEventSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced
    @Bindable var form: EventForm
    let close: () -> Void
    @State private var phase = RefinedSheetPhase()
    @State private var confirming = false

    private var main: Bool { form.page == .main }
    private var type: PictureType { .of(category: form.event?.category ?? "", interests: form.tags) }

    var body: some View {
        ZStack {
            RefinedSheet(title: title, picture: AnyView(EventCover(form: form, type: type)), pictureHeight: 150, tint: Color.rgba(type.colour),
                         footer: AnyView(footer), closeDisabled: form.saving, closeLabel: main ? nil : L10n.Common.back,
                         pictureControl: form.compact ? nil : AnyView(cover), closeIdentifier: main ? "item-composer-close" : "event-page-back",
                         identifier: "event-composer", close: closeOrBack) {
                page
            }
            .environment(phase)
            // The space form is a layer of its own (no native sheet).
            if form.addingSpace {
                SpaceComposer(space: nil, close: { form.addingSpace = false }, requirePoint: true) { created in
                    form.online = false
                    form.choose(created)
                }
                .transition(.opacity)
            }
        }
        .holdsSectionModal()
        .task {
            // The tags suggested from title and description count on the first page already.
            if form.tagDraft.matcher == nil { form.tagDraft.matcher = TagMatcher.currentVocabulary() }
        }
    }

    private var title: String {
        switch form.page {
        case .main: form.editing ? L10n.Events.editEvent : L10n.Events.newEvent
        case .when: L10n.Events.when
        case .place: L10n.Events.`where`
        case .signup: L10n.Events.signupPage
        case .tags: L10n.Interests.tags
        case .ticket: L10n.Events.ticketAndLink
        case .invite: L10n.Events.invite
        }
    }

    @ViewBuilder private var page: some View {
        switch form.page {
        case .main: EventMainPage(form: form, leave: leave)
        case .when: EventWhenPage(form: form)
        case .place: EventPlacePage(form: form)
        case .signup: EventSignupPage(form: form)
        case .tags: TagEditor(draft: $form.tagDraft, title: form.title, description: form.text, gathering: true, sheet: true)
        case .ticket: EventTicketPage(form: form)
        case .invite: EventInvitePage(form: form)
        }
    }

    /// Stays while another page is open, so an edited photo keeps its original.
    private var cover: some View {
        ItemMediaField(label: L10n.Events.addCoverShort, max: 1, entries: $form.media, busy: $form.busy, onPicture: true)
            .opacity(main ? 1 : 0)
            .allowsHitTesting(main)
            .accessibilityHidden(!main)
            .disabled(form.saving)
    }

    // MARK: Buttons

    private var footer: some View {
        VStack(spacing: 12) {
            if confirming, main {
                question
            } else {
                if !form.error.isEmpty { RefinedFormNotice(text: form.error) }
                buttons
            }
        }
    }

    /// Two buttons, never one that changes: a tap on "Save" must not end as a tap on "Create".
    @ViewBuilder private var buttons: some View {
        if main {
            HStack(spacing: 12) {
                if form.editing, form.event?.own == true {
                    RefinedRoundButton(icon: .trash2, label: L10n.Events.deleteEvent, tone: .surface, size: 56, iconSize: 26,
                                       identifier: "event-delete") { confirming = true }
                        .disabled(form.saving)
                }
                RefinedMainButton(title: saveTitle, icon: .check, name: saveName, identifier: "event-save") {
                    form.submit(model, close: leave)
                }
                .disabled(form.saving || form.busy || form.title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .id("main")
        } else {
            RefinedMainButton(title: L10n.Common.save, icon: .check, identifier: "event-page-save", action: form.leavePage)
                .id("page")
        }
    }

    private var saveTitle: String {
        if form.saving { return L10n.Events.saving }
        return form.editing ? L10n.Common.save : L10n.Events.create
    }

    private var saveName: String? {
        if form.saving { return nil }
        return form.editing ? L10n.Events.saveChanges : L10n.Events.createEvent
    }

    private var question: some View {
        VStack(spacing: 12) {
            RefinedFormNotice(text: L10n.Events.deleteConfirmBody, identifier: "event-delete-question")
            HStack(spacing: 10) {
                RefinedSmallButton(title: L10n.Events.keepIt, wide: true, identifier: "event-delete-keep") { confirming = false }
                RefinedSmallButton(title: L10n.Common.delete, kind: .danger, wide: true, name: L10n.Events.deleteEvent,
                                   identifier: "event-delete-confirm") {
                    confirming = false
                    form.delete(model) {
                        leave()
                        // The page of the event that is gone.
                        animate(reduced, Motion.page(reduced:)) { model.pop() }
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Events.deleteConfirmTitle)
    }

    // MARK: Closing

    private func closeOrBack() {
        if main { leave() } else { form.leavePage() }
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

/// The chosen cover, else the drawing for what the event is about.
private struct EventCover: View {
    @Environment(AppModel.self) private var model
    let form: EventForm
    let type: PictureType

    var body: some View {
        Color.clear.overlay { picture }.clipped()
    }

    @ViewBuilder private var picture: some View {
        switch form.media.first {
        case .new(let media):
            DraftMediaThumb(url: model.postDraft.files.url(media, .thumb))
        case .kept(_, let attachment?, _):
            LocalPostImage(attachment: attachment)
        case .kept, nil:
            Image(type.asset).resizable().scaledToFill()
        }
    }
}
