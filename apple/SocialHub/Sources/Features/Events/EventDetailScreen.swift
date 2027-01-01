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
// frontend/src/lib/components/InterestChips.tsx; refined: EventOpen.tsx (Opened/RefinedEventPage.swift)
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

    private var query: String {
        if case .person(let id)? = model.currentRoutes.dropLast().last {
            return model.profileViews[id]?.eventsSearch ?? ""
        }
        return model.searches[.events] ?? ""
    }

    var body: some View {
        page
        .overlay { CatalogRemovalView(presentation: $removal) }
        .overlay {
            if showingRsvp, let event = model.event(eventId) {
                BottomSheet(title: L10n.Events.yourAnswer, close: { showingRsvp = false }) {
                    EventAnswerChoices(event: event).frame(maxWidth: .infinity)
                }
                .accessibilityIdentifier("event-rsvp-sheet")
            }
        }
    }

    @ViewBuilder private var page: some View {
        if RefinedDesign.isOn, let event = model.event(eventId) {
            RefinedEventPage(event: event, query: query, removal: $removal) { showingRsvp = true }
                .id(eventId)
                .task(id: eventId) { loadSchedule(event) }
        } else {
            GatheringDetailPage(identifier: "event-detail") {
                if let event = model.event(eventId) {
                    content(event).task(id: eventId) { loadSchedule(event) }
                }
                else { GatheringUnavailable(kind: .event) }
            }
        }
    }

    private func loadSchedule(_ event: EventItem) {
        if event.conference != nil && event.parentEventId == nil { model.loadConference(event.id) }
    }

    /// Your connections going (real events) or the sample's familiar faces (web `familiar`).
    private func familiar(_ event: EventItem) -> [String] {
        EventMarks.going(event, marks: model.peerEventMarks)
    }

    private func interestedMet(_ event: EventItem) -> [String] { model.interestedMet(event) }

    private func names(_ event: EventItem) -> [String] {
        model.names(familiar(event))
    }

    private func attendingText(_ event: EventItem) -> String {
        let maybe = interestedMet(event)
        // A session: "Alex is interested in this talk".
        if !maybe.isEmpty, event.parentEventId != nil { return ConferenceCopy.talkInterest(names: model.names(maybe)) }
        if !maybe.isEmpty {
            return Gatherings.interestedLabel(names: model.names(maybe), going: max(familiar(event).count, event.rsvp?.going ?? 0))
        }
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
                .strikethrough(event.cancelled == true)
                .lineSpacing(0)
                .multilineTextAlignment(.center)
                .foregroundStyle(theme.ink)
                .padding(.horizontal, 11.2)
                .padding(.vertical, 16)
                .accessibilityAddTraits(.isHeader)
            Text([event.date, event.time, event.venue].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(.lexend(16)).foregroundStyle(theme.muted).multilineTextAlignment(.center)
            ConferenceBadges(event: event).padding(.top, 8)
            if event.listingSource == nil || event.parentEventId != nil {
                FamiliarRow(personIds: interestedMet(event) + familiar(event), text: attendingText(event))
                    .padding(.top, 8)
                    .accessibilityIdentifier("event-attending")
            }
            if model.canStar(event) {
                JoinButton(event: event)
                    .padding(.top, 16)
                    .disabled(model.isFiller(event: event))
            } else {
                // A session is starred only while its conference is marked.
                ItemHint(text: model.starHint(forParent: event.parentEventId ?? ""), identifier: "conference-star-hint").padding(.top, 16)
            }
            FlowLayout(spacing: 12, alignCenter: true) {
                if event.listingSource == nil {
                    GatheringRoundAction(title: L10n.Events.rsvpControl, symbol: "checkmark.circle", identifier: "event-rsvp-open") {
                        showingRsvp = true
                    }
                }
                if !model.isFiller(event: event) {
                    GatheringShareButton(kind: "event", id: event.id, audience: event.audience ?? .everyone,
                                         authorId: event.hostId, own: model.isOwn(event), round: true)
                }
                if event.addressHidden != true, event.body?.online == nil, event.parentEventId == nil, !event.address.isEmpty {
                    NavigateAction(place: MapDestination(name: event.venue, address: event.address,
                                                         latitude: event.latitude, longitude: event.longitude),
                                   identifier: "event-navigate")
                }
                if !model.isFiller(event: event) {
                    GatheringRoundAction(title: L10n.Events.addToCalendar,
                                         symbol: model.isInCalendar(event) ? "calendar.badge.checkmark" : "calendar",
                                         identifier: "event-calendar", selected: model.isInCalendar(event)) {
                        model.addToCalendar(event)
                    }
                }
            }
            .padding(.vertical, 16)
            if !model.calendarEntry.isEmpty {
                Text(model.calendarEntry).font(.lexend(1)).opacity(0.01).accessibilityIdentifier("event-calendar-entry")
            }
            // A quiet link straight to the removal request (no generic Options menu).
            if !model.isFiller(event: event) {
                CatalogRemovalButton(target: CatalogRemovalTarget(kind: .event, id: event.id), identifier: "catalog-request-removal") {
                    removal = .form(CatalogRemovalTarget(kind: .event, id: event.id))
                }
            }
            if model.isFiller(event: event) { DummyHint(DemoFiller.Hint.event).padding(.bottom, 20) }
            if event.listingSource == nil {
                ItemBadges(audience: event.audience, status: event.status)
                if event.status != nil, let reason = event.moderationReason {
                    Text(reason).font(.lexend(14)).foregroundStyle(theme.muted).padding(.top, 6)
                }
                EventLinksView(event: event)
            }
            information(event)
            if !model.isFiller(event: event) { EventHostActions(event: event) }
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
            if event.imported != nil, model.isMarked(event.id),
               let banner = ConferenceChanges.banner(event, timeZone: model.sessionZone(event)) {
                ConferenceBanner(text: banner)
            }
            if let parent = event.parentEventId, model.event(parent) != nil {
                ItemButton(title: L10n.Events.viewConferenceSchedule, identifier: "conference-back") {
                    if case let .event(previous)? = model.currentRoutes.dropLast().last, previous == parent { model.pop() }
                    else { model.push(.event(parent)) }
                }
            }
            let sessions = model.sessions(of: event.id)
            if !sessions.isEmpty {
                EventScheduleView(parent: event, sessions: sessions, conference: model.conference(of: event.id)) { model.push(.event($0)) }
            }
            // Its curated interest tags; yours are highlighted (compared on this device).
            InterestChipsView(items: (event.interests ?? []).map { VisibleInterest(key: $0, isPrivate: false) },
                              mine: model.myInterestKeys)
            if let source = event.listingSource { CommunityListingSource(source: source, website: event.externalUrl) }
            // The space it happens at: the same card as in the Spaces tab; it opens the space page.
            if event.addressHidden != true, !event.spaceId.isEmpty, let space = model.space(event.spaceId) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L10n.Events.atSpace).font(.lexend(13.6)).foregroundStyle(theme.muted)
                    GatheringCard(card: model.gatheringCard(space))
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("event-space-card")
            }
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
            ImportedFooter(event: event)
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
                let waits = approval || model.joinWaits(event.id)
                model.notify(waits ? ItemCopy.askedHost : ItemCopy.rsvpNotice(.going))
                close()
                if !waits { model.openCalendar(afterJoining: event, interested: false) }
            } catch {
                self.error = ItemCopy.error(error)
            }
            sending = false
        }
    }
}
