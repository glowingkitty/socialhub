// Group chat actions (docs/specs/group-chats.md): create, add, remove, leave, rename, photo,
// admin roles and mute. Live mode goes through the shared Rust core (`LiveSession` group ops:
// MLS commits, the sealed name/photo record, the guideline and image checks); the demo keeps
// groups on this device (`DemoState` group actions in GroupChats.swift).
//
// Web counterparts: frontend/src/lib/group-chats.ts (groups(), demoGroups, canCreateGroups,
// groupCandidates), frontend/src/lib/backend/real.ts (realGroups),
// frontend/src/lib/pages/ChatsPage.tsx (NewGroupDialog / GroupInfo wiring)
import SwiftUI
import SocialHubKit

extension AppModel {
    /// Creating groups is for accounts (and the demo); guests join groups they're added to.
    var canCreateGroups: Bool { guest.live?.canCreateGroups ?? true }

    /// People you've met and close friends who could be in a group.
    func groupCandidates(search: String = "", exclude: [String] = []) -> [Person] {
        GroupChats.candidates(state.people, search: search, exclude: exclude, liveOnly: guest.isLive)
    }

    func createGroup(name: String, personIds: [String], photo: PreparedProfilePhoto?) async throws -> String {
        if let live = guest.live {
            let id = try await live.createGroup(name: name, personIds: personIds, photo: photo)
            mirrorLive()
            return id
        }
        return try state.createGroup(name: name, personIds: personIds, photo: photo?.thumb)
    }

    func addToGroup(_ id: String, personIds: [String]) async throws {
        if let live = guest.live { try await live.addToGroup(id, personIds: personIds); mirrorLive(); return }
        try state.addToGroup(id, personIds: personIds)
    }

    func removeFromGroup(_ id: String, personId: String) async throws {
        if let live = guest.live { try await live.removeFromGroup(id, personId: personId); mirrorLive(); return }
        try state.removeFromGroup(id, personId: personId)
    }

    func renameGroup(_ id: String, name: String) async throws {
        if let live = guest.live { try await live.renameGroup(id, name: name); mirrorLive(); return }
        try state.renameGroup(id, name: name)
    }

    func setGroupPhoto(_ id: String, photo: PreparedProfilePhoto?) async throws {
        if let live = guest.live { try await live.setGroupPhoto(id, photo: photo); mirrorLive(); return }
        try state.setGroupPhoto(id, photo: photo?.thumb)
    }

    func setGroupAdmin(_ id: String, personId: String, admin: Bool) async throws {
        if let live = guest.live { try await live.setGroupAdmin(id, personId: personId, admin: admin); mirrorLive(); return }
        try state.setGroupAdmin(id, personId: personId, admin: admin)
    }

    /// Leave: the chat leaves the list and its page closes.
    func leaveGroup(_ id: String) async throws {
        let title = conversation(id)?.title ?? ""
        if let live = guest.live { try await live.leaveGroup(id); mirrorLive() } else { try state.leaveGroup(id) }
        for (section, stack) in routes where stack.contains(.chat(id)) {
            routes[section] = stack.filter { $0 != .chat(id) }
        }
        notify("You left \u{201C}\(title)\u{201D}")
    }

    /// Mute from group info (the chat list's choices) or unmute (`nil`).
    func setGroupMuted(_ id: String, _ choice: MuteChoice?) {
        if let choice { muteChat(id, choice) } else {
            state.setChatMuted(id, until: nil)
            notify("Notifications on")
        }
    }

    /// Opens a new group's chat.
    func openNewGroup(_ id: String) {
        openChat(id)
    }
}
