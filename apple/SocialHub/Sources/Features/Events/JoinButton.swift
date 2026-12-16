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

    private var pending: Bool { event.rsvp?.approval == .pending }
    private var declined: Bool { event.rsvp?.approval == .declined }
    private var going: Bool { event.going && !pending && !declined }
    private var over: Bool { ItemDates.isOver(event.endsAt) }
    private var asks: Bool {
        event.listingSource == nil && event.own != true && event.body?.signup?.approval == true
    }
    private var label: String {
        if pending { return compact ? L10n.Events.approvalPending : ItemCopy.pending }
        if going { return compact ? L10n.Events.leave : ItemCopy.leave }
        return compact ? L10n.Events.join : asks ? ItemCopy.ask : ItemCopy.join
    }

    var body: some View {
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
            .disabled(busy || over || declined)
            .accessibilityLabel(compact ? "\(label), \(event.title)" : label) // i18n-ignore: translated parts
            .accessibilityAddTraits(going || pending ? .isSelected : [])
            .accessibilityIdentifier(compact ? "event-card-join-\(event.id)" : "event-going")
            if !compact && declined {
                Text(ItemCopy.declined).font(.lexend(13)).foregroundStyle(theme.muted).accessibilityIdentifier("event-declined")
            }
        }
    }

    private func press() {
        guard !busy else { return }
        busy = true
        Task {
            if going || pending { await model.leave(event) } else { await model.join(event) }
            busy = false
        }
    }
}

extension AppModel {
    private var joinNeedsAccount: Bool { guest.isLive && guest.live?.isSignedIn != true }

    func join(_ event: EventItem) async {
        if joinNeedsAccount { notify(L10n.Events.joinNeedsAccount); return }
        let own = event.own == true || event.hostId == state.me.id
        let listing = event.listingSource != nil
        if !own && !listing && !(event.body?.signup?.questions ?? []).isEmpty {
            withAnimation(Motion.fade) { itemSheet = .signup(event) }
            return
        }
        let asks = !own && !listing && event.body?.signup?.approval == true
        do {
            if listing { try await setListing(event.id, joined: true) }
            else if asks { try await signup(event.id, answers: [:]) }
            else { try await answer(event.id, .going) }
            notify(asks ? ItemCopy.askedHost : ItemCopy.rsvpNotice(.going))
            if !asks { openCalendar(afterJoining: event) }
        } catch {
            notify(ItemCopy.error(error))
        }
    }

    func leave(_ event: EventItem) async {
        do {
            if event.listingSource != nil { try await setListing(event.id, joined: false) }
            else { try await answer(event.id, nil) }
            notify(ItemCopy.rsvpNotice(nil))
            EventReminders.shared.update()
        } catch {
            notify(ItemCopy.error(error))
        }
    }

    private func setListing(_ id: String, joined: Bool) async throws {
        if let live = liveItems {
            try await live.joinListing(id, joined: joined)
            mirrorLive()
        } else {
            if joined { joinedListings.insert(id) } else { joinedListings.remove(id) }
            UserDefaults.standard.set(joinedListings.sorted(), forKey: "joinedListings") // i18n-ignore: defaults key
            if let index = state.events.firstIndex(where: { $0.id == id }) { state.events[index].going = joined }
        }
        Haptics.like()
    }

    /// Joining opens the calendar entry to confirm; notifications are asked for once it closes.
    func openCalendar(afterJoining event: EventItem) {
        let remind = {
            ChatReminders.shared.askPermission()
            EventReminders.shared.update()
        }
        if CalendarAdded.contains(event) { remind() } else { addToCalendar(event, closed: remind) }
    }

    func addToCalendar(_ event: EventItem, closed: @escaping () -> Void = {}) {
        let prefill = CalendarPrefill(event: event, link: SharedPostLink.gathering(kind: "event", id: event.id))
        // UI tests read what the editor was given (the editor is system UI).
        if ProcessInfo.processInfo.arguments.contains("-SHUITest") {
            calendarEntry = "\(prefill.title) | \(prefill.timeZone.identifier) | \(prefill.location)" // i18n-ignore: test marker
        }
        #if os(iOS)
        CalendarEditor.present(prefill, saved: { [weak self] in
            CalendarAdded.insert(event)
            self?.calendarAddedNow.insert(CalendarAdded.id(event))
            Haptics.like()
            self?.notify(L10n.Events.addedToCalendar)
        }, closed: closed)
        #else
        // Calendar asks which calendar to add it to; whether it was added is not reported back.
        do {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(ItemFixtures.fileName(event.title))
            try Data(prefill.ics(uid: event.id).utf8).write(to: url, options: .atomic)
            if !ProcessInfo.processInfo.arguments.contains("-SHUITest") { NSWorkspace.shared.open(url) }
        } catch {
            notify(ItemCopy.error(error))
        }
        closed()
        #endif
    }
}
