// Group chat actions (docs/specs/group-chats.md): create, add, remove, leave, rename, photo,
// admin roles and mute. Live mode goes through the shared Rust core (`LiveSession` group ops:
// MLS commits, the sealed name/photo record, the guideline and image checks); the demo keeps
// groups on this device (`DemoState` group actions in GroupChats.swift).
//
// Invite links (docs/specs/group-invite-links.md): live through `LiveGroupLinks.swift`, the demo
// through `DemoState` link ops (GroupInvites.swift).
//
// Web counterparts: frontend/src/lib/group-chats.ts (groups(), demoGroups, canCreateGroups,
// groupCandidates), frontend/src/lib/backend/real.ts (realGroups),
// frontend/src/lib/pages/ChatsPage.tsx (NewGroupDialog / GroupInfo wiring)
import SwiftUI
import SocialHubKit

extension AppModel {
    /// Creating groups is for accounts (and the demo); guests join groups they're added to.
    var canCreateGroups: Bool { guest.live?.canCreateGroups ?? true }
    /// With Guest and Plus guests start small groups too, never communities.
    var canStartGroups: Bool { guest.live?.canStartGroups ?? true }
    /// What the plan allows; `-SHGroupLimit 5` (UI tests): a guest's group.
    var planLimits: PlanLimits {
        let arguments = ProcessInfo.processInfo.arguments
        if GuestPlus.isOn(), arguments.contains("-SHUITest"), let index = arguments.firstIndex(of: "-SHGroupLimit"),
           arguments.indices.contains(index + 1), let size = Int(arguments[index + 1]) {
            return PlanLimits(free: true, groupMembers: size, plusGroupMembers: 50)
        }
        return guest.live?.planLimits ?? PlanLimits()
    }
    /// Their own group without Plus: the sheet says what to do with one person too many.
    func groupIsLimited(_ group: GroupMeta?) -> Bool { planLimits.free && group?.creatorId == "me" }

    /// People you've met and close friends who could be in a group.
    func groupCandidates(search: String = "", exclude: [String] = []) -> [Person] {
        GroupChats.candidates(state.people, search: search, exclude: exclude, liveOnly: guest.isLive)
    }

    /// "Invite people": the 4 people you most recently chatted with (web `recentGroupCandidates`).
    func recentGroupCandidates() -> [Person] {
        GroupChats.recentCandidates(state.conversations, candidates: groupCandidates())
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
        if let live = guest.live {
            try await live.setGroupPhoto(id, photo: photo)
            mirrorLive()
            // The invite link's preview shows the new photo (web realGroups `setPhoto`).
            if let thumb = photo?.thumb, let small = GroupLinkPhoto.small(thumb) { await live.refreshGroupLinkPreview(id, photo: small) }
            return
        }
        try state.setGroupPhoto(id, photo: photo?.thumb)
    }

    // MARK: Invite links (docs/specs/group-invite-links.md)

    func groupLink(_ id: String) async throws -> GroupInviteLink? {
        if let live = guest.live { return try await live.groupLink(id) }
        return try state.groupLink(id)
    }

    func createGroupLink(_ id: String, reset: Bool = false, expiresInDays: Int? = nil, maxJoins: Int? = nil,
                         approval: Bool? = nil) async throws -> GroupInviteLink {
        if let live = guest.live {
            let photo = conversation(id)?.group?.photo.flatMap(GroupLinkPhoto.small)
            return try await live.createGroupLink(id, reset: reset, expiresInDays: expiresInDays, maxJoins: maxJoins,
                                                  approval: approval, photo: photo)
        }
        let fresh = reset || state.conversations.first { $0.id == id }?.group?.inviteLink == nil
        let link = try state.createGroupLink(id, reset: reset, expiresInDays: expiresInDays, maxJoins: maxJoins, approval: approval)
        if fresh { demoAskToJoin(id) }
        return link
    }

    func updateGroupLink(_ id: String, expiresInDays: Int? = nil, maxJoins: Int? = nil, approval: Bool? = nil) async throws -> GroupInviteLink {
        if let live = guest.live {
            return try await live.updateGroupLink(id, expiresInDays: expiresInDays, maxJoins: maxJoins, approval: approval)
        }
        return try state.updateGroupLink(id, expiresInDays: expiresInDays, maxJoins: maxJoins, approval: approval)
    }

