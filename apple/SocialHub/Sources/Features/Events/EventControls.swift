// What a visitor or the host can do on an event's page: the answer besides joining, the links, and the
// host's list, deleting and reporting. Used by both designs.
//
// Web counterpart: frontend/src/lib/components/EventDetailParts.tsx (`EventRsvp`, `EventLinks`, `EventActions`)
import SwiftUI
import SocialHubKit

extension AppModel {
    func isOwn(_ event: EventItem) -> Bool { event.own == true || event.hostId == state.me.id }

    func isInCalendar(_ event: EventItem) -> Bool {
        calendarAddedNow.contains(CalendarAdded.id(event)) || CalendarAdded.contains(event)
    }

    func sessionZone(_ event: EventItem) -> TimeZone {
        if let zone = event.conference?.zone { return zone }
        if let zone = event.body.flatMap({ TimeZone(identifier: $0.timezone) }) { return zone }
        return conference(of: event.parentEventId ?? "")?.zone ?? .current
    }

    /// People you met who are interested and don't go (their sealed cards; only if they chose you as audience).
    func interestedMet(_ event: EventItem) -> [String] {
        let going = Set(EventMarks.going(event, marks: peerEventMarks))
        return EventMarks.interested(event, marks: peerEventMarks).filter { !going.contains($0) }
    }
}

/// Interested and Not going (pressing the current answer again leaves).
struct EventAnswerChoices: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let event: EventItem
    @State private var answering = false

    var body: some View {
        let mine = event.rsvp?.mine ?? (event.going ? .going : nil)
        let over = ItemDates.isOver(event.endsAt)
        return VStack(spacing: 12) {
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
}

/// The external event page and the online link, opened only when tapped.
struct EventLinksView: View {
    @Environment(\.theme) private var theme
    let event: EventItem

    var body: some View {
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
}

/// Edit, who is coming, delete and report.
struct EventHostActions: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let event: EventItem
    /// The page has its own edit button.
    var editElsewhere = false
    @State private var confirming = false
    @State private var attendees: [ItemAttendee]?

    var body: some View {
        let own = model.isOwn(event)
        let pending = event.rsvp?.pending ?? 0
        let questions = event.body?.signup?.questions ?? []
        return VStack(alignment: .leading, spacing: 14) {
            FlowLayout(spacing: 8) {
                if own {
                    if !editElsewhere {
                        ItemButton(title: L10n.Events.editEvent, identifier: "event-edit") { model.itemSheet = .event(event) }
                    }
                    ItemButton(title: ItemCopy.seeWhoIsComing(pending: pending), identifier: "event-attendees") { loadAttendees(event) }
                    ItemButton(title: L10n.Events.deleteEvent, kind: .danger, identifier: "event-delete") { confirming = true }
                } else if event.body != nil && event.listingSource == nil {
                    ItemButton(title: L10n.Events.reportEvent, identifier: "event-report") {
                        model.itemSheet = .report(kind: "event", id: event.id, encrypted: event.audience != .everyone && event.audience != nil)
                    }
                }
            }
            if own, pending > 0 {
                RefinedFormAdd(icon: .userPlus, title: L10n.Events.requestsPeople(count: pending), identifier: "event-requests") {
                    model.openJoinRequests(event.id)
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
