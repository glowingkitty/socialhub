// Group invite links on the live core (docs/specs/group-invite-links.md). Every op is the web's
// core op with the same arguments: the core keeps the token and secret in the group's sealed
// record, gives the server the token's hash and a sealed preview, makes the join request's proof
// and, on members' devices, checks requests and adds the joiner with an MLS commit
// (`group_maintain`). Nothing of that is done in Swift.
//
// Web counterparts: frontend/src/lib/backend/real.ts (realGroups `inviteLink`,
// `createInviteLink`, `updateInviteLink`, `revokeInviteLink`, `inspectInvite`, `joinInvite`,
// `setPhoto` preview refresh, the throttled `group_maintain` in `chats()`)
import Foundation

extension LiveSession {
    /// The group's current link (members; the token and key come from the sealed record), or nil
    /// when it is off.
    public func groupLink(_ id: String) async throws -> GroupInviteLink? {
        GroupInviteLink(try await call("group_link", ["id": .string(id)]))
    }

    /// Makes the link (or, with `reset`, a new one; the old one stops at once). `photo` is the
    /// group photo as a small JPEG (≤ 160 px, ≤ 48 KiB) for the preview, if there is one.
    public func createGroupLink(_ id: String, reset: Bool = false, expiresInDays: Int? = nil, maxJoins: Int? = nil,
                                approval: Bool? = nil, photo: Data? = nil) async throws -> GroupInviteLink {
        var args: [String: JSONValue] = ["id": .string(id), "reset": .bool(reset)]
        if let expiresInDays { args["expires_in_days"] = .number(Double(expiresInDays)) }
        if let maxJoins { args["max_joins"] = .number(Double(maxJoins)) }
        if let approval { args["approval"] = .bool(approval) }
        guard let link = GroupInviteLink(try await call("group_link_create", .object(args), bytes: photo)) else {
            throw CoreError("invalid_group_link")
        }
        return link
    }

    /// How long the link works (days, 0 = never) and how many may join (0 = no limit).
    public func updateGroupLink(_ id: String, expiresInDays: Int? = nil, maxJoins: Int? = nil,
                                approval: Bool? = nil) async throws -> GroupInviteLink {
        var args: [String: JSONValue] = ["id": .string(id)]
        if let expiresInDays { args["expires_in_days"] = .number(Double(expiresInDays)) }
        if let maxJoins { args["max_joins"] = .number(Double(maxJoins)) }
        if let approval { args["approval"] = .bool(approval) }
        guard let link = GroupInviteLink(try await call("group_link_settings", .object(args))) else {
            throw CoreError("invalid_group_link")
        }
        return link
    }

    /// Turns the link off (it stops at once).
    public func revokeGroupLink(_ id: String) async throws {
        try await call("group_link_revoke", ["id": .string(id)])
    }

    /// After a new group photo: the link's preview shows it (a small copy; the core skips large
    /// ones and groups without a link).
    public func refreshGroupLinkPreview(_ id: String, photo: Data) async {
        _ = try? await call("group_link_preview", ["id": .string(id)], bytes: photo)
    }

    /// What a link shows before joining; works without an identity on this device.
    public func inspectGroupLink(_ invite: GroupInvite) async throws -> GroupInvitePreview {
        await start()
        let result = try await call("group_link_inspect", ["token": .string(invite.token), "key": .string(invite.key)])
        guard let chatId = result["chat_id"].text else { throw CoreError("404: group_link_unavailable") }
        return GroupInvitePreview(chatId: chatId, name: result["name"].text ?? "",
                                  photo: result["photo"].text.flatMap { Data(base64Encoded: $0) },
                                  members: result["members"].int ?? 0, member: result["member"].bool ?? false,
                                  full: result["full"].bool ?? false, approval: result["approval"].bool ?? true,
                                  capacity: result["capacity"].int ?? GroupChats.memberMax)
    }

