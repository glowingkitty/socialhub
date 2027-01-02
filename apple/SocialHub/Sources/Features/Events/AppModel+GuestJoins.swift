// Events joined without an account (docs/specs/home.md): the public list says nothing about the reader, so
// this device remembers them, sealed. A public calendar's entry stays here alone; for a member's event the
// server has the answer and the host's list, everyone else sees only the count.
//
// Web counterparts: frontend/src/lib/guest-joins.ts, join-state.ts (readyToJoin), backend/real.ts
// (showGuestJoins, keepGuestJoins)
import Foundation
import SocialHubKit

enum GuestJoins {
    enum Kind: String { case listings = "guestJoinedListings", events = "guestJoinedEvents" } // i18n-ignore: storage keys

    static func ids(_ kind: Kind) -> [String] { PrivatePrefs.shared.stringArray(forKey: kind.rawValue) ?? [] }

    static func remember(_ kind: Kind, _ id: String, joined: Bool) {
        let kept = ids(kind).filter { $0 != id } + (joined ? [id] : [])
        if kept.isEmpty { PrivatePrefs.shared.removeObject(forKey: kind.rawValue) } else { PrivatePrefs.shared.set(kept, forKey: kind.rawValue) }
    }

    static func forget() {
        for kind in [Kind.listings, .events] { PrivatePrefs.shared.removeObject(forKey: kind.rawValue) }
    }
}

extension AppModel {
    /// Live, without an account: joining works, the star does not.
    var joinsAsGuest: Bool { guest.isLive && guest.live?.isSignedIn != true }

    /// Before the first event someone joins without an account: name, picture and terms once. False when
    /// it was closed.
    func readyToJoin() async -> Bool {
        guard joinsAsGuest, let live = guest.live else { return true }
        do {
            try await live.ensureGuestIdentity(.event)
            return true
        } catch {
            if CoreErrors.code(error) != CoreError.profileRequired.code { notify(ItemCopy.error(error)) }
            return false
        }
    }

    /// A guest's answer to a member's event, sent and then shown from the server's view of it.
    func guestAnswer(_ id: String, joined: Bool, _ send: (LiveSession) async throws -> Void) async throws {
        guard let live = guest.live else { throw CoreError.accountRequired }
        // The device registers with the server at the first event of a member.
        try await live.connectDevice(.event)
        try await send(live)
        GuestJoins.remember(.events, id, joined: joined)
        await showGuestEvent(id)
    }

    func guestListing(_ id: String, joined: Bool) {
        GuestJoins.remember(.listings, id, joined: joined)
        showGuestListings()
    }

    private func showGuestListings() {
        joinedListings = Set(GuestJoins.ids(.listings))
        for index in publicEvents.indices where publicEvents[index].isListingLike {
            publicEvents[index].going = joinedListings.contains(publicEvents[index].id)
        }
    }

    private func showGuestEvent(_ id: String) async {
        guard let live = guest.live, let event = try? await live.event(id), joinsAsGuest else { return }
        if let index = publicEvents.firstIndex(where: { $0.id == id }) { publicEvents[index] = event } else { publicEvents.append(event) }
    }

    /// The guest's own answers onto the public list, read one by one: there are few.
    func showGuestJoins() async {
        guard joinsAsGuest else { return }
        showGuestListings()
        guard guest.live?.phase == .guest else { return }
        for id in GuestJoins.ids(.events) { await showGuestEvent(id) }
    }

    /// Joined from a public calendar before the account: into the account's encrypted list, once.
    func keepGuestJoins(_ live: LiveSession) async {
        do {
            for id in GuestJoins.ids(.listings) { try await live.joinListing(id, joined: true) }
            GuestJoins.forget()
        } catch {} // Kept for the next time.
    }
}
