// The event form's fields, checks and saving, shared by today's form and the refined sheet.
//
// Web counterpart: frontend/src/lib/components/EventComposer.tsx (`useEventForm`)
import Foundation
import SwiftUI
import SocialHubKit

@MainActor @Observable
final class EventForm {
    /// The refined sheet's pages; today's form shows three steps instead.
    enum Page: String { case main, when, place, signup, tags, ticket, invite }

    let event: EventItem?
    var step = 0
    var page = Page.main
    var title = ""
    var text = ""
    var start = Date()
    var end = Date()
    var online = false
    var address = ""
    var point: EventPlace?
    var onlineUrl = ""
    var external = false
    var externalUrl = ""
    var audience: ItemAudience = .everyone
    var invitees: [String] = []
    var media: [ItemMediaEntry] = []
    var busy = false
    var saving = false
    var stage: PostingStage?
    var error = ""
    var tagDraft = TagDraft()
    /// "Is it one of these?": existing events like the one being published.
    private(set) var similar: [EventItem] = []
    /// What was last compared: publishing the same again goes ahead.
    @ObservationIgnored private var compared: SimilarEvents.Query?
    @ObservationIgnored private var comparing: Task<[EventItem], Never>?
    var addressFor: AddressVisibility = .attendees
    var parentEventId = ""
    var approval = false
    /// Who can join a public event.
    var who: WhoCanJoin = .everyone
    /// "Ticket required" (any event; shown as a badge).
    var ticketRequired = false
    var questions: [SignupQuestion] = []
    var addingSpace = false
    /// Shared into SocialHub (Features/Share): the link whose page this device reads for title,
    /// date and place, and what that read says.
    private(set) var sharedLink: URL?
    private(set) var lookupStatus = ""
    private var sharedTitle = ""
    /// Chosen with "Several days"; until then it follows from start and end.
    private var several: Bool?
    private var loaded = false
    /// The start as the composer opened: a shared page's date only replaces an unchanged one.
    private var initialStart: Date?

    init(event: EventItem?) {
        self.event = event
    }

    var editing: Bool { event != nil }
    var zone: String { (editing ? event?.body?.timezone : nil) ?? TimeZone.current.identifier }

    private var stepped: Bool { !RefinedDesign.isOn && !editing }
    /// A link shared into SocialHub: the refined sheet asks for the essentials only.
    var compact: Bool { sharedLink != nil }
    var timeZone: TimeZone { TimeZone(identifier: zone) ?? .current }
    var tags: [String] { tagDraft.tags(title: title, description: text) }

    var days: EventDays {
        get { EventDays(start: start, end: end, several: several, timeZone: timeZone) }
        set {
            start = newValue.start
            end = newValue.end
            several = newValue.several
        }
    }

    /// Back from a page of the refined sheet. Nothing is sent.
    func leavePage() {
        if page == .when {
            var days = self.days
            days.settle()
            self.days = days
        }
        error = ""
        page = .main
    }

    /// Say what is missing, on the page where it is filled in.
    private func fail(_ message: String, on page: Page) {
        error = message
        if RefinedDesign.isOn { self.page = page }
    }

    /// Taking out the last person leaves an event for invited people, never one for everyone.
    func toggleInvited(_ id: String) {
        if let index = invitees.firstIndex(of: id) { invitees.remove(at: index) } else { invitees.append(id) }
        if !editing { audience = .invited }
    }

    func delete(_ model: AppModel, done: @escaping () -> Void) {
        guard let event, !saving else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await model.deleteEvent(event.id)
                model.notify(L10n.Events.eventDeleted)
                done()
            } catch {
                self.error = ItemCopy.error(error)
            }
        }
    }

    /// Whether to publish now. An event for everyone is compared with existing ones once, when it
    /// is published and never while typing; what turns up is shown first. False as well when who can
    /// see it changed meanwhile or the form was closed. Web `EventComposer` `compare`.
    private func mayPublish(_ model: AppModel, _ body: EventBody) async -> Bool {
        guard !editing, !compact,
              let query = SimilarEvents.query(title: body.title, audience: audience, startsAt: body.startsAt,
                                              latE6: body.place?.latE6, lonE6: body.place?.lonE6),
              query != compared else { return true }
        let search = Task { await SimilarEvents.inTime { await model.similarEvents(query) } }
        comparing = search
        let found = await search.value
        guard !search.isCancelled, audience == .everyone else { return false }
        comparing = nil
        compared = query
        similar = found
        return found.isEmpty
    }

    /// Another audience, or closing the form, stops a publish that still waits for the comparison,
    /// and what it found is gone.
    func stopComparing() {
        comparing?.cancel()
        comparing = nil
        similar = []
    }

    /// Your own events this one can belong to.
    func parentOptions(_ model: AppModel) -> [EventItem] {
        model.catalogEvents.filter { item in
            item.id != event?.id && item.parentEventId == nil && item.body != nil
                && (item.own == true || item.hostId == model.state.me.id)
        }
    }

    func load(_ model: AppModel) {
        guard !loaded else { return }
        loaded = true
        // Opened straight from Events nobody has loaded the spaces yet, and an event needs one.
        model.refreshSpaces()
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
        who = event?.whoCanJoin ?? .everyone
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
            // The refined sheet starts a shared event with close friends, as on the web.
            if RefinedDesign.isOn { audience = .close }
        }
        if PreviewFlag.similar {
            step = 2
            similar = SimilarEvents.matches(model.catalogEvents, .init(title: title), meId: model.state.me.id)
        }
    }

    /// Fills what the page provides into fields the person hasn't changed yet.
    func applyShared(_ found: EventPageMetadata?) {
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

    func choose(_ space: SpaceItem) {
        let place = EventSpace.place(at: space)
        address = place.address
        point = place
    }

    func submit(_ model: AppModel, close: @escaping () -> Void) {
        guard !saving, !busy else { return }
        error = ""
        guard end > start else { fail(ItemCopy.message("invalid_event_time"), on: .when); return }
        if stepped && step == 0 { step = 1; return }
        if let problem = EventSpace.problem(place: point, online: online, known: { id in model.space(id) != nil }) {
            fail(ItemCopy.message(problem), on: .place); return
        }
        if online && !ItemLinks.validHttps(onlineUrl) { fail(ItemCopy.message("online_link_required"), on: .place); return }
        if external && !ItemLinks.validHttps(externalUrl) { fail(ItemCopy.message("invalid_external_link"), on: .ticket); return }
        if stepped && step == 1 { step = 2; return }
        if audience == .invited && invitees.isEmpty { fail(ItemCopy.message("invites_required"), on: .invite); return }
        let tz = TimeZone(identifier: zone) ?? .current
        if questions.contains(where: { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            fail(ItemCopy.message("question_required"), on: .signup); return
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
                             ticketRequired: ticketRequired ? true : nil,
                             // Private events are open to their audience; only a change is sent.
                             whoCanJoin: audience == .everyone && who != (event?.whoCanJoin ?? .everyone) ? who : nil)
        saving = true
        Task {
            defer { saving = false; stage = nil }
            guard await mayPublish(model, body) else { return }
            do {
                let outcome = try await model.saveEvent(body, audience: audience, invitees: audience == .invited ? invitees : [],
                                                        media: media.map(\.ref), id: event?.id) { self.stage = $0 }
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
