// Create or edit an event: title, description, start and end in this device's time zone (the
// OS date and time pickers), a cover photo or video prepared like post media, and a physical
// address (required unless the event is online, which first gently suggests meeting in person;
// L10n.Events.findOnMap uses MapKit search). An external event keeps the link the person pasted,
// never opened. Who sees it: everyone (default), people you've met, close friends or invited
// connections; private events are end-to-end encrypted by the core.
//
// Address and sign-ups (docs/specs/events-projects.md "Address and sign-ups"): a public event's
// host chooses who sees the address (new events: only people who sign up; everyone else sees an
// area circle), whether each sign-up needs approval, and text questions for the sign-up form,
// each required or optional.
//
// "Is it one of these?" (creating only): 300 ms after typing a title of 3+ characters (with the
// start once changed and the map point once found) it suggests at most five public events of
// other people; picking one opens that event instead (SocialHubKit SimilarEvents).
//
// Web counterparts: frontend/src/lib/components/EventComposer.tsx, ItemComposer.css,
// ItemMediaField.tsx, frontend/src/lib/gatherings.ts (wording, itemError),
// frontend/src/lib/similar-events.ts. The fields themselves: EventForm.swift.
import SwiftUI
import SocialHubKit

struct EventComposer: View {
    /// "Is it one of these?", to scroll there.
    static let similarId = "event-similar"
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced
    let close: () -> Void
    @State private var form: EventForm

    init(event: EventItem?, close: @escaping () -> Void) {
        self.close = close
        _form = State(initialValue: EventForm(event: event))
    }

    var body: some View {
        ScrollViewReader { reader in
            Group {
                if RefinedDesign.isOn { RefinedEventSheet(form: form, close: close) } else { EventSteps(form: form, close: close) }
            }
            // Existing events appear while the person looks at the button: bring them into view and say so.
            .onChange(of: form.similar) { _, found in
                guard !found.isEmpty else { return }
                AccessibilityNotification.Announcement("\(SimilarEvents.heading) \(SimilarEvents.hint)").post() // i18n-ignore: two translated sentences
                Task { withAnimation(reduced ? nil : .easeInOut(duration: 0.3)) { reader.scrollTo(Self.similarId, anchor: .center) } }
            }
        }
            .onAppear { form.load(model) }
            .onChange(of: form.audience) { form.stopComparing() }
            .onDisappear { form.stopComparing() }
            .task(id: form.sharedLink) {
                guard let link = form.sharedLink else { return }
                let found = await EventPageLookup.read(link)
                guard !Task.isCancelled else { return }
                form.applyShared(found)
            }
    }

    /// A message whose tagged part (`<link>…</link>`) is underlined; the whole text is tappable.
    static func linkUnderlined(_ message: String) -> Text {
        L10n.segments(message).reduce(Text(verbatim: "")) { text, segment in
            segment.tag == nil ? text + Text(verbatim: segment.text) : text + Text(verbatim: segment.text).underline()
        }
    }
}

