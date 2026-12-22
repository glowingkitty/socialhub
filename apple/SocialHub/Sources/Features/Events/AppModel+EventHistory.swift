// Past events, local-first (docs/specs/events-projects.md "Past events"). The server lists an
// event only until it ends, so "Past" (a profile's Events tab, My events) reads what this
// device kept: the events you answered (going, interested) or host, as they were last shown.
// Accounts keep them inside the sealed feed record (kit FeedSnapshot `history`, AES-GCM, key in
// the Keychain), cleared with it; the demo shows its own past events (fixtures `pastEvents`).
//
// Web counterparts: frontend/src/lib/event-history.ts, frontend/src/lib/joined.ts
import Foundation
import SocialHubKit

extension AppModel {
    /// What this device knows about events that the live list may no longer have.
    var keptEvents: [EventItem] { guest.isLive ? eventHistory : fixtures.pastEvents ?? [] }

    /// The live list first, then what only this device kept.
    var knownEvents: [EventItem] { Joined.unique(catalogEvents + keptEvents) }

    /// Yours to keep: you answered it or host it.
    func keptEvent(_ event: EventItem) -> Bool {
        !isFiller(event: event) && (event.going || event.interested || event.own == true
            || (event.hostId != nil && event.hostId == state.me.id))
    }

    /// After a fresh events list (accounts): what the device keeps for "Past".
    func rememberEvents(_ fresh: [EventItem]) {
        let next = Joined.keepHistory(eventHistory, fresh: fresh, keep: keptEvent)
        if next != eventHistory { eventHistory = next }
    }

    /// My events: everything you go to or are interested in (upcoming, going first), or what
    /// you went to, were interested in or host (past, newest first).
    func myEvents(past: Bool) -> [EventItem] {
        past ? Joined.past(knownEvents.filter { !isFiller(event: $0) }, mine: { $0.own == true || ($0.hostId != nil && $0.hostId == self.state.me.id) })
            : Joined.upcoming(catalogEvents.filter { !isFiller(event: $0) })
    }
}
