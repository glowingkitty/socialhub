// Contact invites, silent rejects, email notifications and alert pushes on the live core
// (docs/specs/invite-links.md). Every op is the web's core op with the same arguments; the core
// checks the owner's identity against the link's fingerprint. Personal links are profile links
// now (ProfileLinks.swift).
//
// Web counterparts: frontend/src/lib/backend/real.ts (`invites`, `requestView`),
// frontend/src/lib/backend/types.ts (InvitesBackend, EmailSettings)
import Foundation

public struct ContactInviter: Equatable, Sendable {
    public let name: String?
    public let photo: URL?

    public init(name: String?, photo: URL? = nil) {
        self.name = name
        self.photo = photo
    }
}

extension LiveSession {
    /// Only accounts handle requests, contact invites and email settings here.
    public var invitesAvailable: Bool { isSignedIn }

    public func contactInviteLink(_ id: String) async throws -> String {
        let result = try await call("contact_invite_create", ["contact_id": .string(id)])
        guard let token = result["token"].text, let fingerprint = result["fingerprint"].text else {
            throw CoreError("invalid_invite_link")
        }
        let link = InviteLink(token: token, fingerprint: fingerprint, forContact: true)
        return InviteLinks.url(link, origin: ShareLinks.liveOrigin)
    }

    public func inspectContactInvite(_ link: InviteLink) async throws -> ContactInviter {
        let result = try await call("contact_invite_inspect", ["token": .string(link.token), "fingerprint": .string(link.fingerprint)])
        let photo = PublicPreviewAPI.photoURL(api: URL(string: client.apiURL), author: result["photo"]["id"].text,
                                              version: result["photo"]["version"].int)
        return ContactInviter(name: result["name"].text, photo: photo.isEmpty ? nil : URL(string: photo))
    }

    public func revokeContactInvites(forContact id: String) async throws {
        try await call("contact_invite_revoke_for_contact", ["contact_id": .string(id)])
    }

    public func redeemContactInvite(_ link: InviteLink) async throws {
        try await call("contact_invite_redeem", ["token": .string(link.token), "fingerprint": .string(link.fingerprint)])
        try? await refreshConnections()
    }

    /// Who sent a link: their person id, and whether you're connected or a request is pending.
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
