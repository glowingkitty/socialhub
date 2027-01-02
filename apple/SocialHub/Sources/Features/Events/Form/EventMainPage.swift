// The first page of the refined event sheet: name, description, when, where, the optional things as round
// buttons and who can see it.
//
// Web counterpart: frontend/src/lib/components/EventSheet.tsx (`main`)
import SwiftUI
import SocialHubKit

struct EventMainPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Bindable var form: EventForm
    let leave: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            if !form.lookupStatus.isEmpty { RefinedFormHint(form.lookupStatus, identifier: "event-share-lookup") }
            RefinedFormField(label: L10n.Events.fieldName, text: $form.title, kind: .title, identifier: "event-title")
            if !form.similar.isEmpty { similar.id(EventComposer.similarId) }
            RefinedFormField(label: L10n.Events.fieldDescription, placeholder: L10n.Events.whatHappens, text: $form.text, limit: 4000,
                             kind: .text, identifier: "event-description")
            when
            place
            options
            hint
            if form.compact { RefinedFormHint(form.externalUrl, identifier: "event-external-url") }
            let status = ItemCopy.progress(form.stage)
            if !status.isEmpty { RefinedFormHint(status, identifier: "item-status") }
        }
    }

    // MARK: Is it one of these?

    private var similar: some View {
        VStack(spacing: 8) {
            Text(SimilarEvents.heading).font(RefinedText.bodyStrong).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
            RefinedFormHint(SimilarEvents.hint)
            ForEach(form.similar) { item in
                RefinedFormRow(title: item.title, note: note(item), end: .chevronRight, name: L10n.Events.openTitle(title: item.title),
                               identifier: "event-similar-\(item.id)", action: { open(item) }) {
                    GatheringPicture(pictures: model.gatheringPictures(item))
                }
            }
            RefinedFormAdd(icon: .check, title: SimilarEvents.dismiss, identifier: "event-similar-dismiss") {
                form.submit(model, close: leave)
            }
            .disabled(form.saving || form.busy)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(SimilarEvents.heading)
        .accessibilityIdentifier("event-similar")
    }

    private func note(_ item: EventItem) -> String {
        var place = L10n.Events.online
        if item.body?.online == nil {
            place = item.venue == item.address ? item.venue : [item.venue, item.address].filter { !$0.isEmpty }.joined(separator: ", ")
        }
        return [item.date, item.time, place].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// Opens the existing event instead of creating a duplicate.
    private func open(_ item: EventItem) {
        leave()
        model.openSimilarEvent(item)
    }

    // MARK: When and where

    private var when: some View {
        let days = form.days
        return HStack(spacing: 10) {
            EventWhenButton(icon: .calendar, title: days.range ?? days.day, name: L10n.Events.whenDate(date: days.range ?? days.day),
                            identifier: "event-date") { form.page = .when }
            EventWhenButton(icon: .clock, title: "\(days.startTime) – \(days.endTime)", // i18n-ignore: range punctuation
                            name: L10n.Events.whenTime(start: days.startTime, end: days.endTime), identifier: "event-time") { form.page = .when }
        }
    }

    @ViewBuilder private var place: some View {
        if form.online {
            RefinedFormRow(icon: .video, title: L10n.Events.online, note: form.onlineUrl.isEmpty ? L10n.Events.onlineLink : form.onlineUrl,
                           identifier: "event-place") { form.page = .place }
        } else if let point = form.point, let id = point.spaceId, !id.isEmpty {
            RefinedFormRow(title: point.label ?? form.address, note: form.address, identifier: "event-place", action: { form.page = .place }) {
                if let space = model.space(id) {
                    GatheringPicture(pictures: model.gatheringPictures(space))
                } else {
                    RefinedFormIconPicture(icon: .mapPin)
                }
            }
        } else {
            RefinedFormRow(icon: .mapPin, title: L10n.Events.`where`, note: L10n.Events.chooseSpace, identifier: "event-place") { form.page = .place }
        }
    }

    // MARK: Optional things and who can see it

    /// Beside each other where they fit, else below each other.
    private var options: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                icons
                Spacer(minLength: 0)
                audience
            }
            VStack(spacing: 12) {
                HStack(spacing: 8) { icons }
                audience
            }
        }
    }

    @ViewBuilder private var icons: some View {
        if !form.compact {
            RefinedFormOption(icon: .tag, label: L10n.Interests.tags, count: form.tags.count, identifier: "event-tags") { form.page = .tags }
            RefinedFormOption(icon: .ticket, label: L10n.Events.ticketAndLink,
                              on: form.ticketRequired || form.external || !form.parentEventId.isEmpty, identifier: "event-ticket") { form.page = .ticket }
            RefinedFormOption(icon: .clipboardList, label: L10n.Events.signupPage, on: form.approval || !form.questions.isEmpty || form.audience == .everyone && form.who == .plus,
                              identifier: "event-signup-settings") { form.page = .signup }
            if !form.editing || form.audience == .invited {
                RefinedFormOption(icon: .userPlus, label: L10n.Events.invite, on: form.audience == .invited,
                                  count: form.audience == .invited ? form.invitees.count : 0, identifier: "event-invite") { form.page = .invite }
            }
        }
    }

    private var audience: some View {
        RefinedFormAudience(label: L10n.Events.whoCanSee, options: ItemCopy.eventAudiences, selection: form.audience, fixed: form.editing) { chosen in
            form.audience = chosen
            form.invitees = []
        }
        .fixedSize()
    }

    /// Who that is, and what it means for the event.
    @ViewBuilder private var hint: some View {
        let option = ItemCopy.eventAudiences.first { $0.audience == form.audience }
        VStack(spacing: 2) {
            if let option {
                RefinedFormHint(Text(option.label).bold() + Text(verbatim: " · ") + Text(option.hint), identifier: "event-audience-hint")
            }
            if form.editing {
                RefinedFormHint(L10n.Events.audienceFixed)
            } else if form.audience == .everyone {
                RefinedFormHint(EventComposer.linkUnderlined(L10n.Events.publicChecked), identifier: "event-guidelines")
                    .contentShape(Rectangle())
                    .onTapGesture { model.guest.legalDoc = .guidelines }
                    .accessibilityAddTraits(.isLink)
            } else {
                RefinedFormHint(L10n.Events.privateEncrypted)
            }
        }
    }
}

/// Date or time, half as wide as the sheet.
private struct EventWhenButton: View {
    @Environment(\.theme) private var theme
    @Environment(\.refinedField) private var field
    let icon: LucideIcon
    let title: String
    let name: String
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                RefinedIcon(icon, size: 20).foregroundStyle(theme.accent)
                Text(title).font(RefinedText.bodyStrong).foregroundStyle(theme.ink)
                    .lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(field ?? theme.surface, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(name)
        .accessibilityIdentifier(identifier)
    }
}