/// Today's form: three steps for a new event, everything at once when editing.
private struct EventSteps: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Bindable var form: EventForm
    let close: () -> Void

    var body: some View {
        ItemComposerCard(label: form.editing ? L10n.Events.editEvent : L10n.Events.createEvent, identifier: "event-composer", close: close, bottomSheet: !form.editing) {
            ItemHeading(text: form.editing ? L10n.Events.editEvent : ItemCopy.createHeading)
            if !form.editing {
                ProgressView(value: Double(form.step + 1), total: 3)
                    .tint(theme.accent).accessibilityLabel(L10n.Events.creationProgress)
            }
            if form.editing || form.step == 0 {
                ItemTextField(label: L10n.Events.fieldName, identifier: "event-title", text: $form.title)
                if !form.lookupStatus.isEmpty { ItemHint(text: form.lookupStatus, identifier: "event-share-lookup") }
                ItemTextField(label: L10n.Events.fieldDescription, identifier: "event-description", text: $form.text, limit: 4000, multiline: true)
                if !form.parentOptions(model).isEmpty || !form.parentEventId.isEmpty { conferencePicker }
                when
            }
            if form.editing || form.step == 1 {
                ItemMediaField(label: L10n.Events.addCover, max: 1, entries: $form.media, busy: $form.busy)
                where_
                ItemCheck(label: L10n.Events.ticketRequiredCheck, checked: form.ticketRequired, identifier: "event-ticket-required") { form.ticketRequired.toggle() }
                ItemCheck(label: ItemCopy.externalCheck, checked: form.external, identifier: "event-external") { form.external.toggle() }
                if form.external {
                    ItemTextField(label: L10n.Events.externalPageLink, identifier: "event-external-url", text: $form.externalUrl, limit: 2000, url: true)
                    ItemHint(text: ItemCopy.externalHint)
            }
            TagEditor(draft: $form.tagDraft, title: form.title, description: form.text, gathering: true)
            }
            if form.editing || form.step == 2 {
                if !form.online { addressChoice }
                signupField
                audienceField
            }
            if !form.similar.isEmpty { similarField.id(EventComposer.similarId) }
            let status = ItemCopy.progress(form.stage)
            if !status.isEmpty {
                Text(status).font(.lexend(14.4)).foregroundStyle(theme.ink).accessibilityIdentifier("item-status")
            }
            if !form.error.isEmpty { ItemError(text: form.error) }
            footer
        }
    }

    // MARK: Is it one of these?

    private var similarField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(SimilarEvents.heading).font(.lexend(15.2, .bold)).foregroundStyle(theme.ink)
            Text(SimilarEvents.hint).font(.lexend(12.8)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(form.similar) { item in
                    Button { pick(item) } label: { similarRow(item) }
                        .buttonStyle(.pressableFlat)
                        .accessibilityLabel(L10n.Events.openTitle(title: item.title))
                        .accessibilityIdentifier("event-similar-\(item.id)")
                }
            }
            ItemButton(title: SimilarEvents.dismiss, kind: .outline, identifier: "event-similar-dismiss") { form.submit(model, close: close) }
                .disabled(form.saving || form.busy)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.accentSoft))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(SimilarEvents.heading)
        .accessibilityIdentifier("event-similar")
    }

    private func similarRow(_ item: EventItem) -> some View {
        let card = model.gatheringCard(item)
        let place = item.body?.online != nil ? L10n.Events.online : [item.venue, item.address].filter { !$0.isEmpty }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.joined(separator: ", ")
        return HStack(spacing: 10) {
            Group {
                if let cover = card.cover {
                    LocalPostImage(attachment: cover, thumbnail: true)
                } else if !item.image.isEmpty {
                    WebPhoto(path: item.image, placeholderKey: "event/\(item.id)") // i18n-ignore: no words (ids, values or translated parts)
                } else {
                    theme.surfaceSoft
                }
            }
            .frame(width: 44, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.lexend(14.4, .bold)).foregroundStyle(theme.ink).lineLimit(1)
                Text([item.date, item.time].filter { !$0.isEmpty }.joined(separator: " · ")).font(.lexend(12.8)).foregroundStyle(theme.muted).lineLimit(1)
                if !place.isEmpty { Text(place).font(.lexend(12.8)).foregroundStyle(theme.muted).lineLimit(1) }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(theme.line, lineWidth: 1))
    }

    /// Opens the existing event instead of creating a duplicate (web `openExisting`).
    private func pick(_ item: EventItem) {
        close()
        model.openSimilarEvent(item)
    }

    // MARK: Sections

    private var when: some View {
        VStack(alignment: .leading, spacing: 10) {
            ItemLegend(text: L10n.Events.when)
            HStack(spacing: 12) {
                dateRow(L10n.Events.startDate, $form.start, .date, id: "event-start-date")
                dateRow(L10n.Events.startTime, $form.start, .hourAndMinute, id: "event-start-time")
            }
            HStack(spacing: 12) {
                dateRow(L10n.Events.endDate, $form.end, .date, id: "event-end-date")
                dateRow(L10n.Events.endTime, $form.end, .hourAndMinute, id: "event-end-time")
            }
            ItemHint(text: ItemDates.zoneHint(form.zone), identifier: "event-zone")
        }
        .onChange(of: form.start) { old, value in
            // Like the web: moving the start keeps the duration.
            let length = form.end.timeIntervalSince(old)
            if length > 0 { form.end = value.addingTimeInterval(length) } else if form.end <= value { form.end = value.addingTimeInterval(7200) }
        }
    }

    private func dateRow(_ label: String, _ value: Binding<Date>, _ components: DatePickerComponents, id: String) -> some View {
        ItemField(label: label, identifier: id) {
            DatePicker(label, selection: value, displayedComponents: components)
                .labelsHidden()
                .datePickerStyle(.compact)
                .environment(\.timeZone, TimeZone(identifier: form.zone) ?? .current)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var conferencePicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            ItemLegend(text: L10n.Events.parentPicker)
            ItemRadio(label: L10n.Events.standalone, selected: form.parentEventId.isEmpty, identifier: "standalone-event") {
                form.parentEventId = ""
            }
            ForEach(form.parentOptions(model)) { parent in
                ItemRadio(label: parent.title, selected: parent.id == form.parentEventId,
                          identifier: "conference-\(parent.id)") { form.parentEventId = parent.id }
            }
        }
    }

    private var where_: some View {
        VStack(alignment: .leading, spacing: 10) {
            ItemLegend(text: L10n.Events.`where`)
            HStack(spacing: 18) {
                ItemRadio(label: L10n.Events.atAddress, selected: !form.online, identifier: "event-where-address") { form.online = false }
                    .fixedSize()
                ItemRadio(label: L10n.Events.online, selected: form.online, identifier: "event-where-online") { form.online = true }
                    .fixedSize()
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L10n.Events.`where`)
            if form.online {
                nudge
                ItemTextField(label: L10n.Events.onlineLink, identifier: "event-online-url", text: $form.onlineUrl, limit: 2000, url: true)
            } else {
                spacePicker
            }
        }
        // The space form is a layer of its own, like the composers in ItemSheetLayer (no native sheet).
        .overlay {
            if form.addingSpace {
                SpaceComposer(space: nil, close: { form.addingSpace = false }, requirePoint: true) { created in form.choose(created) }
                    .background(theme.page.ignoresSafeArea())
                    .transition(.opacity)
            }
        }
    }

    @State private var spaceQuery = ""

    /// The space an in-person event happens at: search or nearby, or a new space with a real address.
    @ViewBuilder private var spacePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let id = form.point?.spaceId, !id.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "mappin.circle.fill").foregroundStyle(theme.ink).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(form.point?.label ?? form.address).font(.lexend(15.2, .bold)).foregroundStyle(theme.ink)
                        Text(form.address).font(.lexend(13.6)).foregroundStyle(theme.muted)
                    }
                    Spacer(minLength: 8)
                    ItemButton(title: L10n.Events.spaceChange, kind: .outline, identifier: "event-space-change") {
                        form.point = nil
                        form.address = ""
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(L10n.Events.spaceChosen)
                .accessibilityIdentifier("event-space-chosen")
            } else {
                ItemTextField(label: L10n.Events.space, identifier: "event-space-search", text: $spaceQuery, limit: 120)
                ItemHint(text: spaceQuery.trimmingCharacters(in: .whitespaces).isEmpty ? L10n.Events.spacesNearby : L10n.Events.spacesFound)
                let choices = EventSpace.choices(model.catalogSpaces, query: spaceQuery, from: model.hereCenter)
                if choices.isEmpty {
                    ItemHint(text: ItemCopy.nothingFound)
                } else {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(choices) { space in
                            Button { form.choose(space) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(space.title).font(.lexend(14.4, .bold)).foregroundStyle(theme.ink)
                                    Text([space.address, space.city ?? ""].filter { !$0.isEmpty }.joined(separator: ", "))
                                        .font(.lexend(13)).foregroundStyle(theme.muted)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .padding(.horizontal, 10)
                                .background(RoundedRectangle(cornerRadius: 10).fill(theme.surfaceSoft))
                            }
                            .buttonStyle(.pressableFlat)
                            .accessibilityIdentifier("event-space-\(space.id)")
                        }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(L10n.Events.spacesNearby)
                }
                ItemButton(title: L10n.Events.spaceAdd, kind: .outline, identifier: "event-space-add") { form.addingSpace = true }
                ItemHint(text: L10n.Events.spaceRequiredHint)
            }
        }
    }

    /// Who sees the address: offered for public events only (web `address-choice`).
    @ViewBuilder private var addressChoice: some View {
        if form.audience == .everyone {
            VStack(alignment: .leading, spacing: 6) {
                ItemLegend(text: ItemCopy.addressChoiceLegend)
                ForEach(ItemCopy.addressChoices, id: \.0) { choice in
                    ItemRadio(label: choice.1, hint: choice.2, selected: form.addressFor == choice.0,
                              identifier: "event-address-\(choice.0.rawValue)") { form.addressFor = choice.0 }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(ItemCopy.addressChoiceLegend)
            .accessibilityIdentifier("address-choice")
        } else {
            ItemHint(text: ItemCopy.addressPrivateHint)
        }
    }

    /// Approval and the sign-up form's questions (web `signup-settings`).
    private var signupField: some View {
        VStack(alignment: .leading, spacing: 8) {
            ItemLegend(text: ItemCopy.signupLegend)
            ItemCheck(label: ItemCopy.approvalLabel, checked: form.approval, identifier: "event-approval") { form.approval.toggle() }
            ItemHint(text: ItemCopy.approvalHint)
            Text(ItemCopy.questionsLabel).font(.lexend(14.4, .bold)).foregroundStyle(theme.ink)
            ForEach(Array(form.questions.enumerated()), id: \.element.id) { entry in
                let index = entry.offset
                let number = L10nFormat.number(index + 1)
                VStack(alignment: .leading, spacing: 4) {
                    ItemTextField(label: L10n.Events.questionNumber(number: number), identifier: "event-question-\(index)",
                                  text: Binding(get: { form.questions[safe: index]?.text ?? "" },
                                                set: { if form.questions.indices.contains(index) { form.questions[index].text = $0 } }),
                                  limit: ItemCopy.maxQuestion)
                    HStack(spacing: 12) {
                        ItemCheck(label: ItemCopy.requiredLabel, checked: entry.element.required, identifier: "event-question-required-\(index)") {
                            if form.questions.indices.contains(index) { form.questions[index].required.toggle() }
                        }
                        .fixedSize()
                        Spacer(minLength: 0)
                        ItemButton(title: L10n.Common.remove, kind: .plain, identifier: "event-question-remove-\(index)") {
                            if form.questions.indices.contains(index) { form.questions.remove(at: index) }
                        }
                        .accessibilityLabel(L10n.Events.removeQuestion(number: number))
                    }
                }
            }
            if form.questions.count < ItemCopy.maxQuestions {
                ItemButton(title: ItemCopy.addQuestion, kind: .outline, identifier: "event-add-question") {
                    form.questions.append(SignupQuestion(id: ItemValidation.questionId(form.questions), text: "", required: true))
                }
            }
            ItemHint(text: ItemCopy.questionsHint)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ItemCopy.signupLegend)
        .accessibilityIdentifier("signup-settings")
    }

    private var nudge: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(ItemCopy.onlineNudgeTitle).font(.lexend(15.2, .bold)).foregroundStyle(theme.ink)
            Text(ItemCopy.onlineNudge).font(.lexend(14.4)).foregroundStyle(theme.ink).fixedSize(horizontal: false, vertical: true)
            ItemButton(title: ItemCopy.meetInPerson, kind: .outline, identifier: "event-meet-in-person") { form.online = false }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.accentSoft))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ItemCopy.onlineNudgeTitle)
        .accessibilityIdentifier("event-online-nudge")
    }

    private var audienceField: some View {
        VStack(alignment: .leading, spacing: 6) {
            ItemLegend(text: L10n.Events.whoCanSee)
            ForEach(ItemCopy.eventAudiences, id: \.audience) { option in
                ItemRadio(label: option.label, hint: option.hint, audience: AudienceKind(item: option.audience),
                          selected: form.audience == option.audience,
                          enabled: !form.editing || form.audience == option.audience,
                          identifier: "audience-\(option.audience.rawValue)") { form.audience = option.audience }
            }
            if form.editing { ItemHint(text: ItemCopy.editAudience) }
            if form.audience == .invited {
                let people = model.invitableConnections
                VStack(alignment: .leading, spacing: 0) {
                    if people.isEmpty {
                        ItemHint(text: ItemCopy.noConnections)
                    } else {
                        ForEach(people) { person in
                            ItemCheck(label: person.name, checked: form.invitees.contains(person.id), identifier: "invite-\(person.id)") {
                                if let index = form.invitees.firstIndex(of: person.id) { form.invitees.remove(at: index) } else { form.invitees.append(person.id) }
                            }
                        }
                    }
                }
                .padding(.leading, 30)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(L10n.Events.invite)
                .accessibilityIdentifier("event-invitees")
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 12) {
            if form.audience == .everyone {
                EventComposer.linkUnderlined(L10n.Events.publicChecked)
                    .font(.lexend(12.8)).foregroundStyle(theme.muted)
                    .onTapGesture { model.guest.legalDoc = .guidelines }
                    .accessibilityAddTraits(.isLink)
                    .accessibilityIdentifier("event-guidelines")
            } else {
                ItemHint(text: ItemCopy.privateFooter)
            }
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                ItemButton(title: !form.editing && form.step > 0 ? L10n.Common.back : L10n.Common.cancel, kind: .plain, identifier: "event-cancel") {
                    if !form.editing && form.step > 0 { form.error = ""; form.step -= 1 } else { close() }
                }
                    .disabled(form.saving)
                ItemButton(title: !form.editing && form.step < 2 ? L10n.Common.continue : form.saving ? L10n.Events.saving : form.editing ? L10n.Events.saveChanges : L10n.Events.createEvent, kind: .primary, identifier: "event-save") {
                    form.submit(model, close: close)
                }
                    .disabled(form.saving || form.busy || form.title.trimmingCharacters(in: .whitespaces).isEmpty)
                    .opacity(form.saving || form.busy || form.title.trimmingCharacters(in: .whitespaces).isEmpty ? 0.5 : 1)
            }
        }
    }
}

/// Bare composer states for the screenshot comparison (`-SHEventComposer online|external|invited|similar`),
/// matching the web reference states event-composer-online/-external/-invited/-similar.
enum PreviewFlag {
    static var variant: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-SHEventComposer"), args.indices.contains(index + 1) else { return nil }
        return args[index + 1]
    }
    static var online: Bool { variant == "online" }
    static var external: Bool { variant == "external" }
    static var invited: Bool { variant == "invited" }
    /// A typed title that the demo's events match ("Is it one of these?"), web state event-composer-similar.
    static var similar: Bool { variant == "similar" }
}
