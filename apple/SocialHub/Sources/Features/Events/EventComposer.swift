// Create or edit an event: title, description, start and end in this device's time zone (the
// OS date and time pickers), a cover photo or video prepared like post media, and a physical
// address (required unless the event is online, which first gently suggests meeting in person;
// "Find on the map" uses MapKit search). An external event keeps the link the person pasted,
// never opened. Who sees it: everyone (default), people you've met, close friends or invited
// connections; private events are end-to-end encrypted by the core.
//
// Web counterparts: frontend/src/lib/components/EventComposer.tsx, ItemComposer.css,
// ItemMediaField.tsx, frontend/src/lib/gatherings.ts (wording, itemError)
import SwiftUI
import SocialHubKit

struct EventComposer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let event: EventItem?
    let close: () -> Void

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
    @State private var interests: [OwnInterest] = []

    private var editing: Bool { event != nil }
    private var zone: String { (editing ? event?.body?.timezone : nil) ?? TimeZone.current.identifier }

    var body: some View {
        ItemComposerCard(label: editing ? "Edit event" : "Create event", identifier: "event-composer", close: close) {
            ItemHeading(text: editing ? "Edit event" : ItemCopy.createHeading)
            ItemTextField(label: "Event name", identifier: "event-title", text: $title)
            ItemTextField(label: "Description", identifier: "event-description", text: $text, limit: 4000, multiline: true)
            when
            ItemMediaField(label: "Add a cover photo or video", max: 1, entries: $media, busy: $busy)
            where_
            ItemCheck(label: ItemCopy.externalCheck, checked: external, identifier: "event-external") { external.toggle() }
            if external {
                ItemTextField(label: "Link to the event page", identifier: "event-external-url", text: $externalUrl, limit: 2000, url: true)
                ItemHint(text: ItemCopy.externalHint)
            }
            interestsField
            audienceField
            let status = ItemCopy.progress(stage)
            if !status.isEmpty {
                Text(status).font(.lexend(14.4)).foregroundStyle(theme.ink).accessibilityIdentifier("item-status")
            }
            if !error.isEmpty { ItemError(text: error) }
            footer
        }
        .onAppear(perform: load)
    }

    // MARK: Sections

    private var when: some View {
        VStack(alignment: .leading, spacing: 10) {
            ItemLegend(text: "When")
            HStack(spacing: 12) {
                dateRow("Start date", $start, .date, id: "event-start-date")
                dateRow("Start time", $start, .hourAndMinute, id: "event-start-time")
            }
            HStack(spacing: 12) {
                dateRow("End date", $end, .date, id: "event-end-date")
                dateRow("End time", $end, .hourAndMinute, id: "event-end-time")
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

    private var where_: some View {
        VStack(alignment: .leading, spacing: 10) {
            ItemLegend(text: "Where")
            HStack(spacing: 18) {
                ItemRadio(label: "At an address", selected: !online, identifier: "event-where-address") { online = false }
                    .fixedSize()
                ItemRadio(label: "Online", selected: online, identifier: "event-where-online") { online = true }
                    .fixedSize()
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Where")
            if online {
                nudge
                ItemTextField(label: "Link to join online", identifier: "event-online-url", text: $onlineUrl, limit: 2000, url: true)
            } else {
                HStack(alignment: .bottom, spacing: 10) {
                    ItemTextField(label: "Address", identifier: "event-address", text: $address, limit: 300)
                    ItemButton(title: searching ? "Searching…" : "Find on the map", kind: .outline, identifier: "event-find") { find() }
                        .disabled(searching || address.trimmingCharacters(in: .whitespaces).count < 3)
                        .opacity(address.trimmingCharacters(in: .whitespaces).count < 3 ? 0.5 : 1)
                }
                .onChange(of: address) { _, _ in if !settingAddress { point = nil; found = nil } }
                ItemHint(text: point != nil ? ItemCopy.onMap : ItemCopy.addressHint, identifier: "event-address-hint")
                if let found {
                    if found.isEmpty {
                        ItemHint(text: ItemCopy.nothingFound)
                    } else {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(Array(found.prefix(5).enumerated()), id: \.offset) { entry in
                                let place = entry.element
                                let label = [place.name, place.address ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
                                Button { choose(place, label: label) } label: {
                                    Text(label).font(.lexend(14.4)).foregroundStyle(theme.ink)
                                        .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                                        .padding(.horizontal, 10)
                                        .background(RoundedRectangle(cornerRadius: 10).fill(theme.surfaceSoft))
                                }
                                .buttonStyle(.pressableFlat)
                                .accessibilityIdentifier("event-place-\(entry.offset)")
                            }
                        }
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel("Places found")
                    }
                }
            }
        }
    }

    @State private var settingAddress = false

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

    /// Curated interest tags, at most five (web EventComposer/ProjectComposer "Interests (optional)").
    private var interestsField: some View {
        VStack(alignment: .leading, spacing: 10) {
            ItemLegend(text: "Interests (optional)")
            InterestPickerView(value: $interests, gathering: true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Interests (optional)")
        .accessibilityIdentifier("item-interests")
    }

    private var audienceField: some View {
        VStack(alignment: .leading, spacing: 6) {
            ItemLegend(text: "Who can see it")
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
                .accessibilityLabel("Invite")
                .accessibilityIdentifier("event-invitees")
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 12) {
            if audience == .everyone {
                (Text("Public events are checked against the ") + Text("community guidelines").underline() + Text("."))
                    .font(.lexend(12.8)).foregroundStyle(theme.muted)
                    .onTapGesture { model.guest.legalDoc = .guidelines }
                    .accessibilityAddTraits(.isLink)
                    .accessibilityIdentifier("event-guidelines")
            } else {
                ItemHint(text: ItemCopy.privateFooter)
            }
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                ItemButton(title: "Cancel", kind: .plain, identifier: "event-cancel", action: close)
                    .disabled(saving)
                ItemButton(title: saving ? "Saving…" : editing ? "Save changes" : "Create event", kind: .primary, identifier: "event-save") { submit() }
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
        title = body?.title ?? event?.title ?? ""
        text = body?.text ?? event?.description ?? ""
        interests = (body?.interests ?? event?.interests ?? []).map { OwnInterest(key: $0, visibility: .public) }
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
        let defaultStart = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: tomorrow) ?? tomorrow
        start = ItemDates.date(body?.startsAt ?? event?.startsAt) ?? defaultStart
        end = ItemDates.date(body?.endsAt ?? event?.endsAt) ?? start.addingTimeInterval(7200)
        online = body?.online != nil || PreviewFlag.online
        address = body?.place?.address ?? event?.address ?? ""
        point = body?.place.flatMap { $0.latE6 == nil ? nil : $0 }
        onlineUrl = body?.online?.url ?? ""
        external = body?.external != nil || event?.externalUrl != nil || PreviewFlag.external
        externalUrl = body?.external?.url ?? event?.externalUrl ?? ""
        audience = event?.audience ?? (PreviewFlag.invited ? .invited : .everyone)
        invitees = event?.invitees ?? []
        if let event, event.cover != nil {
            let attachment = model.itemAttachments(event.id).first
            media = [.kept(index: 0, attachment: attachment, video: event.cover == "video")]
        }
    }

    private func find() {
        let query = address.trimmingCharacters(in: .whitespaces)
        guard query.count >= 3 else { return }
        searching = true
        Task {
            found = (try? await PlaceLookup.search(query, near: model.hereCenter)) ?? []
            searching = false
        }
    }

    private func choose(_ place: MeetingPlace, label: String) {
        settingAddress = true
        if let street = place.address, !street.isEmpty, place.name != street { address = "\(place.name), \(street)" } else { address = label }
        if let lat = place.latitude, let lon = place.longitude {
            point = EventPlace(address: address, label: place.name.isEmpty ? nil : String(place.name.prefix(120)),
                               latE6: Int((lat * 1e6).rounded()), lonE6: Int((lon * 1e6).rounded()))
        }
        found = nil
        DispatchQueue.main.async { settingAddress = false }
    }

    private func submit() {
        guard !saving, !busy else { return }
        error = ""
        guard end > start else { error = ItemCopy.message("invalid_event_time"); return }
        if !online && address.trimmingCharacters(in: .whitespaces).count < 3 { error = ItemCopy.message("address_required"); return }
        if online && !ItemLinks.validHttps(onlineUrl) { error = ItemCopy.message("online_link_required"); return }
        if external && !ItemLinks.validHttps(externalUrl) { error = ItemCopy.message("invalid_external_link"); return }
        if audience == .invited && invitees.isEmpty { error = ItemCopy.message("invites_required"); return }
        let tz = TimeZone(identifier: zone) ?? .current
        let place = online ? nil : EventPlace(address: address.trimmingCharacters(in: .whitespaces), label: point?.label,
                                              latE6: point?.latE6, lonE6: point?.lonE6)
        let body = EventBody(title: title.trimmingCharacters(in: .whitespacesAndNewlines), text: text.trimmingCharacters(in: .whitespacesAndNewlines),
                             startsAt: ItemDates.rfc3339(start, timeZone: tz), endsAt: ItemDates.rfc3339(end, timeZone: tz), timezone: zone,
                             place: place, online: online ? ItemLink(url: onlineUrl.trimmingCharacters(in: .whitespaces)) : nil,
                             external: external ? ItemLink(url: externalUrl.trimmingCharacters(in: .whitespaces)) : nil,
                             interests: interests.isEmpty ? nil : interests.map(\.key))
        saving = true
        Task {
            defer { saving = false; stage = nil }
            do {
                let outcome = try await model.saveEvent(body, audience: audience, invitees: audience == .invited ? invitees : [],
                                                        media: media.map(\.ref), id: event?.id) { stage = $0 }
                if outcome.blocked { error = ItemCopy.blocked(outcome.reason, project: false); return }
                model.notify(ItemCopy.saved(status: outcome.status, editing: editing, project: false))
                close()
                if !editing { model.openEvent(outcome.id) }
            } catch {
                self.error = ItemCopy.error(error)
            }
        }
    }
}

/// Bare composer states for the screenshot comparison (`-SHEventComposer online|external|invited`),
/// matching the web reference states event-composer-online/-external/-invited.
enum PreviewFlag {
    static var variant: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let index = args.firstIndex(of: "-SHEventComposer"), args.indices.contains(index + 1) else { return nil }
        return args[index + 1]
    }
    static var online: Bool { variant == "online" }
    static var external: Bool { variant == "external" }
    static var invited: Bool { variant == "invited" }
}