    /// Demo: someone asks to join a moment after a link is made (web `demoAskToJoin`, 1.8 s).
    private func demoAskToJoin(_ id: String) {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: GroupInvites.demoApproval)
            guard let self, self.guest.live == nil else { return }
            self.state.demoAskToJoin(id)
        }
    }

    /// Admins: who is asking to join a group (live: from the core; demo: kept with the group).
    func joinRequests(_ id: String) -> [GroupJoinRequest] {
        if let live = guest.live { return live.joinRequests[id] ?? [] }
        return conversation(id)?.group?.joinRequests ?? []
    }

    func approveJoin(_ id: String, request: String) async throws {
        if let live = guest.live { try await live.approveJoin(id, request: request); mirrorLive(); return }
        try state.approveJoin(id, request: request)
    }

    func declineJoin(_ id: String, request: String) async throws {
        if let live = guest.live { try await live.declineJoin(id, request: request); return }
        try state.declineJoin(id, request: request)
    }

    func revokeGroupLink(_ id: String) async throws {
        if let live = guest.live { try await live.revokeGroupLink(id); return }
        try state.revokeGroupLink(id)
    }

    /// What an opened link shows before joining.
    func inspectGroupLink(_ invite: GroupInvite) async throws -> GroupInvitePreview {
        if let live = guest.live { return try await live.inspectGroupLink(invite) }
        return try state.inspectGroupLink(invite)
    }

    /// The device needs a name and the current terms before joining as a guest (signed-in
    /// accounts and guests with a name just tap Join).
    var groupJoinNeedsProfile: Bool {
        if let live = guest.live { return !live.isSignedIn && !guest.hasProfile }
        return guest.active && !guest.hasProfile
    }

    /// Joins through the link (after the name and terms when needed) and returns the chat id;
    /// `onWaiting` runs while a member's device is asked to add this one.
    func joinGroupLink(_ invite: GroupInvite, name: String?, onWaiting: @escaping @MainActor (JoinWaiting) -> Void) async throws -> String {
        if let name, groupJoinNeedsProfile { guest.accept(name: name) }
        if let live = guest.live {
            let id = try await live.joinGroupLink(invite, onWaiting: onWaiting)
            mirrorLive()
            return id
        }
        // The sample group approves each person: an admin there accepts after a moment.
        let preview = try state.inspectGroupLink(invite)
        if !preview.member && !preview.full {
            onWaiting(.approval)
            try await Task.sleep(for: GroupInvites.demoApproval)
        }
        return try state.joinGroupLink(invite)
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
        notify(L10n.Groups.left(name: title))
    }

    /// Mute from group info (the chat list's choices) or unmute (`nil`).
    func setGroupMuted(_ id: String, _ choice: MuteChoice?) {
        if let choice { muteChat(id, choice) } else {
            state.setChatMuted(id, until: nil)
            syncChatMute(id, until: nil)
            notify(L10n.Chats.notificationsOn)
        }
    }

    /// Opens a new group's chat.
    /// A group link for a group you're already in (docs/specs/group-invite-links.md): close
    /// whatever is presented and show the group's chat on the Chats tab.
    /// Closes every sheet, dialog and menu, so the page opened next is the one on screen.
    func dismissPresentations() {
        groupInvite = nil
        groupInviteSheet = nil
        communitySheet = nil
        itemSheet = nil
        overlay = .none
        postMenu = nil
        postDialog = nil
        commentMenu = nil
        peopleSetupField = nil
        inviteLink = nil
        connectionScan = nil
        contactInvitePreview = nil
        profileLinkSheet = nil
        profileLinkMetChat = nil
        deviceApprovalCode = nil
        securitySheet = nil
        inAppShare = nil
        pendingAdd = nil
        guest.signupOpen = false
        guest.closeProfileLogin()
        PlanStore.shared.upgrade = nil
        calls?.minimize()
        dismissRequests += 1
        SystemSheets.dismissAll()
    }

    func showGroupChat(_ id: String) {
        dismissPresentations()
        if section != .chats { select(.chats) }
        show(.chat(id))
    }

    func openNewGroup(_ id: String) {
        openChat(id)
    }
}
