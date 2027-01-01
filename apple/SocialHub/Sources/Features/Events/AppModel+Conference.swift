// Conference schedules on the app model: the programme of a parent event and the server search
// (the public endpoints, the same for guests and accounts), which sessions can be starred, and the
// change check of starred sessions (banner on the session, local notification).
//
// Web counterparts: frontend/src/lib/conference.ts, frontend/src/lib/conference-changes.ts
import Foundation
import SocialHubKit

extension AppModel {
    /// Going or interested (this account's private marks, or the event's own flags).
    func isMarked(_ id: String) -> Bool {
        if joinedListings.contains(id) || interestedEvents.contains(id) { return true }
        guard let event = event(id) else { return false }
        return event.going || event.interested
    }

    /// A session can be starred only while its conference is marked Going or Interested (a star that
    /// is already set can always be removed).
    func canStar(_ session: EventItem) -> Bool {
        guard let parent = session.parentEventId else { return true }
        return isMarked(parent) || isMarked(session.id)
    }

    /// "Mark 40C3 as Going or Interested first to star sessions" (for a session or for the parent itself).
    func starHint(forParent parentId: String) -> String {
        ConferenceText.starHint(name: conference(of: parentId)?.label ?? event(parentId)?.title ?? "")
    }

    /// The parent event's conference: its own summary, or the one its schedule came with.
    func conference(of parentId: String) -> ConferenceSummary? {
        event(parentId)?.conference ?? conferenceProgrammes[parentId]?.conference
    }

    /// The programme of a conference event from the server (`GET /public/events/{id}/schedule`).
    func loadConference(_ parentId: String) {
        guard guest.isLive else { return }
        Task {
            guard let value = try? await publicCatalog(ConferenceViews.schedulePath(parentId)) else { return }
            var programme = ConferenceViews.programme(value)
            if programme.conference == nil { programme.conference = event(parentId)?.conference }
            guard !programme.sessions.isEmpty || programme.conference != nil else { return }
            conferenceProgrammes[parentId] = programme
            guest.live?.knownListingIds.formUnion(programme.sessions.map(\.id) + [parentId])
            checkConferenceChanges()
        }
    }

    /// On launch and every 15 minutes (the reminders loop): the programmes of the conferences the
    /// person marked or opened, then the change check.
    func refreshConferences() {
        guard guest.isLive else { return }
        let parents = catalogEvents.filter { $0.conference != nil && $0.parentEventId == nil }
        for parent in parents where isMarked(parent.id) || conferenceProgrammes[parent.id] != nil {
            loadConference(parent.id)
        }
        checkConferenceChanges()
    }

    /// The events search also asks the server (from two characters): sessions come back as results.
    func searchSessions(_ query: String) async {
        guard guest.isLive, let path = ConferenceViews.searchPath(query) else {
            if !searchedSessions.isEmpty { searchedSessions = [] }
            return
        }
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled, let value = try? await publicCatalog(path), !Task.isCancelled else { return }
        let found = ConferenceViews.searchResults(value).filter { $0.parentEventId != nil }
        guest.live?.knownListingIds.formUnion(found.map(\.id))
        searchedSessions = found
    }

    /// The star on a session row: Interested on or off (Going is left through the page's Leave button).
    /// No calendar sheet per star; the usual reminders follow.
    func toggleStar(_ session: EventItem) async {
        guard canStar(session) else { notify(starHint(forParent: session.parentEventId ?? "")); return }
        // A star is kept in an account; a guest's sessions are joined, on this device only.
        if joinsAsGuest {
            if session.going { await leave(session) } else { await join(session) }
            return
        }
        let on = !(session.going || session.interested)
        do {
            if !on && session.going {
                await leave(session)
                return
            }
            try await answer(session.id, on ? .interested : nil)
            if on {
                seedConferenceChange(session.id)
                ChatReminders.shared.askPermission()
            }
            notify(on ? ItemCopy.rsvpNotice(.interested) : L10n.Events.interestCleared)
            EventReminders.shared.update()
        } catch {
            notify(ItemCopy.error(error))
        }
    }

    /// A star sets the baseline: only changes after it are announced.
    func seedConferenceChange(_ id: String) {
        guard let event = event(id), event.imported != nil else { return }
        let next = ConferenceChanges.seeded(event, in: conferenceSeen)
        guard next != conferenceSeen else { return }
        conferenceSeen = next
        ConferenceChanges.save(next)
    }

    /// Starred sessions that were cancelled, moved or got a new room since the last announcement.
    func checkConferenceChanges() {
        let marked = catalogEvents.filter { $0.imported != nil && ($0.going || $0.interested) }
        let result = ConferenceChanges.check(marked: marked, seen: conferenceSeen)
        guard result.seen != conferenceSeen else { return }
        conferenceSeen = result.seen
        ConferenceChanges.save(result.seen)
        if !result.notices.isEmpty { EventReminders.shared.announce(result.notices, locked: appLock.settings.enabled) }
    }
}
