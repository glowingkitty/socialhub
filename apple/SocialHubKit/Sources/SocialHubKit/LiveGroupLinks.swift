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
                                photo: Data? = nil) async throws -> GroupInviteLink {
        var args: [String: JSONValue] = ["id": .string(id), "reset": .bool(reset)]
        if let expiresInDays { args["expires_in_days"] = .number(Double(expiresInDays)) }
        if let maxJoins { args["max_joins"] = .number(Double(maxJoins)) }
        guard let link = GroupInviteLink(try await call("group_link_create", .object(args), bytes: photo)) else {
            throw CoreError("invalid_group_link")
        }
        return link
    }

    /// How long the link works (days, 0 = never) and how many may join (0 = no limit).
    public func updateGroupLink(_ id: String, expiresInDays: Int? = nil, maxJoins: Int? = nil) async throws -> GroupInviteLink {
        var args: [String: JSONValue] = ["id": .string(id)]
        if let expiresInDays { args["expires_in_days"] = .number(Double(expiresInDays)) }
        if let maxJoins { args["max_joins"] = .number(Double(maxJoins)) }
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
                                  full: result["full"].bool ?? false)
    }

    /// Asks to join and waits until a member's device adds this one (polling every 1.5 s); then
    /// reads the group, says "… joined via invite link" once and returns the chat id. A refused
    /// or dropped request throws (`409: refused` / `409: gone`, see `GroupInvites.problem`).
    public func joinGroupLink(_ invite: GroupInvite, onWaiting: @escaping @MainActor () -> Void = {}) async throws -> String {
        // A guest's device registers now (after the name and terms in the join sheet).
        try await connectDevice(.chat)
        let asked = try await call("group_link_join", ["token": .string(invite.token), "key": .string(invite.key)])
        guard let chatId = asked["chat_id"].text else { throw CoreError("404: group_link_unavailable") }
        if asked["state"].string == "pending", let request = asked["id"].text {
            onWaiting()
            var state = "pending"
            while state != "member" {
                try await sleep(GroupInvites.pollInterval)
                state = try await call("group_link_request", ["id": .string(request)])["state"].string ?? "pending"
                if state == "refused" || state == "gone" { throw CoreError("409: \(state)") }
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
            guard let id = row["id"].text, (row["join_requests"].int ?? 0) > 0,
                  now.timeIntervalSince(lastJoinPass[id] ?? .distantPast) >= GroupInvites.maintainInterval else { continue }
            lastJoinPass[id] = now
            Task { [weak self] in
                guard let self else { return }
                _ = try? await self.call("group_maintain", ["id": .string(id)])
                try? await self.refreshGroup(id)
            }
        }
    }
}
