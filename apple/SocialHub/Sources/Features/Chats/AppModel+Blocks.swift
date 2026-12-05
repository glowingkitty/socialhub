// Block from a chat's info page (owner, 5 Dec 2026) and undo it in Settings → Privacy and
// security → Blocked people. Blocking goes further than the post/comment block after a report
// (AppModel+Moderation.swift `blockPerson`): accounts get the server's block (it ends the
// connection, removes them from your people and stops their messages, calls and new message
// requests; they aren't told); demo people lose the connection on this device. Both join the
// synced `blocked_people` list. Unblocking never reconnects (a new "We've met" is needed).
//
// Web counterparts: frontend/src/lib/blocks.ts (blockFromChat, unblockPerson)
import SwiftUI
import SocialHubKit

extension AppModel {
    /// The server block (accounts) or the lost connection (demo), then the synced list.
    func blockFromChat(_ personId: String) async throws {
        if let live = guest.live, live.isSignedIn, personId.hasPrefix(LiveMirror.personPrefix) {
            try await live.blockAccount(personId)
            try? await live.refreshConnections()
            mirrorLive()
        } else {
            updatePerson(personId) { person in
                person.connected = false
                person.closeFriend = false
            }
        }
        blockPerson(personId)
    }

    /// Settings → Blocked people: undo a block. It never reconnects.
    func unblockPerson(_ personId: String) async throws {
        if let live = guest.live, live.isSignedIn, personId.hasPrefix(LiveMirror.personPrefix) {
            try await live.unblockAccount(personId)
        }
        blockedPeople = BlockedPeople.removing(personId, from: blockedPeople)
        UserDefaults.standard.set(blockedPeople, forKey: BlockedPeople.storageKey)
        guard let live = guest.live, live.isSignedIn else { return }
        let list = BlockedPeople.preference(blockedPeople)
        Task { try? await live.setPreference(BlockedPeople.preferenceKey, list) }
    }

    /// A one-to-one chat with someone you blocked: no composer and no call button.
    func chatBlocked(_ chat: Conversation) -> Bool {
        !GroupChats.isGroup(chat) && chat.request == nil && isBlocked(chat.personIds.first)
    }
}
