// Profile actions: follow, Met ↔ Close friend, remove connection, "We've met" requests,
// starting a chat from a profile, saving your own profile and answering a meeting request.
// State changes go through `state`, which the app model persists.
//
// Web counterparts: frontend/src/lib/pages/ProfilePage.tsx (follow, setRelation,
// removeConnection, sendMeetingRequest, withdrawMeetingRequest, saveProfile, message),
// frontend/src/lib/components/ShareProfile.tsx (accept), frontend/src/lib/demo.ts (startChat)
import SwiftUI
import SocialHubKit

extension AppModel {
    func profileToggleFollow(_ id: String) {
        updatePerson(id) { $0.following.toggle() }
    }

    func profileSetRelation(_ id: String, _ relation: ProfileRelation) {
        updatePerson(id) { $0.closeFriend = relation == .closeFriend }
    }

    /// No longer met, no longer a close friend (after the confirmation sheet).
    func profileRemoveConnection(_ id: String) {
        updatePerson(id) { person in
            person.connected = false
            person.closeFriend = false
        }
        state.meetingRequests[id] = nil
    }

    /// "We've met", confirmed in the sheet: they'll be asked to confirm.
    func profileSendMeetingRequest(_ id: String) {
        state.meetingRequests[id] = "We’ve met"
        let first = ProfileInfo.firstName(person(id)?.name ?? "")
        notify("Request sent. \(first) will be asked to confirm.")
    }

    func profileWithdrawMeetingRequest(_ id: String) {
        state.meetingRequests[id] = nil
        notify("Request withdrawn.")
    }

    func profileRequestPending(_ id: String) -> Bool {
        state.meetingRequests[id] != nil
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

    func profileSaveOwn(name: String, about: String, address: HomeAddress?, interests: [OwnInterest]? = nil) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        updatePerson("me") { me in
            me.name = String(trimmed.prefix(80))
            me.about = about.trimmingCharacters(in: .whitespacesAndNewlines)
            me.homeAddress = address
            if let interests {
                let split = Interests.split(interests)
                me.interests = split.interests
                me.privateInterests = split.privateInterests
            }
        }
        notify("Your demo profile has been updated.")
    }

    /// "X says you have met" → Accept connection.
    func profileAcceptMeetingRequest(from id: String) {
        updatePerson(id) { person in
            person.connected = true
            person.following = true
        }
        state.meetingRequests[id] = nil
    }

    /// Edit the shared display name or channels of a share preset (own profile).
    func profileUpdatePreset(_ id: String, _ change: (inout SharePreset) -> Void) {
        guard let index = state.sharePresets.firstIndex(where: { $0.id == id }) else { return }
        change(&state.sharePresets[index])
    }
}
