// Profile actions: follow, Met ↔ Close friend, remove connection, "We've met" requests,
// starting a chat from a profile (your own About me is saved in place: OwnAboutView.swift;
// requests: People/AppModel+Requests.swift).
// State changes go through `state`, which the app model persists.
//
// Web counterparts: frontend/src/lib/pages/ProfilePage.tsx (follow, setRelation,
// removeConnection, sendMeetingRequest, withdrawMeetingRequest, message),
// frontend/src/lib/demo.ts (startChat)
import SwiftUI
import SocialHubKit

extension AppModel {
    func profileToggleFollow(_ id: String) {
        updatePerson(id) { $0.following.toggle() }
    }

    func profileSetRelation(_ id: String, _ relation: ProfileRelation) {
        if let live = guest.live, live.isSignedIn, id.hasPrefix(LiveMirror.personPrefix) {
            Task {
                do { try await live.setCloseFriend(id, relation == .closeFriend) } catch { notify(CoreErrors.message(error)) }
            }
            return
        }
        updatePerson(id) { $0.closeFriend = relation == .closeFriend }
    }

    /// No longer met, no longer a close friend (after the confirmation sheet).
    func profileRemoveConnection(_ id: String) {
        if let live = guest.live, live.isSignedIn, id.hasPrefix(LiveMirror.personPrefix) {
            Task {
                do { try await live.removeConnection(id) } catch { notify(CoreErrors.message(error)) }
            }
            return
        }
        updatePerson(id) { person in
            person.connected = false
            person.closeFriend = false
        }
        state.meetingRequests[id] = nil
    }

    /// "We've met", confirmed in the sheet: they'll be asked to confirm.
    func profileSendMeetingRequest(_ id: String) {
        let first = ProfileInfo.firstName(person(id)?.name ?? "")
        if let live = guest.live {
            let fromLink = state.conversations.contains { $0.link != nil && $0.personIds.first == id }
            Task {
                do {
                    try await live.sendMetRequest(id, fromLinkChat: fromLink)
                    notify(L10n.Profile.meetRequestSent(name: first))
                } catch { notify(CoreErrors.message(error)) }
            }
        } else {
            state.meetingRequests[id] = "We’ve met" // i18n-ignore: stored request kind
            notify(L10n.Profile.meetRequestSent(name: first))
        }
    }

    func profileWithdrawMeetingRequest(_ id: String) {
        if let live = guest.live, let request = live.outgoing.first(where: { $0.personId == id }) {
            Task {
                do {
                    try await live.cancelMetRequest(request.id)
                    notify(L10n.Profile.requestWithdrawn)
                } catch { notify(CoreErrors.message(error)) }
            }
        } else if !guest.isLive {
            state.meetingRequests[id] = nil
            notify(L10n.Profile.requestWithdrawn)
        }
    }

    func profileRequestPending(_ id: String) -> Bool {
        guard let live = guest.live else { return state.meetingRequests[id] != nil }
        return live.outgoing.contains { $0.personId == id }
    }

    func profileRemindMeeting(_ id: String) {
        guard let live = guest.live, let pending = live.outgoing.first(where: { $0.personId == id }) else { return }
        Task {
            do {
                try await live.remindMetRequest(pending.id)
                notify(L10n.Profile.metReminderSent)
            } catch { notify(CoreErrors.message(error)) }
        }
    }

    func profileCall(_ person: Person) {
        Task {
            do {
                let id: String
                if let live = guest.live {
                    id = try await live.createChat(with: person.id)
                    mirrorLive()
                } else {
                    id = state.startChat(with: person)
                }
                startCall(id)
            } catch { notify(CoreErrors.message(error)) }
        }
    }

    /// The one-to-one conversation with this person (created when missing), opened as a page.
    func profileMessage(_ id: String) {
        if guest.isLive {
            openLiveChat(with: id, push: true)
            return
        }
        guard let person = person(id) else { return }
        let chatId = ProfileChat.start(with: person, in: &state.conversations)
        push(.chat(chatId))
    }

    /// Edit the shared display name or channels of a share preset (own profile).
    // MARK: Profiles from a group (docs/specs/group-chats.md "Profiles from a group")

    /// Signed in as a guest who joined a group by link (no account; the core's `anonymous`).
    var viewerIsLinkGuest: Bool { guest.live?.status?.signedIn == true && guest.live?.status?.anonymous == true }

    /// A one-to-one chat with a guest from a shared group (or, as a guest, with a member): the
    /// core creates it at once, the server lets the shared group vouch for it (web ProfilePage
    /// `message()` → `chats.create`). Not gated by the guest-preview sign-up prompt: a link guest
    /// may write to the people in their group.
    func openGroupGuestChat(_ personId: String) {
        guard let live = guest.live else { return profileMessage(personId) }
        Task { @MainActor in
            do {
                let id = try await live.createChat(with: personId)
                mirrorLive()
                push(.chat(id))
            } catch {
                notify(CoreErrors.message(error))
            }
        }
    }

    /// Report someone's profile (kind `profile`; web ProfilePage → `posts.report`). The demo has
    /// no reviewers, so only live accounts send it.
    func reportProfile(_ personId: String, reason: ReportReason, note: String) async throws {
        guard let live = guest.live, personId.hasPrefix(LiveMirror.personPrefix) else { return }
        _ = try await live.report(ReportRequest(kind: .profile, id: personId, reason: reason, note: note))
    }

    func profileUpdatePreset(_ id: String, _ change: (inout SharePreset) -> Void) {
        guard let index = state.sharePresets.firstIndex(where: { $0.id == id }) else { return }
        change(&state.sharePresets[index])
    }
}
