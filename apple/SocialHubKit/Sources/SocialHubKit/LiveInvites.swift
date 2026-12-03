// Invite links, silent rejects, email notifications and alert pushes on the live core
// (docs/specs/invite-links.md). Every op is the web's core op with the same arguments; the core
// derives the link token from the master key, checks the owner's identity against the link's
// fingerprint and seals the private name and photo to the owner.
//
// Web counterparts: frontend/src/lib/backend/real.ts (`invites`, `requestView`),
// frontend/src/lib/backend/types.ts (InvitesBackend, EmailSettings)
import Foundation

/// The own invite link to share, and until when it works (ISO 8601).
public struct OwnInviteLink: Equatable, Sendable {
    public var url: String
    public var expiresAt: String
    public init(url: String, expiresAt: String) { self.url = url; self.expiresAt = expiresAt }
}

/// Who a received link is from (identity checked against the fingerprint by the core).
public struct InviteInspection: Equatable, Sendable {
    public var personId: String
    public var connected: Bool
    public var pending: Bool
    public init(personId: String, connected: Bool, pending: Bool) {
        self.personId = personId; self.connected = connected; self.pending = pending
    }
}

extension LiveSession {
    /// Only accounts have an invite link (guests and signed-out visitors connect by QR).
    public var invitesAvailable: Bool { isSignedIn }

    /// The personal link (created or renewed as needed); `reset` replaces it at once.
    public func inviteLink(reset: Bool = false, origin: String = ShareLinks.liveOrigin) async throws -> OwnInviteLink {
        let result = try await call("invite_link", ["reset": .bool(reset)])
        guard let token = result["token"].text, let fingerprint = result["fingerprint"].text else {
            throw CoreError("invalid_invite_link")
        }
        let name = result["name"].text ?? ownPrivateName ?? ""
        return OwnInviteLink(url: InviteLinks.url(InviteLink(token: token, fingerprint: fingerprint, name: name), origin: origin),
                             expiresAt: result["expires_at"].string ?? "")
    }

    public func contactInviteLink(_ id: String) async throws -> String {
        let result = try await call("contact_invite_create", ["contact_id": .string(id)])
        guard let token = result["token"].text, let fingerprint = result["fingerprint"].text else {
            throw CoreError("invalid_invite_link")
        }
        let link = InviteLink(token: token, fingerprint: fingerprint, name: result["name"].text ?? ownPrivateName ?? "", forContact: true)
        return InviteLinks.url(link, origin: ShareLinks.liveOrigin)
    }

    public func redeemContactInvite(_ link: InviteLink) async throws {
        try await call("contact_invite_redeem", ["token": .string(link.token), "fingerprint": .string(link.fingerprint)])
        try? await refreshConnections()
    }

    /// Who sent a link: their person id, and whether you're connected or a request is pending.
    public func inspectInvite(_ link: InviteLink) async throws -> InviteInspection {
        let result = try await call("invite_link_inspect", ["token": .string(link.token), "fingerprint": .string(link.fingerprint)])
        let id = remember(result["peer"])
        return InviteInspection(personId: id, connected: result["connected"].bool ?? false,
                                pending: !(result["pending"].isNull || result["pending"].bool == false))
    }

    /// Sends the request with this account's private name and photo sealed to the owner.
    public func sendInviteRequest(_ link: InviteLink) async throws {
        try await call("invite_link_request", ["token": .string(link.token), "fingerprint": .string(link.fingerprint)])
        if let (incoming, outgoing) = try? await fetchRequests() {
            self.incoming = incoming
            self.outgoing = outgoing
        }
    }

    /// Silent reject: nothing is sent; the requester keeps seeing "pending".
    public func rejectRequest(_ id: String) async throws {
        try await call("connection_reject", ["id": .string(id)])
        incoming.removeAll { $0.id == id }
    }

    /// Undo a silent reject: the request shows in People again (no banner for it).
    public func restoreRequest(_ id: String) async throws {
        try await call("connection_restore", ["id": .string(id)])
        if let (incoming, outgoing) = try? await fetchRequests() {
            self.incoming = incoming
            self.outgoing = outgoing
        }
    }

    /// Incoming requests you rejected (Settings → Privacy and security → Rejected requests).
    public func rejectedRequests() async throws -> [PendingRequest] {
        let rows = try await call("connection_requests", ["rejected": .bool(true)]).array ?? []
        return rows.compactMap { requestView($0) }
    }

    public func emailSettings() async throws -> EmailSettings {
        EmailSettings(try await call("email_settings"))
    }

    public func setEmailSettings(connectionRequests: Bool) async throws -> EmailSettings {
        EmailSettings(try await call("email_settings_set", ["connection_requests": .bool(connectionRequests)]))
    }

    /// Registers this device's APNs token for visible pushes ("You have a new connection
    /// request"). Accounts only; a registered device also stops request emails.
    public func registerAlertToken(_ token: String, platform: String, environment: String) async throws {
        guard isSignedIn else { return }
        try await call("alert_token", ["token": .string(token), "platform": .string(platform), "environment": .string(environment)])
    }
}
