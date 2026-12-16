// Event detail: cover (with the "AI generated" label), title, who can see it, "Christopher and
// 2 others are going · 3 going · 1 interested", Join / Interested / Not going (pressing the
// current answer again leaves), date and time, the external link ("Tickets / details on lu.ma",
// opened only when tapped) or the online link, description, L10n.Events.whereMeeting (sample
// events: the venue opens the space) with a still map, your connections who are going (never a
// list of strangers), and Add to calendar; hosts edit, see who's coming and delete, others report.
// Address and sign-ups: an address only for people who sign up shows as an area circle with
// "Somewhere in this area"; joining opens the sign-up form when the host asked questions, and an
// event with approval reads "Ask to join", then "Waiting for the host" until the host decides.
// The host's list shows each sign-up's state and answers, with Accept and Decline.
// Phone: full screen under the top bar; large screens: inside the context pane.
//
// Web counterparts: frontend/src/lib/pages/EventsPage.tsx (selected / panel-only), EventsPage.css,
// frontend/src/lib/components/EventDetailParts.tsx (.css), CommunityMap.tsx (single place),
// frontend/src/lib/components/InterestChips.tsx
import SwiftUI
import SocialHubKit

struct EventDetailScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    @Environment(\.openURL) private var openURL
    let eventId: String

    @State private var removal: CatalogRemovalPresentation?
    @State private var showingRsvp = false
    @State private var answering = false
    @State private var confirming = false
    @State private var attendees: [ItemAttendee]?
    /// The last calendar file made (UI tests read its name; the share sheet shows it).
    @State private var calendarEntry = ""
    /// Added while this page is open (the stored set doesn't publish changes).
    @State private var justAdded: Set<String> = []

    private var query: String {
        if case .person(let id)? = model.currentRoutes.dropLast().last {
            return model.profileViews[id]?.eventsSearch ?? ""
        }
        return model.searches[.events] ?? ""
    }

    var body: some View {
        GatheringDetailPage(identifier: "event-detail") {
            if let event = model.event(eventId) { content(event) }
            else { GatheringUnavailable(kind: .event) }
        }
        .overlay { CatalogRemovalView(presentation: $removal) }
        .overlay {
            if showingRsvp, let event = model.event(eventId) {
                BottomSheet(title: L10n.Events.yourAnswer, close: { showingRsvp = false }) {
                    rsvp(event).frame(maxWidth: .infinity)
                }
                .accessibilityIdentifier("event-rsvp-sheet")
            }
        }
    }

    /// Your connections going (real events) or the sample's familiar faces (web `familiar`).
    private func familiar(_ event: EventItem) -> [String] {
        event.rsvp.map { $0.connectionsGoing.map(\.id) } ?? event.attendees
    }

    private func names(_ event: EventItem) -> [String] {
        if let rsvp = event.rsvp {
            return rsvp.connectionsGoing.map { model.person($0.id)?.name ?? $0.name }
        }
        return model.names(event.attendees)
    }

    private func attendingText(_ event: EventItem) -> String {
        let shown = names(event)
        if shown.isEmpty, let summary = ItemCopy.summary(event.rsvp) { return summary }
        let base = Gatherings.detailLabel(kind: .event, names: shown, going: event.going)
        guard !shown.isEmpty, let summary = ItemCopy.summary(event.rsvp) else { return base }
        return "\(base) · \(summary)" // i18n-ignore: no words (ids, values or translated parts)
    }

    private func content(_ event: EventItem) -> some View {
        VStack(spacing: 0) {
            cover(event)
            if GuestPreviewLabel.enabled, model.fixtures.events.contains(where: { $0.id == event.id }) {
                GuestPreviewLabel()
            }
            Text(SearchHighlight.text(event.title, query: query, theme: theme))
                .font(.lexend(24, .bold))
                .lineSpacing(0)
                .multilineTextAlignment(.center)
                .foregroundStyle(theme.ink)
                .padding(.horizontal, 11.2)
                .padding(.vertical, 16)
                .accessibilityAddTraits(.isHeader)
            Text([event.date, event.time, event.venue].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.lexend(16)).foregroundStyle(theme.muted).multilineTextAlignment(.center)
            if event.listingSource == nil {
                FamiliarRow(personIds: familiar(event), text: attendingText(event))
                    .padding(.top, 8)
                    .accessibilityIdentifier("event-attending")
            }
            FlowLayout(spacing: 12, alignCenter: true) {
                if event.listingSource == nil {
                    GatheringRoundAction(title: L10n.Events.rsvpControl, symbol: "checkmark.circle", identifier: "event-rsvp-open") {
                        showingRsvp = true
                    }
                }
                if !model.isFiller(event: event) {
                    GatheringShareButton(kind: "event", id: event.id, audience: event.audience ?? .everyone,
                                         authorId: event.hostId, own: isOwn(event), round: true)
                    GatheringRoundAction(title: L10n.Requests.catalogOptions, symbol: "ellipsis", identifier: "catalog-options") {
                    removal = .options(CatalogRemovalTarget(kind: .event, id: event.id))
                }
                }
                if event.addressHidden != true, event.body?.online == nil, event.parentEventId == nil, !event.address.isEmpty {
                    NavigateAction(place: MapDestination(name: event.venue, address: event.address,
                                                         latitude: event.latitude, longitude: event.longitude),
                                   identifier: "event-navigate")
                }
                if !model.isFiller(event: event) {
                    GatheringRoundAction(title: L10n.Events.addToCalendar,
                                         symbol: isAdded(event) ? "calendar.badge.checkmark" : "calendar",
                                         identifier: "event-calendar", selected: isAdded(event)) {
                        addToCalendar(event)
                    }
                }
            }
            .padding(.vertical, 16)
            if !calendarEntry.isEmpty {
                Text(calendarEntry).font(.lexend(1)).opacity(0.01).accessibilityIdentifier("event-calendar-entry")
            }
            if model.isFiller(event: event) { DummyHint(DemoFiller.Hint.event).padding(.bottom, 20) }
            if event.listingSource == nil {
                ItemBadges(audience: event.audience, status: event.status)
                if event.status != nil, let reason = event.moderationReason {
                    Text(reason).font(.lexend(14)).foregroundStyle(theme.muted).padding(.top, 6)
                }
                links(event)
            }
            information(event)
            if !model.isFiller(event: event) { actions(event) }
        }
    }

    @ViewBuilder private func cover(_ event: EventItem) -> some View {
        if event.cover != nil, let attachment = model.itemAttachments(event.id).first {
            ZStack(alignment: .topTrailing) {
                Color.clear.aspectRatio(1.6, contentMode: .fit)
                    .overlay(LocalPostImage(attachment: attachment, part: .feed))
                    .clipShape(RoundedRectangle(cornerRadius: 23, style: .continuous))
                if event.ai == true { AiLabel().padding(8) }
            }
            .accessibilityIdentifier("event-cover")
        } else {
            SpacePhotoGallery(title: event.venue.isEmpty ? event.title : event.venue,
                              photos: event.photos ?? [], api: model.publicAPI,
                              requestRemoval: { removal = .form($0) }) {
                if !event.image.isEmpty {
                    GatheringHero(image: event.image, title: event.title, placeholderKey: "event/\(event.id)")
                } else if let url = CatalogMapImages.url(api: model.publicAPI, event: event) {
                    CatalogMapImage(url: url, label: event.addressHidden == true ? L10n.Places.mapOfArea : L10n.Places.mapOfLocation,
                                    background: theme.surfaceSoft) {
                        DemoPicture(key: "event/\(event.id)")
                    }
                    .aspectRatio(16.0 / 9.0, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }
            }
            .id(event.id)
        }
    }

    // MARK: RSVP

    private func isOwn(_ event: EventItem) -> Bool { event.own == true || event.hostId == model.state.me.id }
    private func needsApproval(_ event: EventItem) -> Bool { event.body?.signup?.approval == true }
    private func needsForm(_ event: EventItem) -> Bool { !(event.body?.signup?.questions ?? []).isEmpty }

    private func rsvp(_ event: EventItem) -> some View {
        let mine = event.rsvp?.mine ?? (event.going ? .going : nil)
        let over = ItemDates.isOver(event.endsAt)
        let pending = event.rsvp?.approval == .pending
        let declined = event.rsvp?.approval == .declined
        let going = mine == .going && !pending && !declined
        let label = pending ? ItemCopy.pending : going ? ItemCopy.leave
            : needsApproval(event) && !isOwn(event) ? ItemCopy.ask : ItemCopy.join
        return VStack(spacing: 12) {
            Button { going || pending ? answer(event, nil) : join(event) } label: {
                Text(label)
                    .font(.lexend(16, .bold))
                    .foregroundStyle(going ? theme.inverse : theme.accent)
                    .frame(maxWidth: 250, minHeight: 60)
                    .background(Capsule().fill(going ? theme.accent : theme.accentSoft))
                    .overlay(Capsule().strokeBorder(pending ? theme.accent : .clear, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
                    .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
            }
            .buttonStyle(.pressable)
            .disabled(declined)
            .accessibilityLabel(label)
            .accessibilityAddTraits(going || pending ? .isSelected : [])
            .accessibilityIdentifier("event-going")
            if declined {
                Text(ItemCopy.declined).font(.lexend(13)).foregroundStyle(theme.muted).accessibilityIdentifier("event-declined")
            }
            HStack(spacing: 10) {
                toggle(ItemCopy.interested, on: mine == .interested, identifier: "event-interested") {
                    answer(event, mine == .interested ? nil : .interested)
                }
                toggle(ItemCopy.notGoing, on: mine == .notGoing, identifier: "event-not-going") {
                    answer(event, mine == .notGoing ? nil : .notGoing)
                }
            }
            if over { Text(ItemCopy.over).font(.lexend(13)).foregroundStyle(theme.muted) }
        }
        .disabled(answering || over || model.isFiller(event: event))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Events.yourAnswer)
        .accessibilityIdentifier("event-rsvp")
    }

    /// "Join": the form first when the host asked questions; with approval it asks the host.
    private func join(_ event: EventItem) {
        guard !isOwn(event), needsForm(event) || needsApproval(event) else { answer(event, .going); return }
        if needsForm(event) { withAnimation(Motion.fade) { model.itemSheet = .signup(event) }; return }
        guard !answering else { return }
        answering = true
        Task {
            do { try await signUp(event, [:]) } catch { model.notify(ItemCopy.error(error)) }
            answering = false
        }
    }

    private func signUp(_ event: EventItem, _ answers: [String: String]) async throws {
        try await model.signup(event.id, answers: answers)
        model.notify(needsApproval(event) ? ItemCopy.askedHost : ItemCopy.rsvpNotice(.going))
    }

    private func toggle(_ title: String, on: Bool, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.lexend(14.4, .medium))
                .foregroundStyle(on ? theme.inverse : theme.accent)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(Capsule().fill(on ? theme.accent : theme.page))
                .overlay(Capsule().strokeBorder(theme.accent, lineWidth: 1))
        }
        .buttonStyle(.pressable)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    private func answer(_ event: EventItem, _ status: RsvpStatus?) {
        guard !answering else { return }
        answering = true
        Task {
            do {
                try await model.answer(event.id, status)
                model.notify(ItemCopy.rsvpNotice(status))
            } catch {
                model.notify(ItemCopy.error(error))
            }
            answering = false
        }
    }

    // MARK: Links

    @ViewBuilder private func links(_ event: EventItem) -> some View {
        let external = event.body?.external?.url ?? event.externalUrl
        let online = event.body?.online?.url
        if external != nil || online != nil {
            VStack(spacing: 8) {
                if let external, let url = URL(string: external) {
                    Link(destination: url) {
                        Text(verbatim: "\(ItemCopy.externalLabel(ItemLinks.host(external))) \u{2197}\u{FE0E}") // i18n-ignore: no words (ids, values or translated parts)
                            .font(.lexend(16, .bold)).foregroundStyle(theme.inverse)
                            .padding(.horizontal, 20).frame(minHeight: 50)
                            .background(Capsule().fill(theme.accent))
                    }
                    .accessibilityIdentifier("event-external-link")
                    Text(ItemCopy.externalNote).font(.lexend(12.8)).foregroundStyle(theme.muted)
                        .multilineTextAlignment(.center)
                }
                if let online, let url = URL(string: online) {
                    Link(destination: url) {
                        Text(verbatim: "\(ItemCopy.joinOnline) \u{2197}\u{FE0E}") // i18n-ignore: no words (ids, values or translated parts)
                            .font(.lexend(14.4, .medium)).foregroundStyle(theme.accent)
                            .padding(.horizontal, 16).frame(minHeight: 44)
                            .overlay(Capsule().strokeBorder(theme.accent, lineWidth: 1))
                    }
                    .accessibilityIdentifier("event-online-link")
                }
            }
            .padding(.bottom, 24)
        }
    }

    // MARK: Information

    private func information(_ event: EventItem) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            if !event.description.isEmpty { Text(SearchHighlight.text(event.description, query: query, theme: theme))
                .font(.lexend(16))
                .lineSpacing(4.8)
                .padding(.vertical, 2.4) // half of the web's 24.8pt line height above and below
                .foregroundStyle(theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let parent = event.parentEventId, model.event(parent) != nil {
                ItemButton(title: L10n.Events.viewConferenceSchedule, identifier: "conference-back") {
                    if case let .event(previous)? = model.currentRoutes.dropLast().last, previous == parent { model.pop() }
                    else { model.push(.event(parent)) }
                }
            }
            let sessions = model.sessions(of: event.id)
            if !sessions.isEmpty {
                EventScheduleView(sessions: sessions) { model.push(.event($0)) }
            }
            // Its curated interest tags; yours are highlighted (compared on this device).
            InterestChipsView(items: (event.interests ?? []).map { VisibleInterest(key: $0, isPrivate: false) },
                              mine: model.myInterestKeys)
            if let source = event.listingSource { CommunityListingSource(source: source) }
            if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let hosts = [event.host, event.hostId.flatMap { model.person($0)?.name }].compactMap { $0 }
                ForEach(Array(Set(hosts)).sorted().filter { SearchText.matches(query, $0) }, id: \.self) { host in
                    Text(SearchHighlight.text(host, query: query, theme: theme))
                        .font(.lexend(16)).foregroundStyle(theme.ink)
                }
            }
            if event.parentEventId != nil && event.listingSource != nil {
                GatheringInfoBox {
                    GatheringInfoLine(text: L10n.Events.fieldLocation, paragraph: false)
                    Text(event.venue.isEmpty ? L10n.Events.roomPending : event.venue)
                        .font(.lexend(16, .bold)).foregroundStyle(theme.ink)
                    if let organizer = event.host { GatheringInfoLine(text: L10n.Events.organisedBy(name: organizer)) }
                }
            } else if let body = event.body {
                if body.online != nil {
                    GatheringInfoBox { GatheringInfoLine(text: ItemCopy.onlineEvent, paragraph: false) }
                        .accessibilityIdentifier("event-online")
                } else {
                    GatheringInfoBox {
                        GatheringInfoLine(text: L10n.Events.whereMeeting, paragraph: false)
                        if event.addressHidden == true {
                            if event.area != nil {
                                Text(ItemCopy.addressArea).font(.lexend(16, .bold)).foregroundStyle(theme.ink)
                            }
                            GatheringInfoLine(text: ItemCopy.hiddenAddress(event.rsvp))
                                .accessibilityIdentifier("address-hidden")
                        } else {
                            if !event.venue.isEmpty {
                                Text(event.venue).font(.lexend(16, .bold)).foregroundStyle(theme.ink)
                            }
                            GatheringInfoLine(text: event.address, query: query)
                        }
                    }
                    .accessibilityIdentifier("event-venue")
                    if event.latitude != nil {
                        CommunityMap(kind: .event, places: model.mapPlaces([event]), selectedId: event.id, mode: .still)
                            .frame(height: CommunityMap.miniHeight)
                    }
                }
            } else {
                GatheringInfoBox {
                    GatheringInfoLine(text: L10n.Events.whereMeeting, paragraph: false)
                    if !event.spaceId.isEmpty {
                    Button {
                        model.openVenue(event.spaceId, reduced: reduced)
                    } label: {
                        // U+FE0E keeps the arrow a text glyph (iOS would draw the emoji).
                        Text(SearchHighlight.text("\(event.venue) \u{2197}\u{FE0E}", query: query, theme: theme)) // i18n-ignore: no words (ids, values or translated parts)
                            .font(.lexend(16, .bold))
                            .underline(true)
                            .foregroundStyle(theme.ink)
                            .multilineTextAlignment(.leading)
                    }
                    .buttonStyle(.pressableFlat)
                    .accessibilityHint(L10n.Events.a11yOpensSpace)
                    .accessibilityIdentifier("venue-link")
                    } else {
                        Text(event.venue).font(.lexend(16, .bold)).foregroundStyle(theme.ink)
                    }
                    GatheringInfoLine(text: event.address, query: query)
                }
                CommunityMap(kind: .event, places: model.mapPlaces([event]), selectedId: event.id, mode: .still)
                    .frame(height: CommunityMap.miniHeight)
            }
            if event.listingSource == nil {
                FamiliarPeople(title: L10n.Events.knownGoing, personIds: familiar(event),
                               empty: event.rsvp != nil ? ItemCopy.noConnectionsGoing : L10n.Events.noFamiliarFaces)
            }
        }
    }

    // MARK: Actions

    private func actions(_ event: EventItem) -> some View {
        let own = isOwn(event)
        let pending = event.rsvp?.pending ?? 0
        let questions = event.body?.signup?.questions ?? []
        return VStack(alignment: .leading, spacing: 14) {
            FlowLayout(spacing: 8) {
                if own {
                    ItemButton(title: L10n.Events.editEvent, identifier: "event-edit") { model.itemSheet = .event(event) }
                    ItemButton(title: ItemCopy.seeWhoIsComing(pending: pending), identifier: "event-attendees") { loadAttendees(event) }
                    ItemButton(title: L10n.Events.deleteEvent, kind: .danger, identifier: "event-delete") { confirming = true }
                } else if event.body != nil && event.listingSource == nil {
                    ItemButton(title: L10n.Events.reportEvent, identifier: "event-report") {
                        model.itemSheet = .report(kind: "event", id: event.id, encrypted: event.audience != .everyone && event.audience != nil)
                    }
                }
            }
            if confirming {
                VStack(alignment: .leading, spacing: 10) {
                    Text(ItemCopy.deleteQuestion).font(.lexend(15)).foregroundStyle(theme.ink)
                    HStack(spacing: 10) {
                        ItemButton(title: L10n.Events.keepIt, kind: .plain, identifier: "event-delete-keep") { confirming = false }
                        ItemButton(title: L10n.Common.delete, kind: .danger, identifier: "event-delete-confirm") { delete(event) }
                    }
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
                .accessibilityElement(children: .contain)
                .accessibilityLabel(L10n.Events.deleteConfirmTitle)
                .accessibilityIdentifier("event-delete-dialog")
            }
            if let attendees {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L10n.Events.whoComing).font(.lexend(16, .bold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
                    if attendees.isEmpty {
                        Text(ItemCopy.nobodyAnswered).font(.lexend(14)).foregroundStyle(theme.muted)
                    }
                    ForEach(attendees) { person in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(person.name).font(.lexend(15, .bold)).foregroundStyle(theme.ink)
                                Spacer()
                                Text(person.approval.map(ItemCopy.approvalText) ?? (person.status == .going ? L10n.Events.statusGoing : L10n.Events.rsvpInterested))
                                    .font(.lexend(13)).foregroundStyle(theme.muted)
                            }
                            ForEach(questions.filter { !(person.answers[$0.id] ?? "").isEmpty }) { q in
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(q.text).font(.lexend(12.8, .bold)).foregroundStyle(theme.muted)
                                    Text(person.answers[q.id] ?? "").font(.lexend(14.4)).foregroundStyle(theme.ink)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            if person.answersUnreadable {
                                Text(L10n.Events.answersUnreadable).font(.lexend(12.8)).foregroundStyle(theme.muted)
                            }
                            if person.approval == .pending {
                                HStack(spacing: 8) {
                                    ItemButton(title: L10n.Events.accept, kind: .primary, identifier: "event-accept-\(person.id)") { decide(event, person, accepted: true) }
                                        .accessibilityLabel(L10n.Events.acceptName(name: person.name))
                                    ItemButton(title: L10n.Events.decline, kind: .outline, identifier: "event-decline-\(person.id)") { decide(event, person, accepted: false) }
                                        .accessibilityLabel(L10n.Events.declineName(name: person.name))
                                }
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    Text(questions.isEmpty ? ItemCopy.hostOnly : ItemCopy.hostListHint).font(.lexend(12.8)).foregroundStyle(theme.muted)
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(L10n.Events.whoComing)
                .accessibilityIdentifier("event-attendee-list")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 24)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("event-actions")
    }

    private func isAdded(_ event: EventItem) -> Bool {
        justAdded.contains(CalendarAdded.id(event)) || CalendarAdded.contains(event)
    }

    private func addToCalendar(_ event: EventItem) {
        let prefill = CalendarPrefill(event: event, link: SharedPostLink.gathering(kind: "event", id: event.id))
        // UI tests read what the editor was given (the editor is system UI).
        if ProcessInfo.processInfo.arguments.contains("-SHUITest") {
            calendarEntry = "\(prefill.title) | \(prefill.timeZone.identifier) | \(prefill.location)" // i18n-ignore: test marker
        }
        #if os(iOS)
        CalendarEditor.present(prefill) {
            CalendarAdded.insert(event)
            justAdded.insert(CalendarAdded.id(event))
            Haptics.like()
            model.notify(L10n.Events.addedToCalendar)
        }
        #else
        // Calendar asks which calendar to add it to; whether it was added is not reported back.
        do {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(ItemFixtures.fileName(event.title))
            try Data(prefill.ics(uid: event.id).utf8).write(to: url, options: .atomic)
            if !ProcessInfo.processInfo.arguments.contains("-SHUITest") { NSWorkspace.shared.open(url) }
        } catch {
            model.notify(ItemCopy.error(error))
        }
        #endif
    }

    private func decide(_ event: EventItem, _ person: ItemAttendee, accepted: Bool) {
        Task {
            do {
                try await model.decideSignup(event.id, person: person.id, accepted: accepted)
                if let index = attendees?.firstIndex(where: { $0.id == person.id }) {
                    attendees?[index].approval = accepted ? .accepted : .declined
                }
                model.notify(ItemCopy.decided(person.name, accepted: accepted))
            } catch {
                model.notify(ItemCopy.error(error))
            }
        }
    }

    private func loadAttendees(_ event: EventItem) {
        Task {
            do { attendees = try await model.attendees(event.id) } catch { model.notify(ItemCopy.error(error)) }
        }
    }

    private func delete(_ event: EventItem) {
        confirming = false
        Task {
            do {
                try await model.deleteEvent(event.id)
                model.notify(L10n.Events.eventDeleted)
                animate(reduced, Motion.page(reduced:)) { model.pop() }
            } catch {
                model.notify(ItemCopy.error(error))
            }
        }
    }
}

/// "Public" / "People you’ve met" / … and "Waiting for review" (web `AudienceBadge`).
struct ItemBadges: View {
    @Environment(\.theme) private var theme
    let audience: ItemAudience?
    let status: String?

    var body: some View {
        if audience != nil || status != nil {
            HStack(spacing: 6) {
                if let audience { badge(ItemCopy.badge(audience), icon: AudienceKind(item: audience)) }
                if status == "held" || status == "pending_moderation" { badge(L10n.Events.waitingReview) }
                if status == "restricted" { badge(L10n.Events.hiddenAfterReport) }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("item-badges")
        }
    }

    /// The audience badge leads with its icon (web AudienceIcon, 14pt).
    private func badge(_ text: String, icon: AudienceKind? = nil) -> some View {
        HStack(spacing: 5) {
            if let icon { AudienceIconView(kind: icon, size: 14) }
            Text(text).font(.lexend(12.8, .medium))
        }
        .foregroundStyle(theme.accent)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(Capsule().fill(theme.accentSoft))
    }
}

/// The sign-up form: the host's questions (required ones marked); the answers are sealed to the
/// host on this device (web EventDetailParts `SignupForm`).
struct SignupSheet: View {
    @Environment(AppModel.self) private var model
    let event: EventItem
    let close: () -> Void

    @State private var answers: [String: String] = [:]
    @State private var error = ""
    @State private var sending = false

    private var questions: [SignupQuestion] { event.body?.signup?.questions ?? [] }
    private var approval: Bool { event.body?.signup?.approval == true }

    var body: some View {
        ItemComposerCard(label: ItemCopy.signupTitle(event.title), identifier: "signup-form", close: close) {
            ItemHeading(text: ItemCopy.signupTitle(event.title))
            ForEach(questions) { q in
                ItemTextField(label: q.required ? L10n.Events.questionRequired(question: q.text) : L10n.Events.questionOptional(question: q.text), identifier: "signup-answer-\(q.id)",
                              text: Binding(get: { answers[q.id] ?? "" }, set: { answers[q.id] = $0 }),
                              limit: ItemCopy.maxAnswer, multiline: true)
            }
            ItemHint(text: approval ? L10n.Events.signupFormHintApproval : L10n.Events.signupFormHint)
            if !error.isEmpty { ItemError(text: error) }
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                ItemButton(title: L10n.Common.cancel, kind: .plain, identifier: "signup-cancel", action: close)
                    .disabled(sending)
                ItemButton(title: sending ? L10n.Events.sending : approval ? ItemCopy.ask : L10n.Events.signUp, kind: .primary, identifier: "signup-send") { submit() }
                    .disabled(sending)
            }
        }
    }

    private func submit() {
        if let problem = ItemValidation.checkAnswers(questions, answers) { error = ItemCopy.message(problem); return }
        sending = true
        error = ""
        Task {
            do {
                try await model.signup(event.id, answers: answers)
                model.notify(approval ? ItemCopy.askedHost : ItemCopy.rsvpNotice(.going))
                close()
            } catch {
                self.error = ItemCopy.error(error)
            }
            sending = false
        }
    }
}