    /// Asks to join and waits until a member's device adds this one (polling every 1.5 s); then
    /// reads the group, says "… joined via invite link" once and returns the chat id. A refused
    /// or dropped request throws (`409: refused` / `409: gone`, see `GroupInvites.problem`).
    public func joinGroupLink(_ invite: GroupInvite, onWaiting: @escaping @MainActor (JoinWaiting) -> Void = { _ in }) async throws -> String {
        // A guest's device registers now (after the name and terms in the join sheet).
        try await connectDevice(.chat)
        let asked = try await call("group_link_join", ["token": .string(invite.token), "key": .string(invite.key)])
        guard let chatId = asked["chat_id"].text else { throw CoreError("404: group_link_unavailable") }
        if asked["state"].string == "pending", let request = asked["id"].text {
            onWaiting(.device)
            // An admin accepts (approval on), or a member's device adds this one when it is online.
            var state = "pending"
            while state != "member" {
                try await sleep(GroupInvites.pollInterval)
                let r = try await call("group_link_request", ["id": .string(request)])
                state = r["state"].string ?? "pending"
                if state == "refused" || state == "declined" || state == "gone" { throw CoreError("409: \(state)") }
                if state == "pending" { onWaiting(r["waiting"].string.flatMap(JoinWaiting.init(rawValue:)) ?? .device) }
            }
        }
        try await refreshChats()
        // The welcome is processed when the chat is read.
        for _ in 0..<40 {
            try? await readChat(chatId)
            let info = try await call("group_info", ["id": .string(chatId)])
            await applyChat(chatId, info)
            if info["live_state"].string == "ready" { break }
            try await sleep(.milliseconds(500))
        }
        _ = try? await call("group_link_announce", ["id": .string(chatId)])
        try? await refreshGroup(chatId)
        return chatId
    }

    /// People asking to join through a group's link: this device checks and adds them, at most
    /// every 4 s per chat (called with the chat list's `join_requests` counts).
    func handleJoinRequests(_ rows: [JSONValue], now: Date = Date()) {
        for row in rows {
            guard let id = row["id"].text else { continue }
            guard (row["join_requests"].int ?? 0) > 0 else {
                if joinRequests[id] != nil { joinRequests[id] = nil; onChange?() }
                continue
            }
            guard now.timeIntervalSince(lastJoinPass[id] ?? .distantPast) >= GroupInvites.maintainInterval else { continue }
            lastJoinPass[id] = now
            let admin = chat(id)?.group?.admins.contains("me") == true
            Task { [weak self] in
                guard let self else { return }
                _ = try? await self.call("group_maintain", ["id": .string(id)])
                try? await self.refreshGroup(id)
                // Admins see who asks (Accept / Decline at the top of the chat).
                if admin { try? await self.refreshJoinRequests(id) }
            }
        }
    }

    /// Admins: the open join requests of a group, checked and with their names opened on this
    /// device (web real.ts `refreshJoinRequests`).
    public func refreshJoinRequests(_ id: String) async throws {
        let list = try await call("group_link_requests", ["id": .string(id)]).array ?? []
        joinRequests[id] = list.compactMap { row in
            guard let request = row["id"].text, let account = row["account_id"].text else { return nil }
            let name = row["name"].text.flatMap { $0.isEmpty ? nil : $0 } ?? row["username"].text ?? L10n.Chats.someone
            return GroupJoinRequest(id: request, personId: personId(account), name: name,
                                    guest: row["guest"].bool ?? false, approved: row["approved"].bool ?? false)
        }
        onChange?()
    }

    /// Admins accept a request: the core approves it and this device adds the person.
    public func approveJoin(_ id: String, request: String) async throws {
        try await call("group_link_approve", ["id": .string(id), "request": .string(request)])
        try await refreshJoinRequests(id)
        try await refreshGroup(id)
    }

    /// Admins decline a request.
    public func declineJoin(_ id: String, request: String) async throws {
        try await call("group_link_decline", ["id": .string(id), "request": .string(request)])
        try await refreshJoinRequests(id)
    }
}
