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
// frontend/src/lib/similar-events.ts
import SwiftUI
import SocialHubKit

struct EventComposer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let event: EventItem?
    let close: () -> Void

    @State private var step = 0
    @State private var title = ""
    @State private var text = ""
    @State private var start = Date()
    @State private var end = Date()
    @State private var online = false
    @State private var address = ""
    @State private var point: EventPlace?
    @State private var found: [MeetingPlace]?
    @State private var searching = false
    @State private var onlineUrl = ""
    @State private var external = false
    @State private var externalUrl = ""
    @State private var audience: ItemAudience = .everyone
    @State private var invitees: [String] = []
    @State private var media: [ItemMediaEntry] = []
    @State private var busy = false
    @State private var saving = false
    @State private var stage: PostingStage?
    @State private var error = ""
    @State private var loaded = false
    @State private var tagDraft = TagDraft()
    /// The start as the composer opened: the date counts for suggestions once it changed.
    @State private var initialStart: Date?
    @State private var similar: [EventItem] = []
    @State private var dismissed = false
    @State private var addressFor: AddressVisibility = .attendees
    @State private var parentEventId = ""
    @State private var approval = false
    /// "Ticket required" (any event; shown as a badge).
    @State private var ticketRequired = false
    @State private var questions: [SignupQuestion] = []
    /// Shared into SocialHub (Features/Share): the link whose page this device reads for title,
    /// date and place, and what that read says.
    @State private var sharedLink: URL?
    @State private var sharedTitle = ""
    @State private var lookupStatus = ""

    private var editing: Bool { event != nil }
    private var zone: String { (editing ? event?.body?.timezone : nil) ?? TimeZone.current.identifier }

    var body: some View {
        ItemComposerCard(label: editing ? L10n.Events.editEvent : L10n.Events.createEvent, identifier: "event-composer", close: close, bottomSheet: !editing) {
            ItemHeading(text: editing ? L10n.Events.editEvent : ItemCopy.createHeading)
            if !editing {
                ProgressView(value: Double(step + 1), total: 3)
                    .tint(theme.accent).accessibilityLabel(L10n.Events.creationProgress)
            }
            if editing || step == 0 {
                ItemTextField(label: L10n.Events.fieldName, identifier: "event-title", text: $title)
                if !lookupStatus.isEmpty { ItemHint(text: lookupStatus, identifier: "event-share-lookup") }
                if !editing && !dismissed && !similar.isEmpty { similarField }
                ItemTextField(label: L10n.Events.fieldDescription, identifier: "event-description", text: $text, limit: 4000, multiline: true)
                if !parentOptions.isEmpty || !parentEventId.isEmpty { conferencePicker }
                when
            }
            if editing || step == 1 {
                ItemMediaField(label: L10n.Events.addCover, max: 1, entries: $media, busy: $busy)
                where_
                ItemCheck(label: L10n.Events.ticketRequiredCheck, checked: ticketRequired, identifier: "event-ticket-required") { ticketRequired.toggle() }
                ItemCheck(label: ItemCopy.externalCheck, checked: external, identifier: "event-external") { external.toggle() }
                if external {
                    ItemTextField(label: L10n.Events.externalPageLink, identifier: "event-external-url", text: $externalUrl, limit: 2000, url: true)
                    ItemHint(text: ItemCopy.externalHint)
            }
            TagEditor(draft: $tagDraft, title: title, description: text, gathering: true)
            }
            if editing || step == 2 {
                if !online { addressChoice }
                signupField
                audienceField
            }
            let status = ItemCopy.progress(stage)
            if !status.isEmpty {
                Text(status).font(.lexend(14.4)).foregroundStyle(theme.ink).accessibilityIdentifier("item-status")
            }
            if !error.isEmpty { ItemError(text: error) }
            footer
        }
        .onAppear(perform: load)
        .task(id: sharedLink) {
            guard let link = sharedLink else { return }
            let found = await EventPageLookup.read(link)
            guard !Task.isCancelled else { return }
            applyShared(found)
        }
        .task(id: similarQuery) {
            guard let query = similarQuery else { similar = []; return }
            try? await Task.sleep(nanoseconds: UInt64(SimilarEvents.debounceMs) * 1_000_000)
            guard !Task.isCancelled else { return }
            let found = await model.similarEvents(query)
            if !Task.isCancelled { similar = found }
        }
    }

    /// What the suggestions search for (nil: no search). Web `EventComposer` similar effect.
    private var similarQuery: SimilarEvents.Query? {
        guard loaded, !editing, !dismissed, SimilarEvents.shouldSearch(title) else { return nil }
        let tz = TimeZone(identifier: zone) ?? .current
        let dated = initialStart.map { $0 != start } ?? false
        let place = online ? nil : point
        return SimilarEvents.Query(title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                                   startsAt: dated ? ItemDates.rfc3339(start, timeZone: tz) : nil,
                                   latE6: place?.latE6, lonE6: place?.lonE6)
    }

    // MARK: Is it one of these?

    private var similarField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(SimilarEvents.heading).font(.lexend(15.2, .bold)).foregroundStyle(theme.ink)
            Text(SimilarEvents.hint).font(.lexend(12.8)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(similar) { item in
                    Button { pick(item) } label: { similarRow(item) }
                        .buttonStyle(.pressableFlat)
                        .accessibilityLabel(L10n.Events.openTitle(title: item.title))
                        .accessibilityIdentifier("event-similar-\(item.id)")
                }
            }
            ItemButton(title: SimilarEvents.dismiss, kind: .outline, identifier: "event-similar-dismiss") { dismissed = true; similar = [] }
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
                dateRow(L10n.Events.startDate, $start, .date, id: "event-start-date")
                dateRow(L10n.Events.startTime, $start, .hourAndMinute, id: "event-start-time")
            }
            HStack(spacing: 12) {
                dateRow(L10n.Events.endDate, $end, .date, id: "event-end-date")
                dateRow(L10n.Events.endTime, $end, .hourAndMinute, id: "event-end-time")
            }
            ItemHint(text: ItemDates.zoneHint(zone), identifier: "event-zone")
        }
        .onChange(of: start) { old, value in
            // Like the web: moving the start keeps the duration.
            let length = end.timeIntervalSince(old)
            if length > 0 { end = value.addingTimeInterval(length) } else if end <= value { end = value.addingTimeInterval(7200) }
        }
    }

    private func dateRow(_ label: String, _ value: Binding<Date>, _ components: DatePickerComponents, id: String) -> some View {
        ItemField(label: label, identifier: id) {
            DatePicker(label, selection: value, displayedComponents: components)
                .labelsHidden()
                .datePickerStyle(.compact)
                .environment(\.timeZone, TimeZone(identifier: zone) ?? .current)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var parentOptions: [EventItem] {
        model.catalogEvents.filter { item in
            item.id != event?.id && item.parentEventId == nil && item.body != nil
                && (item.own == true || item.hostId == model.state.me.id)
        }
    }

    private var conferencePicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            ItemLegend(text: L10n.Events.parentPicker)
            ItemRadio(label: L10n.Events.standalone, selected: parentEventId.isEmpty, identifier: "standalone-event") {
                parentEventId = ""
            }
            ForEach(parentOptions) { parent in
                ItemRadio(label: parent.title, selected: parent.id == parentEventId,
                          identifier: "conference-\(parent.id)") { parentEventId = parent.id }
            }
        }
    }

    private var where_: some View {
        VStack(alignment: .leading, spacing: 10) {
            ItemLegend(text: L10n.Events.`where`)
            HStack(spacing: 18) {
                ItemRadio(label: L10n.Events.atAddress, selected: !online, identifier: "event-where-address") { online = false }
                    .fixedSize()
                ItemRadio(label: L10n.Events.online, selected: online, identifier: "event-where-online") { online = true }
                    .fixedSize()
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L10n.Events.`where`)
            if online {
                nudge
                ItemTextField(label: L10n.Events.onlineLink, identifier: "event-online-url", text: $onlineUrl, limit: 2000, url: true)
            } else {
                spacePicker
            }
        }
        // The space form is a layer of its own, like the composers in ItemSheetLayer (no native sheet).
        .overlay {
            if addingSpace {
                SpaceComposer(space: nil, close: { addingSpace = false }, requirePoint: true) { created in choose(created) }
                    .background(theme.page.ignoresSafeArea())
                    .transition(.opacity)
            }
        }
    }

    @State private var spaceQuery = ""
    @State private var addingSpace = false

    /// The space an in-person event happens at: search or nearby, or a new space with a real address.
    @ViewBuilder private var spacePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let id = point?.spaceId, !id.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "mappin.circle.fill").foregroundStyle(theme.ink).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(point?.label ?? address).font(.lexend(15.2, .bold)).foregroundStyle(theme.ink)
                        Text(address).font(.lexend(13.6)).foregroundStyle(theme.muted)
                    }
                    Spacer(minLength: 8)
                    ItemButton(title: L10n.Events.spaceChange, kind: .outline, identifier: "event-space-change") {
                        point = nil
                        address = ""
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
                            Button { choose(space) } label: {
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
                ItemButton(title: L10n.Events.spaceAdd, kind: .outline, identifier: "event-space-add") { addingSpace = true }
                ItemHint(text: L10n.Events.spaceRequiredHint)
            }
        }
    }

    @State private var settingAddress = false

    /// Who sees the address: offered for public events only (web `address-choice`).
    @ViewBuilder private var addressChoice: some View {
        if audience == .everyone {
            VStack(alignment: .leading, spacing: 6) {
                ItemLegend(text: ItemCopy.addressChoiceLegend)
                ForEach(ItemCopy.addressChoices, id: \.0) { choice in
                    ItemRadio(label: choice.1, hint: choice.2, selected: addressFor == choice.0,
                              identifier: "event-address-\(choice.0.rawValue)") { addressFor = choice.0 }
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
            ItemCheck(label: ItemCopy.approvalLabel, checked: approval, identifier: "event-approval") { approval.toggle() }
            ItemHint(text: ItemCopy.approvalHint)
            Text(ItemCopy.questionsLabel).font(.lexend(14.4, .bold)).foregroundStyle(theme.ink)
            ForEach(Array(questions.enumerated()), id: \.element.id) { entry in
                let index = entry.offset
                let number = L10nFormat.number(index + 1)
                VStack(alignment: .leading, spacing: 4) {
                    ItemTextField(label: L10n.Events.questionNumber(number: number), identifier: "event-question-\(index)",
                                  text: Binding(get: { questions[safe: index]?.text ?? "" },
                                                set: { if questions.indices.contains(index) { questions[index].text = $0 } }),
                                  limit: ItemCopy.maxQuestion)
                    HStack(spacing: 12) {
                        ItemCheck(label: ItemCopy.requiredLabel, checked: entry.element.required, identifier: "event-question-required-\(index)") {
                            if questions.indices.contains(index) { questions[index].required.toggle() }
                        }
                        .fixedSize()
                        Spacer(minLength: 0)
                        ItemButton(title: L10n.Common.remove, kind: .plain, identifier: "event-question-remove-\(index)") {
                            if questions.indices.contains(index) { questions.remove(at: index) }
                        }
                        .accessibilityLabel(L10n.Events.removeQuestion(number: number))
                    }
                }
            }
            if questions.count < ItemCopy.maxQuestions {
                ItemButton(title: ItemCopy.addQuestion, kind: .outline, identifier: "event-add-question") {
                    questions.append(SignupQuestion(id: ItemValidation.questionId(questions), text: "", required: true))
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
            ItemButton(title: ItemCopy.meetInPerson, kind: .outline, identifier: "event-meet-in-person") { online = false }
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
                          selected: audience == option.audience,
                          enabled: !editing || audience == option.audience,
                          identifier: "audience-\(option.audience.rawValue)") { audience = option.audience }
            }
            if editing { ItemHint(text: ItemCopy.editAudience) }
            if audience == .invited {
                let people = model.invitableConnections
                VStack(alignment: .leading, spacing: 0) {
                    if people.isEmpty {
                        ItemHint(text: ItemCopy.noConnections)
                    } else {
                        ForEach(people) { person in
                            ItemCheck(label: person.name, checked: invitees.contains(person.id), identifier: "invite-\(person.id)") {
                                if let index = invitees.firstIndex(of: person.id) { invitees.remove(at: index) } else { invitees.append(person.id) }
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

    /// A message whose tagged part (`<link>…</link>`) is underlined; the whole text is tappable.
    static func linkUnderlined(_ message: String) -> Text {
        L10n.segments(message).reduce(Text(verbatim: "")) { text, segment in
            segment.tag == nil ? text + Text(verbatim: segment.text) : text + Text(verbatim: segment.text).underline()
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 12) {
            if audience == .everyone {
                Self.linkUnderlined(L10n.Events.publicChecked)
                    .font(.lexend(12.8)).foregroundStyle(theme.muted)
                    .onTapGesture { model.guest.legalDoc = .guidelines }
                    .accessibilityAddTraits(.isLink)
                    .accessibilityIdentifier("event-guidelines")
            } else {
                ItemHint(text: ItemCopy.privateFooter)
            }
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                ItemButton(title: !editing && step > 0 ? L10n.Common.back : L10n.Common.cancel, kind: .plain, identifier: "event-cancel") {
                    if !editing && step > 0 { error = ""; step -= 1 } else { close() }
                }
                    .disabled(saving)
                ItemButton(title: !editing && step < 2 ? L10n.Common.continue : saving ? L10n.Events.saving : editing ? L10n.Events.saveChanges : L10n.Events.createEvent, kind: .primary, identifier: "event-save") {
                    submit()
                }
                    .disabled(saving || busy || title.trimmingCharacters(in: .whitespaces).isEmpty)
                    .opacity(saving || busy || title.trimmingCharacters(in: .whitespaces).isEmpty ? 0.5 : 1)
            }
        }
    }

    // MARK: Actions

    private func load() {
        guard !loaded else { return }
        loaded = true
        let body = event?.body
        title = body?.title ?? event?.title ?? (PreviewFlag.similar ? "Crafting night" : "") // i18n-ignore: sample event title
        if !editing && (PreviewFlag.online || PreviewFlag.external || PreviewFlag.invited) {
            title = "Board games" // i18n-ignore: sample event title
            step = PreviewFlag.invited ? 2 : 1
        }
        text = body?.text ?? event?.description ?? ""
        tagDraft.added = (body?.interests ?? event?.interests ?? [])
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        let defaultStart = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        start = ItemDates.date(body?.startsAt ?? event?.startsAt) ?? defaultStart
        end = ItemDates.date(body?.endsAt ?? event?.endsAt) ?? start.addingTimeInterval(7200)
        initialStart = start
        online = body?.online != nil || PreviewFlag.online
        address = body?.place?.address ?? event?.address ?? ""
        point = body?.place
        onlineUrl = body?.online?.url ?? ""
        external = body?.external != nil || event?.externalUrl != nil || PreviewFlag.external
        externalUrl = body?.external?.url ?? event?.externalUrl ?? ""
        audience = event?.audience ?? (PreviewFlag.invited ? .invited : .everyone)
        invitees = event?.invitees ?? []
        // Existing events keep their choice (no visibility: shown to everyone); new ones start hidden.
        addressFor = editing ? (body?.place?.visibility ?? .everyone) : .attendees
        parentEventId = body?.parentEventId ?? ""
        approval = body?.signup?.approval ?? false
        ticketRequired = body?.ticketRequired ?? event?.ticketRequired ?? false
        questions = body?.signup?.questions ?? []
        if let event, event.cover != nil {
            let attachment = model.itemAttachments(event.id).first
            media = [.kept(index: 0, attachment: attachment, video: event.cover == "video")]
        }
        // "Create event here" on a space page: that space is the event's place.
        if !editing, let space = model.eventPresetSpace {
            model.eventPresetSpace = nil
            choose(space)
        }
        // A link shared into SocialHub: an external event with that link; the page is read on
        // this device next (`applyShared`), never by the server.
        if !editing, let shared = model.sharedEventDraft {
            model.sharedEventDraft = nil
            external = true
            externalUrl = shared.link.absoluteString
            title = shared.title ?? ""
            sharedTitle = title
            text = shared.text ?? ""
            sharedLink = shared.link
            lookupStatus = L10n.ShareIn.lookingUp
        }
    }

    /// Fills what the page provides into fields the person hasn't changed yet.
    private func applyShared(_ found: EventPageMetadata?) {
        guard let found else {
            lookupStatus = L10n.ShareIn.lookupFailed
            return
        }
        if let value = found.title, title == sharedTitle { title = String(value.prefix(200)) }
        if let value = found.description, text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            text = String(value.prefix(4000))
        }
        if let startsAt = found.startsAt, start == initialStart {
            start = startsAt
            end = found.endsAt.flatMap { $0 > startsAt ? $0 : nil } ?? startsAt.addingTimeInterval(7200)
            initialStart = startsAt
        }
        if let place = found.place, address.isEmpty {
            address = place
        } else if found.online, found.place == nil, address.isEmpty {
            online = true
            if onlineUrl.isEmpty { onlineUrl = externalUrl }
        }
        lookupStatus = L10n.ShareIn.lookupDone
    }

    private func choose(_ space: SpaceItem) {
        settingAddress = true
        let place = EventSpace.place(at: space)
        address = place.address
        point = place
        DispatchQueue.main.async { settingAddress = false }
    }

    private func submit() {
        guard !saving, !busy else { return }
        error = ""
        guard end > start else { error = ItemCopy.message("invalid_event_time"); return }
        if !editing && step == 0 { step = 1; return }
        if let problem = EventSpace.problem(place: point, online: online, known: { id in model.space(id) != nil }) {
            error = ItemCopy.message(problem); return
        }
        if online && !ItemLinks.validHttps(onlineUrl) { error = ItemCopy.message("online_link_required"); return }
        if external && !ItemLinks.validHttps(externalUrl) { error = ItemCopy.message("invalid_external_link"); return }
        if !editing && step == 1 { step = 2; return }
        if audience == .invited && invitees.isEmpty { error = ItemCopy.message("invites_required"); return }
        let tz = TimeZone(identifier: zone) ?? .current
        if questions.contains(where: { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            error = ItemCopy.message("question_required"); return
        }
        let place = online ? nil : EventPlace(address: address.trimmingCharacters(in: .whitespaces), label: point?.label,
                                              latE6: point?.latE6, lonE6: point?.lonE6,
                                              visibility: audience == .everyone ? addressFor : nil,
                                              spaceId: point?.spaceId, osmId: point?.osmId)
        let cleaned = questions.map { SignupQuestion(id: $0.id, text: $0.text.trimmingCharacters(in: .whitespacesAndNewlines), required: $0.required) }
        let signup = approval || !cleaned.isEmpty ? EventSignup(approval: approval, questions: cleaned) : nil
        let body = EventBody(title: title.trimmingCharacters(in: .whitespacesAndNewlines), text: text.trimmingCharacters(in: .whitespacesAndNewlines),
                             startsAt: ItemDates.rfc3339(start, timeZone: tz), endsAt: ItemDates.rfc3339(end, timeZone: tz), timezone: zone,
                             place: place, online: online ? ItemLink(url: onlineUrl.trimmingCharacters(in: .whitespaces)) : nil,
                             external: external ? ItemLink(url: externalUrl.trimmingCharacters(in: .whitespaces)) : nil,
                             interests: tagDraft.tags(title: title, description: text), signup: signup, parentEventId: parentEventId.isEmpty ? nil : parentEventId,
                             ticketRequired: ticketRequired ? true : nil)
        saving = true
        Task {
            defer { saving = false; stage = nil }
            do {
                let outcome = try await model.saveEvent(body, audience: audience, invitees: audience == .invited ? invitees : [],
                                                        media: media.map(\.ref), id: event?.id) { stage = $0 }
                if outcome.blocked { error = ItemCopy.blocked(outcome.reason, project: false); return }
                model.notify(ItemCopy.saved(status: outcome.status, editing: editing, project: false))
                close()
                if !editing {
                    model.openEvent(outcome.id)
                    // The `event` moment for notification permission (docs/specs/notification-permission.md).
                    NotificationAskFlow.shared.moment(.event)
                }
            } catch {
                self.error = PlanStore.shared.handle(error, reason: .event) ?? ItemCopy.error(error)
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
