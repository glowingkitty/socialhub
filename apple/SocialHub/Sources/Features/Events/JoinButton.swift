// Join / Leave on the event page and on event cards, and what joining does: the private list for
// community listings or "going" for a member's event, then the prefilled calendar editor.
// Web counterpart: frontend/src/lib/components/JoinButton.tsx.
import SwiftUI
import SocialHubKit

struct JoinButton: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let event: EventItem
    var compact = false
    @State private var busy = false
    /// The answer as soon as it is pressed; the server's answer replaces it, a failure puts it back.
    @State private var shown: (going: Bool, interested: Bool)?

    private var pending: Bool { event.rsvp?.approval == .pending }
    private var declined: Bool { event.rsvp?.approval == .declined }
    private var going: Bool { (shown?.going ?? event.going) && !pending && !declined }
    private var interested: Bool { (shown?.interested ?? event.interested) && !going && !pending && !declined }
    private var over: Bool { ItemDates.isOver(event.endsAt) }
    private var asks: Bool {
        !event.isListingLike && event.own != true && event.body?.signup?.approval == true
    }
    private var label: String {
        if pending { return ItemCopy.pending }
        if going { return compact ? L10n.Events.leave : ItemCopy.leave }
        return compact ? L10n.Events.join : asks ? ItemCopy.ask : ItemCopy.join
    }

    var body: some View {
        VStack(spacing: 6) {
            if compact {
                HStack(spacing: 6) { starButton; joinButton }
            } else {
                joinButton
                starButton
            }
            if !compact && declined {
                Text(ItemCopy.declined).font(.lexend(13)).foregroundStyle(theme.muted).accessibilityIdentifier("event-declined")
            }
        }
    }

    /// Interested: a quiet star beside Join; filled when on. Private, shown to people you met.
    @ViewBuilder private var starButton: some View {
        // Marking an event is kept in an account.
        if !model.joinsAsGuest && event.own != true && !pending && !declined && !over {
            Button(action: toggleInterest) {
                HStack(spacing: 6) {
                    Image(systemName: interested ? "star.fill" : "star")
                    if !compact { Text(L10n.Events.rsvpInterested) }
                }
                .font(.lexend(compact ? 12.8 : 16, .bold))
                .foregroundStyle(theme.accent)
                .padding(.horizontal, compact ? 8 : 20)
                .frame(minWidth: compact ? 32 : 0, minHeight: compact ? 32 : 56)
                .background(Capsule().fill(interested ? theme.accentSoft : .clear))
                .overlay(Capsule().strokeBorder(theme.accent, lineWidth: 1.5))
            }
            .buttonStyle(.pressable)
            .accessibilityLabel(compact ? "\(L10n.Events.rsvpInterested), \(event.title)" : L10n.Events.rsvpInterested) // i18n-ignore: translated parts
            .accessibilityAddTraits(interested ? .isSelected : [])
            .accessibilityIdentifier(compact ? "event-card-interested-\(event.id)" : "event-interested")
        }
    }

    private func toggleInterest() {
        guard !busy else { return }
        busy = true
        let next = !interested
        shown = (false, next)
        Haptics.like()
        Task {
            await model.setInterested(event, next)
            shown = nil
            busy = false
        }
    }

    private var joinButton: some View {
        VStack(spacing: 6) {
            Button(action: press) {
                HStack(spacing: 8) {
                    if !compact { Image(systemName: going ? "checkmark" : "calendar.badge.plus") }
                    Text(label)
                }
                .font(.lexend(compact ? 12.8 : 16, .bold))
                .foregroundStyle(going || pending ? theme.accent : theme.inverse)
                .padding(.horizontal, compact ? 14 : 20)
                .frame(maxWidth: compact ? nil : 288, minHeight: compact ? 32 : 56)
                .background(Capsule().fill(going || pending ? theme.accentSoft : theme.accent))
                .overlay(Capsule().strokeBorder(pending ? theme.accent : .clear, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
            }
            .buttonStyle(.pressable)
            .disabled(over || declined)
            .accessibilityLabel(compact ? "\(label), \(event.title)" : label) // i18n-ignore: translated parts
            .accessibilityAddTraits(going || pending ? .isSelected : [])
            .accessibilityIdentifier(compact ? "event-card-join-\(event.id)" : "event-going")
        }
    }

    /// Joining needs a form, an approval or an introduction first (nothing to show yet).
    private var answersAtOnce: Bool {
        if going || pending { return true }
        if model.joinsAsGuest && !model.guest.hasProfile { return false }
        return event.isListingLike || event.own == true
            || ((event.body?.signup?.questions ?? []).isEmpty && event.body?.signup?.approval != true)
    }

    private func press() {
        guard !busy else { return }
        busy = true
        let leaving = going || pending
        if answersAtOnce { shown = (!leaving, false); Haptics.like() }
        Task {
            if leaving { await model.leave(event) } else { await model.join(event) }
            shown = nil
            busy = false
        }
    }
}

extension AppModel {
    func join(_ event: EventItem) async {
        guard await readyToJoin() else { return }
        let own = event.own == true || event.hostId == state.me.id
        let listing = event.isListingLike
        if !own && !listing && !(event.body?.signup?.questions ?? []).isEmpty {
            withAnimation(Motion.fade) { itemSheet = .signup(event) }
            return
        }
        let asks = !own && !listing && event.body?.signup?.approval == true
        do {
            if listing { try await setListing(event.id, joined: true) }
            else if asks { try await signup(event.id, answers: [:]) }
            else { try await answer(event.id, .going) }
            seedConferenceChange(event.id)
            let waits = asks || joinWaits(event.id)
            notify(waits ? ItemCopy.askedHost : ItemCopy.rsvpNotice(.going))
            if !waits { openCalendar(afterJoining: event, interested: false) }
        } catch {
            notify(ItemCopy.error(error))
        }
    }

    /// During a rush of new guests the host lets people in, also on an open event (web `joinWaits`).
    func joinWaits(_ id: String) -> Bool { self.event(id)?.rsvp?.approval == .pending }

    /// Interested, or not any more: none → Interested ↔ Going → leave. Interested also offers the
    /// calendar as tentative and free; the entry added for Going is updated, not added again.
    func setInterested(_ event: EventItem, _ on: Bool) async {
        guard !joinsAsGuest else { return }
        do {
            try await answer(event.id, on ? .interested : nil)
            if on { seedConferenceChange(event.id) }
            notify(on ? ItemCopy.rsvpNotice(.interested) : L10n.Events.interestCleared)
            if on { openCalendar(afterJoining: event, interested: true) } else { syncCalendar(event, answer: nil) }
        } catch {
            notify(ItemCopy.error(error))
        }
    }

    func leave(_ event: EventItem) async {
        do {
            if event.isListingLike { try await setListing(event.id, joined: false) }
            else { try await answer(event.id, nil) }
            notify(ItemCopy.rsvpNotice(nil))
            syncCalendar(event, answer: nil)
        } catch {
            notify(ItemCopy.error(error))
        }
    }

    private func setListing(_ id: String, joined: Bool) async throws {
        if let live = liveItems {
            try await live.joinListing(id, joined: joined)
            mirrorLive()
        } else if joinsAsGuest {
            guestListing(id, joined: joined)
        } else {
            if joined { joinedListings.insert(id) } else { joinedListings.remove(id) }
            PrivatePrefs.shared.set(joinedListings.sorted(), forKey: "joinedListings") // i18n-ignore: defaults key
            if let index = state.events.firstIndex(where: { $0.id == id }) { state.events[index].going = joined }
        }
        Haptics.like()
    }

    /// Joining opens the calendar entry to confirm; notifications are asked for once it closes.
    /// After a join or a star: the calendar entry is added or changed in the background (add-only
    /// access), then the reminders are set up. Nothing opens in the way.
    func openCalendar(afterJoining event: EventItem, interested: Bool) {
        if ProcessInfo.processInfo.arguments.contains("-SHUITest") {
            let prefill = CalendarPrefill(event: event, link: SharedPostLink.gathering(kind: "event", id: event.id))
            calendarEntry = "\(prefill.title) | \(prefill.timeZone.identifier) | \(prefill.location) | \(interested ? "free" : "busy")" // i18n-ignore: test marker
        }
        syncCalendar(event, answer: interested ? .interested : .going)
    }

    func syncCalendar(_ event: EventItem, answer: CalendarSync.Answer?) {
        let link = SharedPostLink.gathering(kind: "event", id: event.id)
        Task {
            if !ProcessInfo.processInfo.arguments.contains("-SHUITest") || CalendarSync.testChoice {
                await CalendarSync.shared.sync(event, answer: answer, link: link)
            }
            if answer != nil { ChatReminders.shared.askPermission() }
            EventReminders.shared.update()
        }
    }

    func addToCalendar(_ event: EventItem, interested: Bool = false, closed: @escaping () -> Void = {}) {
        let prefill = CalendarPrefill(event: event, link: SharedPostLink.gathering(kind: "event", id: event.id))
        if ProcessInfo.processInfo.arguments.contains("-SHUITest") {
            calendarEntry = "\(prefill.title) | \(prefill.timeZone.identifier) | \(prefill.location) | \(interested ? "free" : "busy")" // i18n-ignore: test marker
        }
        #if os(iOS)
        CalendarEditor.present(prefill, interested: interested, saved: { [weak self] in
            CalendarAdded.insert(event)
            CalendarAdded.remember(entry: CalendarEditor.lastSavedIdentifier, for: event)
            self?.calendarAddedNow.insert(CalendarAdded.id(event))
            Haptics.like()
            self?.notify(L10n.Events.addedToCalendar)
        }, closed: closed)
        #else
        do {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(ItemFixtures.fileName(event.title))
            let file = EventMarks.availability(prefill.ics(uid: event.id), interested: interested)
            try Data(file.utf8).write(to: url, options: .atomic)
            if !ProcessInfo.processInfo.arguments.contains("-SHUITest") { NSWorkspace.shared.open(url) }
        } catch {
            notify(ItemCopy.error(error))
        }
        closed()
        #endif
    }
}
